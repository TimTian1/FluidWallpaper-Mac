#if SETTINGS_TESTS
import Foundation

@main
struct SettingsTests {
    static func main() throws {
        let suite = "FluidWallpaperTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(defaults: defaults)
        precondition(store.settings == WallpaperSettings())
        precondition(store.settings.fps == 30 && store.settings.resolution == 128)
        precondition(store.settings.palette.count == 4 && store.settings.fixedMouseColor == nil)

        store.settings.fps = 60
        store.settings.applyPreset(.eco)
        precondition(store.settings.fps == 60 && store.settings.resolution == 96)
        precondition(!store.settings.bloomEnabled && !store.settings.sunraysEnabled)
        store.settings.applyPreset(.high)
        precondition(store.settings.resolution == 192 && store.settings.sunraysEnabled)
        store.settings.applyPreset(.balanced)
        precondition(store.settings.resolution == 128 && store.settings.bloomEnabled)
        store.settings.useMouseColor = true
        store.settings.mouseColor = RGBColor(0.2, 0.3, 0.4)
        store.settings.theme = .custom
        store.settings.customPalette[2] = RGBColor(1.0, 0.0, 0.5)
        store.settings.manuallyPaused = true
        store.settings.batteryMode = .pause
        let restored = SettingsStore(defaults: defaults)
        precondition(restored.settings == store.settings)
        precondition(restored.settings.fixedMouseColor == store.settings.mouseColor)
        precondition(restored.settings.palette[2] == RGBColor(1.0, 0.0, 0.5))

        let key = "wallpaper.settings.v1"
        let partial: [String: Any] = ["fps": 15, "resolution": 3000, "diffusion": -3, "customPalette": []]
        defaults.set(try JSONSerialization.data(withJSONObject: partial), forKey: key)
        let migrated = SettingsStore(defaults: defaults).settings
        precondition(migrated.fps == 15 && migrated.resolution == 128)
        precondition(migrated.diffusion == 0 && migrated.customPalette == ColorTheme.neonPalette)
        precondition(migrated.batteryMode == .limitFPS)
        defaults.set(Data("invalid data".utf8), forKey: key)
        precondition(SettingsStore(defaults: defaults).settings == WallpaperSettings())
        print("Settings tests passed (defaults, presets, palette, persistence, migration, invalid data).")
    }
}
#endif
