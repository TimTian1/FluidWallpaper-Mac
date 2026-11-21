import Foundation

@main
enum WidgetStateTests {
    @MainActor static func main() {
        let domain = "FluidWallpaper.WidgetStateTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        precondition(WidgetControlState.read(from: domain) == nil)
        let store = SettingsStore(defaults: defaults)
        var reloads = 0
        let publisher = WidgetStatePublisher(store: store, domain: domain) { reloads += 1 }
        func waitForRefresh() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.35)) }
        var state = WidgetControlState.read(from: domain)!
        precondition(state == WidgetControlState(settings: WallpaperSettings()))

        // Writes become visible immediately, including rapid alternating changes.
        store.settings.bloomEnabled = false
        precondition(WidgetControlState.read(from: domain)?.bloom == false)
        store.settings.bloomEnabled = true
        precondition(WidgetControlState.read(from: domain)?.bloom == true)
        store.settings.applyPreset(.eco)
        store.settings.theme = .custom
        store.settings.customPalette = [RGBColor(1,0,0),RGBColor(0,1,0),RGBColor(0,0,1),RGBColor(0.5,0.5,0.5)]
        store.settings.fps = 15
        store.settings.manuallyPaused = true
        store.settings.mouseEnabled = false
        state = WidgetControlState.read(from: domain)!
        precondition(state.quality == "eco" && state.theme == "Custom" && state.fps == 15)
        precondition(!state.bloom && !state.sunrays && !state.mouse && state.paused)
        precondition(state.customColors == [0xFF0000,0x00FF00,0x0000FF,0x808080])
        waitForRefresh()
        precondition(reloads == 1)
        store.settings.speed = 1.8
        waitForRefresh()
        precondition(reloads == 1, "Unrepresented changes should not invalidate the widget.")
        precondition(WidgetControlState(settings: SettingsStore(defaults: defaults).settings) == state)
        store.settings.mouseEnabled = true
        publisher.stop()
        precondition(reloads == 2, "Quitting while a refresh is pending should flush it.")
        CFPreferencesSetAppValue(WidgetControlState.key as CFString, Data([0xFF]) as CFData, domain as CFString)
        CFPreferencesAppSynchronize(domain as CFString)
        precondition(WidgetControlState.read(from: domain) == nil)
        print("PASS widget state publication, rapid switches, palette swatches, reload coalescing and corrupt-state recovery")
    }
}
