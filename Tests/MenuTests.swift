import AppKit

// Interactive-session test. It briefly opens the real SwiftUI Settings window.
@main
enum MenuTests {
    @MainActor static func main() {
        let application = NSApplication.shared
        let previous = NSWorkspace.shared.frontmostApplication
        application.setActivationPolicy(.accessory)
        application.finishLaunching()
        let suite = "FluidWallpaper.MenuTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            defaults.removePersistentDomain(forName: suite)
            if let previous, previous.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                previous.activate(options: [])
            }
        }
        let store = SettingsStore(defaults: defaults)
        let controls = WallpaperControls(store: store, status: { "Running · 30 FPS" })
        let menu = controls.menu
        func update() { controls.menuNeedsUpdate(menu) }
        func choose(_ title: String, in source: NSMenu) {
            let index = source.indexOfItem(withTitle: title)
            precondition(index >= 0, "Missing menu item: \(title)")
            precondition(source.item(at: index)?.isEnabled == true)
            source.performActionForItem(at: index)
        }

        update()
        precondition(menu.items.first?.title == "Running · 30 FPS")
        choose("Pause Animation", in: menu)
        precondition(store.settings.manuallyPaused)
        update()
        choose("Resume Animation", in: menu)
        precondition(!store.settings.manuallyPaused)
        choose("Desktop Mouse Interaction", in: menu)
        precondition(!store.settings.mouseEnabled)
        update()
        precondition(menu.item(withTitle: "Desktop Mouse Interaction")?.state == .off)
        guard let submenu = menu.item(withTitle: "Quality Preset")?.submenu else {
            fatalError("Missing quality choices")
        }
        choose(PerformanceMode.eco.rawValue, in: submenu)
        precondition(store.settings.performanceMode == .eco && !store.settings.bloomEnabled)
        precondition(SettingsStore(defaults: defaults).settings == store.settings)
        precondition(menu.indexOfItem(withTitle: "Open at Login") >= 0)
        choose("Settings…", in: menu)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.4))
        guard let window = application.windows.first(where: { $0.title == "Fluid Wallpaper Settings" }) else {
            fatalError("Missing settings window")
        }
        precondition(window.isVisible && window.contentView != nil)
        window.close()
        precondition(!window.isVisible)
        print("AppKit menu actions, persisted changes and SwiftUI settings window passed")
    }
}
