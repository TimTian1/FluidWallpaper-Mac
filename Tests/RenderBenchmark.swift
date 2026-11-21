import AppKit
import CryptoKit
import Darwin
import Metal

private let width = 3024
private let height = 1964
private let checkpoints: Set<Int> = [0, 16, 31, 43, 63, 84, 120]
private let modes: [(String, PerformanceMode)] = [
  ("eco", .eco), ("balanced", .balanced), ("high", .high),
]

private struct Durations {
  var gpu = [Double]()
  var encode = [Double]()
  var encodeWall = [Double]()

  func distribution(_ series: [Double]) -> [String: Double] {
    let sorted = series.sorted()
    return [
      "mean": sorted.reduce(0, +) / Double(sorted.count),
      "p50": sorted[(sorted.count - 1) / 2],
      "p95": sorted[Int(Double(sorted.count - 1) * 0.95)],
    ]
  }
}

private func line(_ record: [String: Any]) throws {
  let data = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
  print(String(decoding: data, as: UTF8.self))
}

private func digest(_ texture: MTLTexture, on solver: FluidSolver, snapshot: MTLTexture) throws
  -> String
{
  guard let cb = solver.queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else {
    throw FluidGPUError.unavailable("Cannot blit composite")
  }
  blit.copy(from: texture, to: snapshot)
  blit.endEncoding()
  cb.commit()
  cb.waitUntilCompleted()
  guard cb.status == .completed else {
    throw FluidGPUError.unavailable("Failed screenshot readback")
  }
  var data = Data(count: width * height * 4)
  data.withUnsafeMutableBytes {
    snapshot.getBytes(
      $0.baseAddress!, bytesPerRow: width * 4,
      from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
  }
  return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

@main struct Compare {
  static func main() throws {
    let args = CommandLine.arguments
    guard args.count >= 3, ["benchmark", "quality"].contains(args[2]) else {
      throw FluidGPUError.unavailable("Usage: Compare SHADER benchmark|quality [frames] [reverse]")
    }
    guard let device = MTLCreateSystemDefaultDevice() else {
      throw FluidGPUError.unavailable("A Metal device is required")
    }
    let quality = args[2] == "quality"
    let interleave = args.contains("interleave")
    let warmup = 40
    let defaultFrames = quality ? 121 : 1200
    guard let nFrames = args.count > 3 ? Int(args[3]) : defaultFrames, nFrames > warmup else {
      throw FluidGPUError.unavailable("Frame count must exceed the warm-up interval")
    }
    let source = try String(contentsOfFile: args[1], encoding: .utf8)
    let solver = try FluidSolver(device: device, source: source)
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: width,
      height: height, mipmapped: false)
    desc.storageMode = .private
    desc.usage = .renderTarget
    guard let texture = device.makeTexture(descriptor: desc) else {
      throw FluidGPUError.unavailable("Cannot allocate native-sized target")
    }
    desc.storageMode = .shared
    guard let snapshot = device.makeTexture(descriptor: desc) else {
      throw FluidGPUError.unavailable("Cannot allocate readback")
    }
    let target = MTLRenderPassDescriptor()
    target.colorAttachments[0].texture = texture
    target.colorAttachments[0].loadAction = .dontCare
    target.colorAttachments[0].storeAction = .store
    let issueOrder = args.contains("reverse") ? Array(modes.reversed()) : modes
    for (modeName, mode) in issueOrder {
      let effects = quality ? [0, 1, 2, 3] : [mode == .eco ? 0 : 3]
      for mask in effects {
        solver.discardSimulation()
        var settings = WallpaperSettings()
        settings.applyPreset(mode)
        settings.bloomEnabled = mask & 1 != 0
        settings.sunraysEnabled = mask & 2 != 0
        let dims = FluidSolver.dimensions(
          size: CGSize(width: width, height: height),
          resolution: settings.resolution)
        var times = Durations()
        for i in 0..<nFrames {
          if interleave && i % 24 == 0 {
            print("READY")
            fflush(stdout)
            guard readLine() == "go" else {
              throw FluidGPUError.unavailable("Benchmark driver disconnected")
            }
          }
          try autoreleasepool {
            let stamp = Float(i) / 30
            let phase = i % 64
            // nil, stationary, moving, then the same input with mouse-disabled.
            let point: SIMD2<Float>? =
              phase < 16 ? nil : SIMD2(0.57 + 0.14 * sin(stamp), 0.43 + 0.13 * cos(stamp))
            let speed: SIMD2<Float> =
              phase < 32 ? .zero : SIMD2(0.14 * cos(stamp), -0.13 * sin(stamp))
            settings.mouseEnabled = phase < 48
            if quality {
              settings.background =
                (60..<96).contains(i) ? RGBColor(0.1, 0.24, 0.04) : RGBColor(0, 0, 0)
              settings.theme = i >= 96 ? .ember : .neon
            }
            let startCPU = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            var frame = FluidFrame(
              settings: settings, dt: 1 / 30, elapsed: stamp,
              width: dims.0, height: dims.1, pointer: point, pointerSpeed: speed)
            guard let cb = solver.queue.makeCommandBuffer() else {
              throw FluidGPUError.unavailable("Cannot make command buffer")
            }
            try solver.encode(
              buffer: cb, target: target, width: dims.0, height: dims.1, frame: &frame)
            let end = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            let endCPU = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            cb.commit()
            cb.waitUntilCompleted()
            guard cb.status == .completed, cb.gpuEndTime > cb.gpuStartTime else {
              throw cb.error ?? FluidGPUError.unavailable("Missing GPU completion/timestamp")
            }
            if quality && checkpoints.contains(i) {
              let digest = try digest(texture, on: solver, snapshot: snapshot)
              try line([
                "type": "hash", "preset": modeName, "effects": mask, "frame": i,
                "sha256": digest, "resolution": [dims.0, dims.1], "size": [width, height],
              ])
            }
            if !quality && i >= warmup {
              times.gpu.append((cb.gpuEndTime - cb.gpuStartTime) * 1000)
              times.encodeWall.append(Double(end - start) / 1e6)
              times.encode.append(Double(endCPU - startCPU) / 1e6)
            }
          }
        }
        if !quality {
          try line([
            "type": "timing", "preset": modeName, "effects": mask,
            "size": [width, height], "resolution": [dims.0, dims.1],
            "count": times.gpu.count, "device": device.name,
            "thermal": ProcessInfo.processInfo.thermalState.rawValue,
            "gpu_ms": times.distribution(times.gpu),
            "encode_cpu_ms": times.distribution(times.encode),
            "encode_wall_ms": times.distribution(times.encodeWall),
          ])
          fflush(stdout)
        }
      }
    }
  }
}
