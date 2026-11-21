import AppKit
import WidgetKit

@MainActor
final class WallpaperDelegate: NSObject, NSApplicationDelegate {
    private var store: SettingsStore?
    private var widgetStatePublisher: WidgetStatePublisher?
    private var pendingCommands: [WidgetCommand] = []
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
        self.store = store
        if !testing { widgetStatePublisher = WidgetStatePublisher(store: store) }
        let manager = DesktopManager(store: store)
        self.manager = manager
        controls = WallpaperControls(store: store, status: { [weak manager] in manager?.status ?? "Starting" })
        for command in pendingCommands { handle(command) }
        pendingCommands.removeAll()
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

    func application(_ application: NSApplication, open urls: [URL]) {
        for command in urls.compactMap(WidgetCommand.init(url:)) {
            if store == nil {
                // Launch Services may deliver URL events before didFinishLaunching.
                pendingCommands.append(command)
            } else {
                handle(command)
            }
        }
    }

    private func handle(_ command: WidgetCommand) {
        guard let store else { return }
        if command == .settings {
            controls?.openSettings()
        } else {
            var updated = store.settings
            command.apply(to: &updated)
            if updated != store.settings { store.settings = updated }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        controls?.openSettings()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) { cleanUp() }

    func cleanUp() {
        widgetStatePublisher?.stop()
        widgetStatePublisher = nil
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

// Read the widget configuration for this bundle without starting another wallpaper
// manager, opening Settings or changing the user's widgets.
if CommandLine.arguments.contains("--widget-status") {
    DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
        fputs("Timed out while querying WidgetKit.\n", stderr)
        exit(2)
    }
    WidgetCenter.shared.getCurrentConfigurations { result in
        switch result {
        case .success(let entries):
            let controls = entries.filter { $0.kind == "FluidWallpaperControls" }
            print("Configured Fluid Wallpaper widgets: \(controls.count)")
            for entry in controls {
                print("kind=\(entry.kind) family=\(entry.family)")
            }
            exit(0)
        case .failure(let error):
            fputs("WidgetKit query failed: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
    dispatchMain()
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
