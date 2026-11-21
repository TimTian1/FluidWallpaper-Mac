import Foundation

@main
enum WidgetCommandTests {
    static func main() {
        let domain = "FluidWallpaper.WidgetCommandTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let store = SettingsStore(defaults: defaults)
        func apply(_ path: String) {
            let url = URL(string: "fluidwallpaper://control/" + path)!
            WidgetCommand(url: url)!.apply(to: &store.settings)
        }
        apply("theme/Tide")
        apply("fps/60")
        apply("quality/eco")
        apply("bloom/on")
        apply("sunrays/on")
        apply("mouse/off")
        apply("pause/on")
        apply("pause/on")
        let saved = SettingsStore(defaults: defaults).settings
        precondition(saved.theme == .tide && saved.fps == 60 && saved.performanceMode == .eco)
        precondition(saved.bloomEnabled && saved.sunraysEnabled && !saved.mouseEnabled && saved.manuallyPaused)
        apply("pause/off")
        precondition(!store.settings.manuallyPaused)
        precondition(WidgetCommand(url: URL(string: "fluidwallpaper://settings")!) == .settings)
        for invalid in ["https://control/fps/60", "fluidwallpaper://control/fps/144",
                        "fluidwallpaper://control/theme/red", "fluidwallpaper://control/bloom/toggle",
                        "fluidwallpaper://user@control/pause/on", "fluidwallpaper://settings?foo=1",
                        "fluidwallpaper://control/fps/15/extra", "fluidwallpaper://control//fps/60"] {
            precondition(WidgetCommand(url: URL(string: invalid)!) == nil)
        }
        print("PASS widget command routes, persistence and validation")
    }
}
