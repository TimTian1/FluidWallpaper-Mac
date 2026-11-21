import AppKit
import Metal

@main
struct RendererTests {
  private static let width = 960, height = 540

  static func main() throws {
    guard let device = MTLCreateSystemDefaultDevice() else {
      if CommandLine.arguments.contains("--require-gpu") {
        throw FluidGPUError.unavailable("No Metal device")
      }
      print("SKIP renderer test: no Metal device")
      return
    }
    let source = try String(contentsOfFile: "Resources/Fluid.metal", encoding: .utf8)
    let solver = try FluidSolver(device: device, source: source)
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
    desc.usage = .renderTarget
    desc.storageMode = .shared
    guard let texture = device.makeTexture(descriptor: desc) else {
      throw FluidGPUError.unavailable("Offscreen target unavailable")
    }
    let target = MTLRenderPassDescriptor()
    target.colorAttachments[0].texture = texture
    target.colorAttachments[0].loadAction = .dontCare
    target.colorAttachments[0].storeAction = .store
    var settings = WallpaperSettings()
    var duration = 0.0
    var samples = [[UInt8]]()
    let soak = CommandLine.arguments.contains("--soak")
    // Thirty minutes of simulation time at 30 FPS, advanced without display pacing.
    let frames = soak ? 54_000 : 450
    let started = ProcessInfo.processInfo.systemUptime
    func reportMemory(_ phase: String) {
      guard soak else { return }
      var info = mach_task_basic_info()
      var count = mach_msg_type_number_t(
        MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
      let code = withUnsafeMutablePointer(to: &info) { ptr in
        ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
          task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
        }
      }
      let resident = code == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : -1
      print(
        String(
          format: "%@ RSS %.1f MiB, Metal resource allocation %.2f MiB",
          phase, resident, Double(device.currentAllocatedSize) / 1_048_576))
    }
    let checkpoints = Set([0, frames / 3, frames - 91, frames - 61, frames - 31, frames - 1])
    for n in 0..<frames {
      try autoreleasepool {
        if soak && n >= frames / 2 && n < frames - 90 && n.isMultiple(of: 300) {
          let tiers: [PerformanceMode] = [.balanced, .eco, .high]
          settings.applyPreset(tiers[(n / 300) % tiers.count])
        }
        if n == frames - 90 { settings.applyPreset(.eco) }
        if n == frames - 60 { settings.applyPreset(.high) }
        if n == frames - 30 { settings.background = RGBColor(1, 1, 1) }
        let dims = FluidSolver.dimensions(
          size: CGSize(width: width, height: height), resolution: settings.resolution)
        var frame = FluidFrame(
          settings: settings, dt: 1 / 30, elapsed: Float(n) / 30, width: dims.0,
          height: dims.1, pointer: nil, pointerSpeed: .zero)
        guard let buffer = solver.queue.makeCommandBuffer() else {
          throw FluidGPUError.unavailable("Command buffer unavailable")
        }
        try solver.encode(
          buffer: buffer, target: target, width: dims.0, height: dims.1, frame: &frame)
        buffer.commit()
        buffer.waitUntilCompleted()
        guard buffer.status == .completed else {
          throw buffer.error ?? FluidGPUError.unavailable("Frame failed")
        }
        duration += buffer.gpuEndTime - buffer.gpuStartTime
        if checkpoints.contains(n) {
          var pixels = [UInt8](repeating: 0, count: width * height * 4)
          texture.getBytes(
            &pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0)
          samples.append(pixels)
          if n == frames - 91, let path = ProcessInfo.processInfo.environment["FLUID_TEST_PNG"] {
            if let provider = CGDataProvider(data: Data(pixels) as CFData),
              let cg = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: [
                  .byteOrder32Little,
                  CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue),
                ],
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
            {
              try NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?.write(
                to: URL(fileURLWithPath: path))
            }
          }
        }
      }
      if n % 9000 == 150 { reportMemory("Frame \(n), \(settings.performanceMode.rawValue)") }
    }
    reportMemory("Before grid release")
    solver.discardSimulation()
    reportMemory("After grid release")
    if soak {
      print(
        String(
          format:
            "Completed 30 simulated minutes (15 uninterrupted balanced, then repeated grid replacements) in %.2f wall seconds",
          ProcessInfo.processInfo.systemUptime - started))
    }
    for sample in samples.dropLast() {
      // Require actual spatial variation and opaque output from each quality tier.
      var minimum = 255
      var maximum = 0
      for i in stride(from: 0, to: sample.count, by: 4 * 53) {
        let peak = Int(max(sample[i], sample[i + 1], sample[i + 2]))
        minimum = min(minimum, peak)
        maximum = max(maximum, peak)
        precondition(sample[i + 3] == 255, "Non-opaque composite")
      }
      precondition(maximum - minimum > 50, "Renderer produced a flat image")
    }
    precondition(samples[0] != samples[1] && samples[1] != samples[2], "Dye did not move")
    precondition(samples.last?.allSatisfy { $0 == 255 } == true, "White background did not apply")
    // Restart the identical seeded field for each A/B comparison.
    func firstFrame(_ candidate: WallpaperSettings, moving: Bool = false) throws -> [UInt8] {
      let instance = try FluidSolver(device: device, source: source)
      let dims = FluidSolver.dimensions(
        size: CGSize(width: width, height: height), resolution: candidate.resolution)
      var uniforms = FluidFrame(
        settings: candidate, dt: 1 / 30, elapsed: 0, width: dims.0, height: dims.1,
        pointer: SIMD2(0.25, 0.5), pointerSpeed: moving ? SIMD2(1, 0.5) : .zero)
      guard let buffer = instance.queue.makeCommandBuffer() else {
        throw FluidGPUError.unavailable("A/B buffer unavailable")
      }
      try instance.encode(
        buffer: buffer, target: target, width: dims.0, height: dims.1, frame: &uniforms)
      buffer.commit()
      buffer.waitUntilCompleted()
      guard buffer.status == .completed else {
        throw FluidGPUError.unavailable("A/B GPU pass failed")
      }
      var pixels = [UInt8](repeating: 0, count: width * height * 4)
      texture.getBytes(
        &pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
      return pixels
    }
    let base = WallpaperSettings()
    let stationary = try firstFrame(base)
    var options = base
    options.mouseEnabled = false
    let ignored = try firstFrame(options, moving: true)
    let stirred = try firstFrame(base, moving: true)
    precondition(stationary == ignored && stirred != ignored, "Mouse enable/disable failed")
    options = base
    options.bloomEnabled = false
    let unlit = try firstFrame(options)
    precondition(unlit != stationary, "Bloom toggle produced no pixel change")
    options = base
    options.sunraysEnabled = false
    let noRays = try firstFrame(options)
    precondition(noRays != stationary, "Sunrays toggle produced no pixel change")
    print("PASS pixel comparisons for mouse, bloom and sunrays controls")
    print(
      String(
        format: "PASS %d offscreen frames, %dx%d composite, %.3f ms mean GPU frame time", frames,
        width, height, duration * 1000 / Double(frames)))
  }
}
