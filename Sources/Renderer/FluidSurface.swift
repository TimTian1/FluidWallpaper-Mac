import AppKit
import MetalKit
import OSLog

private let renderLog = Logger(subsystem: "FluidWallpaper", category: "Renderer")

// Metal completion callbacks arrive on a driver thread. No per-frame dispatch to the main queue.
private final class FrameStatistics: @unchecked Sendable {
  private let lock = NSLock()
  private var count: UInt64 = 0
  private var sampleFrames = 0
  private var since = CACurrentMediaTime()
  private var fps = 0.0, gpu = 0.0

  func didComplete(_ command: MTLCommandBuffer) {
    guard command.status == .completed else { return }
    let now = CACurrentMediaTime()
    lock.lock()
    defer { lock.unlock() }
    count += 1
    sampleFrames += 1
    let ms = max(0, command.gpuEndTime - command.gpuStartTime) * 1000
    gpu = gpu == 0 ? ms : gpu * 0.9 + ms * 0.1
    if now - since >= 0.75 {
      fps = Double(sampleFrames) / (now - since)
      sampleFrames = 0
      since = now
    }
  }

  func resetInterval() {
    lock.lock()
    defer { lock.unlock() }
    fps = 0
    gpu = 0
    sampleFrames = 0
    since = CACurrentMediaTime()
  }

  var snapshot: (frames: UInt64, fps: Double, gpu: Double) {
    lock.lock()
    defer { lock.unlock() }
    return (count, fps, gpu)
  }
}

@MainActor
final class FluidSurface: MTKView {
  private let solver: FluidSolver
  private let statistics = FrameStatistics()
  private let slots = DispatchSemaphore(value: 2)
  private var settings: WallpaperSettings
  private(set) var renderFailure: String?
  private var scheduleGeneration: UInt64 = 0
  private var requestedFPS = 0
  private var previousTime: CFTimeInterval?
  private var elapsed: Double = 0
  private var pointerMotion = PointerMotion()
  private let hitTester = DesktopHitTest()
  var measuredFPS: Double { requestedFPS == 0 ? 0 : statistics.snapshot.fps }
  var gpuMilliseconds: Double { requestedFPS == 0 ? 0 : statistics.snapshot.gpu }
  var completedFrames: UInt64 { statistics.snapshot.frames }

  init?(frame: CGRect, settings: WallpaperSettings) {
    guard let gpu = MTLCreateSystemDefaultDevice(),
      let shader = Bundle.main.url(forResource: "Fluid", withExtension: "metal")
    else {
      renderLog.error("Missing Metal device or bundled Fluid.metal")
      return nil
    }
    do {
      solver = try FluidSolver(device: gpu, source: String(contentsOf: shader, encoding: .utf8))
    } catch {
      renderLog.error("Cannot initialize fluid solver: \(String(describing:error),privacy:.public)")
      return nil
    }
    self.settings = settings
    super.init(frame: frame, device: gpu)
    colorPixelFormat = .bgra8Unorm
    framebufferOnly = true
    isPaused = true
    enableSetNeedsDisplay = false
    autoResizeDrawable = true
    autoresizingMask = [.width, .height]
  }
  required init(coder: NSCoder) { fatalError("Initialize FluidSurface with its settings") }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    pointerMotion.reset()
  }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    pointerMotion.reset()
  }

  func apply(_ settings: WallpaperSettings) {
    if self.settings.mouseEnabled != settings.mouseEnabled { pointerMotion.reset() }
    self.settings = settings
  }

  func schedule(fps: Int) {
    let next = max(0, min(60, fps))
    guard next != requestedFPS else { return }
    scheduleGeneration &+= 1
    if next > 0 { renderFailure = nil }
    requestedFPS = next
    previousTime = nil
    pointerMotion.reset()
    statistics.resetInterval()
    if next > 0 { preferredFramesPerSecond = next }
    isPaused = next == 0
  }

  private func handleFailure(_ message: String) {
    schedule(fps: 0)
    // The canceled or failed buffer may already have advanced the CPU's ping-pong
    // indices. The next resume starts from a fresh, explicitly initialized field.
    solver.discardSimulation()
    renderFailure = message
    renderLog.error("Paused after render failure: \(message,privacy:.public)")
  }

  private func interactivePointer(at time: Double) -> PointerImpulse? {
    guard settings.mouseEnabled, let window else { return nil }
    // Each surface fills its borderless wallpaper window. AppKit screen coordinates
    // and frame dimensions are in points, including on mixed-Retina displays.
    let point = NSEvent.mouseLocation
    let hitTester = self.hitTester
    return pointerMotion.sample(at: point, in: window.frame, time: time) {
      hitTester.allowsInteraction(at: $0, wallpaper: window)
    }
  }

  override func draw(_ dirtyRect: NSRect) {
    guard requestedFPS > 0, slots.wait(timeout: .now()) == .success else { return }
    guard let target = currentRenderPassDescriptor, let drawable = currentDrawable,
      let buf = solver.queue.makeCommandBuffer()
    else {
      slots.signal()
      return
    }
    let now = CACurrentMediaTime()
    let interval = min(
      0.10, max(0.001, previousTime.map { now - $0 } ?? (1 / Double(requestedFPS))))
    previousTime = now
    let dt = interval * settings.speed
    elapsed += dt
    let pointer = interactivePointer(at: now)
    let (width, height) = FluidSolver.dimensions(
      size: drawableSize, resolution: settings.resolution)
    var frame = FluidFrame(
      settings: settings, dt: Float(dt), elapsed: Float(elapsed), width: width,
      height: height, pointer: pointer?.position, pointerSpeed: pointer?.velocity ?? .zero)
    target.colorAttachments[0].loadAction = .dontCare
    do {
      try solver.encode(buffer: buf, target: target, width: width, height: height, frame: &frame)
    } catch {
      slots.signal()
      handleFailure(error.localizedDescription)
      return
    }
    let slots = self.slots
    let statistics = self.statistics
    let generation = scheduleGeneration
    buf.addCompletedHandler { [weak self] command in
      if command.status == .error {
        let details = command.error?.localizedDescription ?? "Metal command failed"
        Task { @MainActor [weak self] in
          guard let self, self.scheduleGeneration == generation else { return }
          self.handleFailure(details)
        }
      } else {
        statistics.didComplete(command)
      }
      slots.signal()
    }
    buf.present(drawable)
    buf.commit()
  }
}
