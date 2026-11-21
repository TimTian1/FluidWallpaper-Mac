import Foundation
import Metal

private struct PingPong {
  var read: MTLTexture
  var write: MTLTexture
  mutating func flip() { (read, write) = (write, read) }
}

enum FluidGPUError: LocalizedError {
  case unavailable(String)
  var errorDescription: String? {
    switch self {
    case .unavailable(let message): return message
    }
  }
}

// A solver belongs to one display. Reallocate only when its simulation dimensions change.
final class FluidSolver {
  let device: MTLDevice
  let queue: MTLCommandQueue
  private var kernels: [String: MTLComputePipelineState] = [:]
  private let display: MTLRenderPipelineState
  private var grid: Grid?

  private final class Grid {
    var velocity, dye, pressure: PingPong
    let curl, divergence, highlights, spread, lighting: MTLTexture
    var needsSeed = true
    init(device: MTLDevice, width: Int, height: Int) throws {
      func texture(_ format: MTLPixelFormat, _ w: Int, _ h: Int, _ label: String) throws
        -> MTLTexture
      {
        let td = MTLTextureDescriptor.texture2DDescriptor(
          pixelFormat: format, width: w, height: h, mipmapped: false)
        td.usage = [.shaderRead, .shaderWrite]
        td.storageMode = .private
        guard let t = device.makeTexture(descriptor: td) else {
          throw FluidGPUError.unavailable("Cannot allocate " + label)
        }
        t.label = label
        return t
      }
      func pair(_ format: MTLPixelFormat, _ w: Int, _ h: Int, _ label: String) throws -> PingPong {
        try PingPong(
          read: texture(format, w, h, label + " A"), write: texture(format, w, h, label + " B"))
      }
      velocity = try pair(.rg16Float, width, height, "Velocity")
      pressure = try pair(.r16Float, width, height, "Pressure")
      dye = try pair(.rgba16Float, width * 3, height * 3, "Dye")
      curl = try texture(.r16Float, width, height, "Curl")
      divergence = try texture(.r16Float, width, height, "Divergence")
      let w = max(8, width / 2)
      let h = max(8, height / 2)
      highlights = try texture(.rgba16Float, w, h, "Highlights")
      spread = try texture(.rgba16Float, w, h, "Horizontal bloom and rays")
      lighting = try texture(.rgba16Float, w, h, "Lighting")
    }
  }

  init(device: MTLDevice, source: String) throws {
    self.device = device
    guard let q = device.makeCommandQueue() else {
      throw FluidGPUError.unavailable("Cannot open Metal command queue")
    }
    queue = q
    let lib = try device.makeLibrary(source: source, options: nil)
    func shader(_ name: String) throws -> MTLFunction {
      guard let f = lib.makeFunction(name: name) else {
        throw FluidGPUError.unavailable("Missing shader " + name)
      }
      return f
    }
    let desc = MTLRenderPipelineDescriptor()
    desc.colorAttachments[0].pixelFormat = .bgra8Unorm
    desc.vertexFunction = try shader("fullscreen")
    desc.fragmentFunction = try shader("displayFluid")
    display = try device.makeRenderPipelineState(descriptor: desc)
    for name in [
      "seedVelocity", "seedDye", "zeroField", "curlField", "confine", "divergenceField",
      "pressureStep", "project", "transportVelocity", "transportDye", "highlights", "lightSpread",
      "finishLight",
    ] {
      kernels[name] = try device.makeComputePipelineState(function: shader(name))
    }
  }

  func discardSimulation() {
    grid = nil
  }

  static func dimensions(size: CGSize, resolution: Int) -> (Int, Int) {
    let w = max(1, Double(size.width))
    let h = max(1, Double(size.height))
    let short = Double(max(48, min(256, resolution)))
    // Bound memory even for unusually long virtual displays.
    let scale = min(short / min(w, h), 1024 / max(w, h))
    return (max(4, Int((w * scale).rounded())), max(4, Int((h * scale).rounded())))
  }

  func encode(
    buffer: MTLCommandBuffer, target: MTLRenderPassDescriptor,
    width: Int, height: Int, frame: inout FluidFrame
  ) throws {
    if grid?.velocity.read.width != width || grid?.velocity.read.height != height {
      grid = try Grid(device: device, width: width, height: height)
    }
    guard let g = grid, let compute = buffer.makeComputeCommandEncoder() else {
      throw FluidGPUError.unavailable("Cannot start fluid compute pass")
    }
    compute.label = "Velocity, pressure, dye and lighting"
    compute.setBytes(&frame, length: MemoryLayout<FluidFrame>.stride, index: 0)
    func dispatch(_ name: String, _ textures: MTLTexture...) {
      guard let pipeline = kernels[name], let out = textures.last else {
        preconditionFailure("Missing internal kernel")
      }
      compute.setComputePipelineState(pipeline)
      for (index, texture) in textures.enumerated() { compute.setTexture(texture, index: index) }
      let w = pipeline.threadExecutionWidth
      compute.dispatchThreads(
        MTLSize(width: out.width, height: out.height, depth: 1),
        threadsPerThreadgroup: MTLSize(
          width: w, height: min(8, pipeline.maxTotalThreadsPerThreadgroup / w), depth: 1))
      compute.memoryBarrier(scope: .textures)
    }
    if g.needsSeed {
      dispatch("seedVelocity", g.velocity.read)
      dispatch("seedDye", g.dye.read)
      dispatch("zeroField", g.pressure.read)
      g.needsSeed = false
    }
    dispatch("curlField", g.velocity.read, g.curl)
    dispatch("confine", g.velocity.read, g.curl, g.velocity.write)
    g.velocity.flip()
    dispatch("divergenceField", g.velocity.read, g.divergence)
    // Damp only the previous frame's pressure estimate, like the upstream clear pass.
    // Folding that scale into the first Jacobi iteration saves an entire grid dispatch.
    let steps = min(width, height) <= 96 ? 5 : (min(width, height) <= 144 ? 8 : 12)
    var priorWeight: Float = 0.8
    compute.setBytes(&priorWeight, length: MemoryLayout<Float>.size, index: 1)
    dispatch("pressureStep", g.pressure.read, g.divergence, g.pressure.write)
    g.pressure.flip()
    priorWeight = 1
    compute.setBytes(&priorWeight, length: MemoryLayout<Float>.size, index: 1)
    for _ in 1..<steps {
      dispatch("pressureStep", g.pressure.read, g.divergence, g.pressure.write)
      g.pressure.flip()
    }
    dispatch("project", g.velocity.read, g.pressure.read, g.velocity.write)
    g.velocity.flip()
    dispatch("transportVelocity", g.velocity.read, g.velocity.write)
    g.velocity.flip()
    dispatch("transportDye", g.velocity.read, g.dye.read, g.dye.write)
    g.dye.flip()
    if frame.lighting.x > 0 || frame.lighting.y > 0 {
      dispatch("highlights", g.dye.read, g.highlights)
      dispatch("lightSpread", g.highlights, g.spread)
      dispatch("finishLight", g.spread, g.lighting)
    }
    compute.endEncoding()
    guard let render = buffer.makeRenderCommandEncoder(descriptor: target) else {
      throw FluidGPUError.unavailable("Cannot start wallpaper composite")
    }
    render.label = "Retina composite"
    render.setRenderPipelineState(display)
    render.setFragmentTexture(g.dye.read, index: 0)
    render.setFragmentTexture(g.lighting, index: 1)
    render.setFragmentBytes(&frame, length: MemoryLayout<FluidFrame>.stride, index: 0)
    render.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    render.endEncoding()
  }
}
