import AppKit
import Darwin

private struct ProcessSample {
    let wall = ProcessInfo.processInfo.systemUptime
    let cpu: Double
    let residentMiB: Double

    init() {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ time: timeval) -> Double {
            Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000
        }
        cpu = seconds(usage.ru_utime) + seconds(usage.ru_stime)
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        residentMiB = result == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : -1
    }
}

@MainActor
final class DesktopDiagnostics {
    private let desktop: DesktopManager
    private let store: SettingsStore
    private let preview: Bool
    private let seconds: Double
    private let done: (Bool) -> Void
    private var passes = true

    init(desktop: DesktopManager, store: SettingsStore, seconds: Double, preview: Bool, done: @escaping (Bool) -> Void) {
        self.desktop = desktop
        self.store = store
        self.preview = preview
        self.seconds = seconds
        self.done = done
    }

    private func report(_ message: String) {
        print(message)
        fflush(stdout)
    }

    func run() {
        report("desktop-diagnostics version=1 sample-seconds=\(seconds) displays=\(desktop.displays.count)")
        guard !desktop.displays.isEmpty else {
            report("FAIL: no desktop Metal surfaces")
            done(false)
            return
        }
        for (id, display) in desktop.displays {
            let window = display.window
            let actual = window.level.rawValue
            let placement = actual > CGWindowLevelForKey(.desktopWindow)
                && actual < CGWindowLevelForKey(.desktopIconWindow)
                && window.ignoresMouseEvents && !window.canBecomeKey && !window.canBecomeMain
                && window.collectionBehavior.contains(.canJoinAllSpaces)
                && window.frame == window.screen?.frame
            passes = passes && placement
            report("display=\(id) points=\(window.frame.size) drawable=\(display.surface.drawableSize) scale=\(window.backingScaleFactor) placement-check=\(placement)")
        }
        if preview {
            store.settings.pauseFullscreen = false
            for display in desktop.displays.values {
                guard let screen = display.window.screen else { continue }
                let area = screen.visibleFrame.insetBy(dx: 18, dy: 18)
                let size = NSSize(width: min(480, area.width), height: min(300, area.height))
                let frame = NSRect(origin: CGPoint(x: area.maxX - size.width, y: area.minY), size: size)
                display.window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
                display.window.level = .floating
                display.window.setFrame(frame, display: true)
                display.window.orderFrontRegardless()
                report("preview display=\(display.id) points=\(frame.size) drawable=\(display.surface.drawableSize)")
            }
        }
        phase(index: 0)
    }

    private func phase(index: Int) {
        let steps = [15, 30, 0, 60, 30]
        guard index < steps.count else {
            if preview { checkOcclusion() } else { finish() }
            return
        }
        let target = steps[index]
        if target > 0 { store.settings.fps = target }
        store.settings.manuallyPaused = target == 0
        // Let the display scheduler switch rates and allow outstanding command buffers to retire.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
            let frames = desktop.displays.mapValues { $0.surface.completedFrames }
            let start = ProcessSample()
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [self] in
                let end = ProcessSample()
                let interval = end.wall - start.wall
                if desktop.displays.count != frames.count { passes = false }
                for (id, display) in desktop.displays {
                    guard let before = frames[id], let plan = display.plan else { passes = false; continue }
                    let count = display.surface.completedFrames - before
                    let fps = Double(count) / interval
                    // On battery the policy caps the target. A hidden desktop cannot validate
                    // rendering: report a failure rather than treating that as a successful test.
                    let expected = plan.fps
                    let phaseOK = target == 0 ? (count == 0 && expected == 0)
                        : (expected > 0 && fps >= 0.65 * Double(expected) && fps <= 1.25 * Double(expected))
                    passes = passes && phaseOK
                    report(String(format: "display=%u requested=%d target=%d seconds=%.2f frames=%llu measured-fps=%.2f smoothed-gpu-ms=%.3f cpu-percent-one-core=%.2f rss-MiB=%.1f reason=%@ pass=%@",
                        id, target, expected, interval, count, fps, display.surface.gpuMilliseconds,
                        100 * (end.cpu - start.cpu) / interval, end.residentMiB, plan.reason, String(phaseOK)))
                }
                phase(index: index + 1)
            }
        }
    }

    // A real, opaque WindowServer window covers only our diagnostic preview. Let
    // AppKit deliver its normal occlusion notification before counting completions.
    private func checkOcclusion() {
        let covers = desktop.displays.values.map { display -> NSWindow in
            let cover = NSWindow(contentRect: display.window.frame, styleMask: [.borderless],
                                 backing: .buffered, defer: false)
            cover.isReleasedWhenClosed = false
            cover.ignoresMouseEvents = true
            cover.hasShadow = false
            cover.isOpaque = true
            cover.backgroundColor = .black
            cover.collectionBehavior = display.window.collectionBehavior
            cover.level = NSWindow.Level(rawValue: display.window.level.rawValue + 1)
            cover.setFrame(display.window.frame, display: false)
            cover.orderFrontRegardless()
            return cover
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
            let initial = desktop.displays.mapValues { $0.surface.completedFrames }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in
                for display in desktop.displays.values {
                    let stopped = initial[display.id] == display.surface.completedFrames
                        && display.plan?.reason == "Desktop covered"
                    report("opaque-cover display=\(display.id) stopped=\(stopped)")
                    passes = passes && stopped
                }
                for cover in covers { cover.orderOut(nil); cover.close() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [self] in
                    for display in desktop.displays.values {
                        let resumed = display.surface.completedFrames > (initial[display.id] ?? UInt64.max)
                            && (display.plan?.fps ?? 0) > 0
                        report("uncovered display=\(display.id) resumed=\(resumed)")
                        passes = passes && resumed
                    }
                    finish()
                }
            }
        }
    }

    private func finish() {
        report(passes ? "PASS: desktop diagnostics" : "FAIL: desktop diagnostics")
        done(passes)
    }
}
