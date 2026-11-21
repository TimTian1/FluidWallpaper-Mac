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
  private let blackDisplay: MTLRenderPipelineState
  private var grid: Grid?

  private final class Grid {
    var velocity, dye, pressure: PingPong
    // Confinement consumes curl before the divergence pass overwrites this field.
    let curlOrDivergence: MTLTexture
    // The spread pass consumes the mask before finishLight replaces it with the result.
    let maskOrLighting, spread: MTLTexture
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
      curlOrDivergence = try texture(.r16Float, width, height, "Curl / divergence")
      let w = max(8, width / 2)
      let h = max(8, height / 2)
      maskOrLighting = try texture(.rgba16Float, w, h, "Highlights / final lighting")
      spread = try texture(.rgba16Float, w, h, "Horizontal bloom and rays")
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
    // Most desktops use the default black background. Specialize its blend once, so the
    // full-resolution fragment pass can omit the per-pixel background multiply and add.
    let constants = MTLFunctionConstantValues()
    func displayPipeline(black: Bool) throws -> MTLRenderPipelineState {
      var black = black
      constants.setConstantValue(&black, type: .bool, index: 0)
      desc.fragmentFunction = try lib.makeFunction(name: "displayFluid", constantValues: constants)
      return try device.makeRenderPipelineState(descriptor: desc)
    }
    display = try displayPipeline(black: false)
    blackDisplay = try displayPipeline(black: true)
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
    // Device-created tracked textures are bound directly to this serial encoder.
    // Metal orders reads and writes even when two passes reuse the same texture.
    guard let g = grid, let compute = buffer.makeComputeCommandEncoder(dispatchType: .serial) else {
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
    }
    if g.needsSeed {
      dispatch("seedVelocity", g.velocity.read)
      dispatch("seedDye", g.dye.read)
      dispatch("zeroField", g.pressure.read)
      g.needsSeed = false
    }
    dispatch("curlField", g.velocity.read, g.curlOrDivergence)
    dispatch("confine", g.velocity.read, g.curlOrDivergence, g.velocity.write)
    g.velocity.flip()
    dispatch("divergenceField", g.velocity.read, g.curlOrDivergence)
    // Damp only the previous frame's pressure estimate, like the upstream clear pass.
    // Folding that scale into the first Jacobi iteration saves an entire grid dispatch.
    let steps = min(width, height) <= 96 ? 5 : (min(width, height) <= 144 ? 8 : 12)
    guard let pressure = kernels["pressureStep"] else {
      preconditionFailure("Missing pressure kernel")
    }
    compute.setComputePipelineState(pressure)
    compute.setTexture(g.curlOrDivergence, index: 1)
    let lanes = pressure.threadExecutionWidth
    let group = MTLSize(
      width: lanes, height: min(8, pressure.maxTotalThreadsPerThreadgroup / lanes), depth: 1)
    let cells = MTLSize(width: width, height: height, depth: 1)
    var priorWeight: Float = 0.8
    compute.setBytes(&priorWeight, length: MemoryLayout<Float>.size, index: 1)
    for step in 0..<steps {
      if step == 1 {
        priorWeight = 1
        compute.setBytes(&priorWeight, length: MemoryLayout<Float>.size, index: 1)
      }
      compute.setTexture(g.pressure.read, index: 0)
      compute.setTexture(g.pressure.write, index: 2)
      compute.dispatchThreads(cells, threadsPerThreadgroup: group)
      g.pressure.flip()
    }
    dispatch("project", g.velocity.read, g.pressure.read, g.velocity.write)
    g.velocity.flip()
    dispatch("transportVelocity", g.velocity.read, g.velocity.write)
    g.velocity.flip()
    dispatch("transportDye", g.velocity.read, g.dye.read, g.dye.write)
    g.dye.flip()
    if frame.lighting.x > 0 || frame.lighting.y > 0 {
      dispatch("highlights", g.dye.read, g.maskOrLighting)
      dispatch("lightSpread", g.maskOrLighting, g.spread)
      dispatch("finishLight", g.spread, g.maskOrLighting)
    }
    compute.endEncoding()
    guard let render = buffer.makeRenderCommandEncoder(descriptor: target) else {
      throw FluidGPUError.unavailable("Cannot start wallpaper composite")
    }
    render.label = "Retina composite"
    let black = frame.background.x == 0 && frame.background.y == 0 && frame.background.z == 0
    render.setRenderPipelineState(black ? blackDisplay : display)
    render.setFragmentTexture(g.dye.read, index: 0)
    render.setFragmentTexture(g.maskOrLighting, index: 1)
    render.setFragmentBytes(&frame, length: MemoryLayout<FluidFrame>.stride, index: 0)
    render.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    render.endEncoding()
  }
}
