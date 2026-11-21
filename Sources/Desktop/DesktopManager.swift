import AppKit
import Combine
import MetalKit

private final class DesktopWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // A wallpaper spans the entire display, including the normally reserved menu and Dock area.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor
final class DesktopManager: NSObject {
    struct Display {
        let id: CGDirectDisplayID
        let window: NSWindow
        let surface: FluidSurface
        var plan: RenderPlan?
    }

    private(set) var displays: [CGDirectDisplayID: Display] = [:]
    private var failedDisplays = 0
    private var settings: WallpaperSettings
    private var subscription: AnyCancellable?
    private var power: PowerMonitor?
    private var refresh: DispatchWorkItem?
    private var screensSleeping = false
    private var sleeping = false
    private var sessionInactive = false
    private var locked = false

    init(store: SettingsStore) {
        settings = store.settings
        super.init()
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        locked = session?["CGSSessionScreenIsLocked"] as? Bool ?? false
        sessionInactive = (session?["kCGSSessionOnConsoleKey"] as? Bool) == false
        power = PowerMonitor { [weak self] in self?.updatePlans() }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.sessionDidResignActiveNotification,
                     NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            workspace.addObserver(self, selector: #selector(systemChange(_:)), name: name, object: nil)
        }
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(systemChange(_:)),
                name: Notification.Name(name), object: nil, suspensionBehavior: .deliverImmediately)
        }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(screenChange), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(windowChange(_:)), name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        rebuildDisplays()
        subscription = store.$settings.dropFirst().sink { [weak self] newSettings in
            guard let self else { return }
            self.settings = newSettings
            for display in self.displays.values { display.surface.apply(newSettings) }
            self.updatePlans()
        }
    }

    private func rebuildDisplays() {
        let screens = NSScreen.screens.compactMap { screen -> (CGDirectDisplayID, NSScreen)? in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return (id.uint32Value, screen)
        }
        let identifiers = Set(screens.map { $0.0 })
        for id in displays.keys.filter({ !identifiers.contains($0) }) { removeDisplay(id) }
        failedDisplays = 0
        for (id, screen) in screens {
            if let display = displays[id] {
                display.window.setFrame(screen.frame, display: true)
                continue
            }
            let bounds = CGRect(origin: .zero, size: screen.frame.size)
            guard let surface = FluidSurface(frame: bounds, settings: settings) else {
                failedDisplays += 1
                continue
            }
            let window = DesktopWindow(contentRect: screen.frame, styleMask: [.borderless],
                                       backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
            window.ignoresMouseEvents = true
            window.isExcludedFromWindowsMenu = true
            window.hasShadow = false
            window.animationBehavior = .none
            window.backgroundColor = .black
            window.isOpaque = true
            window.canHide = false
            window.isRestorable = false
            surface.autoresizingMask = [.width, .height]
            window.contentView = surface
            window.setFrame(screen.frame, display: false)
            displays[id] = Display(id: id, window: window, surface: surface)
            window.orderFrontRegardless()
        }
        updatePlans()
        settleVisibility()
    }

    @objc private func screenChange() { rebuildDisplays() }

    @objc private func windowChange(_ note: Notification) {
        guard note.object is DesktopWindow else { return }
        updatePlans()
    }

    @objc private func systemChange(_ note: Notification) {
        switch note.name {
        case NSWorkspace.screensDidSleepNotification: screensSleeping = true
        case NSWorkspace.screensDidWakeNotification: screensSleeping = false
        case NSWorkspace.willSleepNotification: sleeping = true
        case NSWorkspace.didWakeNotification: sleeping = false
        case NSWorkspace.sessionDidResignActiveNotification: sessionInactive = true
        case NSWorkspace.sessionDidBecomeActiveNotification: sessionInactive = false
        case Notification.Name("com.apple.screenIsLocked"): locked = true
        case Notification.Name("com.apple.screenIsUnlocked"): locked = false
        default: break
        }
        updatePlans()
        settleVisibility()
    }

    // Space changes and full-screen transitions may finish after the original notification.
    private func settleVisibility() {
        refresh?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.updatePlans() }
        refresh = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: item)
    }

    private func updatePlans() {
        let suspended = sleeping || screensSleeping || sessionInactive || locked
        // Presentation options are system-wide. On multiple displays rely on per-window
        // occlusion instead, so a full-screen app on one monitor doesn't freeze the others.
        let fullScreen = displays.count == 1 && NSApp.currentSystemPresentationOptions.contains(.fullScreen)
        for (id, display) in displays {
            let covered = !display.window.occlusionState.contains(.visible) || !display.window.isOnActiveSpace
            let plan = RenderPlan.choose(settings: settings, onBattery: power?.onBattery ?? false,
                suspended: suspended, displaySleeping: CGDisplayIsAsleep(id) != 0,
                desktopCovered: covered, fullScreen: fullScreen)
            guard plan != display.plan else { continue }
            displays[id]?.plan = plan
            display.surface.schedule(fps: plan.fps)
        }
    }

    var status: String {
        guard !displays.isEmpty else { return failedDisplays > 0 ? "Metal renderer unavailable" : "Waiting for a display" }
        let affected = displays.values.filter { $0.surface.renderFailure != nil }
        let active = displays.values.filter { ($0.plan?.fps ?? 0) > 0 && $0.surface.renderFailure == nil }
        guard let first = active.sorted(by: { $0.id < $1.id }).first, let plan = first.plan else {
            if !affected.isEmpty { return "Renderer interrupted · pause and resume to retry" }
            return displays.values.compactMap { $0.plan?.reason }.sorted().first ?? "Paused"
        }
        let detail = String(format: "%.1f / %d FPS", first.surface.measuredFPS, plan.fps)
        let suffix = displays.count > 1 ? " · \(active.count)/\(displays.count) displays" : ""
        let error = failedDisplays > 0 || !affected.isEmpty ? " · display error" : ""
        return "\(plan.reason) · \(detail)\(suffix)\(error)"
    }

    private func removeDisplay(_ id: CGDirectDisplayID) {
        guard let display = displays.removeValue(forKey: id) else { return }
        display.surface.schedule(fps: 0)
        display.window.orderOut(nil)
        display.window.contentView = nil
        display.window.close()
    }

    func stop() {
        subscription = nil
        refresh?.cancel()
        refresh = nil
        power = nil
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
        for id in Array(displays.keys) { removeDisplay(id) }
    }
}
