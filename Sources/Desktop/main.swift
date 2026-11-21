import AppKit

@MainActor
final class WallpaperDelegate: NSObject, NSApplicationDelegate {
    private var manager: DesktopManager?
    private var controls: WallpaperControls?
    private var diagnostics: DesktopDiagnostics?
    private var temporarySuite: String?
    var exitCode: Int32 = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = ProcessInfo.processInfo.arguments
        let preview = args.contains("--diagnostics-preview")
        let testing = preview || args.contains("--diagnostics")
        let store: SettingsStore
        if testing {
            let suite = "FluidWallpaper.Diagnostics." + UUID().uuidString
            temporarySuite = suite
            guard let defaults = UserDefaults(suiteName: suite) else {
                exit(2)
            }
            store = SettingsStore(defaults: defaults)
        } else {
            store = SettingsStore()
        }
        let manager = DesktopManager(store: store)
        self.manager = manager
        controls = WallpaperControls(store: store, status: { [weak manager] in manager?.status ?? "Starting" })
        if testing {
            var sample: Double = 5
            if let index = args.firstIndex(of: "--sample-seconds") {
                guard args.indices.contains(index + 1), let value = Double(args[index + 1]),
                      value.isFinite, (1...86400).contains(value) else {
                    fputs("--sample-seconds expects a number between 1 and 86400\n", stderr)
                    cleanUp()
                    exit(2)
                }
                sample = value
            }
            diagnostics = DesktopDiagnostics(desktop: manager, store: store, seconds: sample, preview: preview) { [weak self] ok in
                self?.exitCode = ok ? 0 : 1
                NSApp.stop(nil)
                // Wake the event loop if the final timer fired while no input event was pending.
                if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero,
                    modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                    subtype: 0, data1: 0, data2: 0) {
                    NSApp.postEvent(event, atStart: false)
                }
            }
            diagnostics?.run()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        controls?.openSettings()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) { cleanUp() }

    func cleanUp() {
        manager?.stop()
        manager = nil
        controls = nil
        diagnostics = nil
        if let temporarySuite {
            UserDefaults.standard.removePersistentDomain(forName: temporarySuite)
            self.temporarySuite = nil
        }
    }
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let delegate = WallpaperDelegate()
    application.setActivationPolicy(.accessory)
    application.delegate = delegate
    application.run()
    delegate.cleanUp()
    exit(delegate.exitCode)
}
