import Foundation

/// One atomic, display-only snapshot shared by the host and widget extension.
struct WidgetControlState: Codable, Equatable {
    static let domain = "io.github.TimTian1.FluidWallpaper.WidgetState"
    static let key = "controls.v1"
    static let kind = "FluidWallpaperControls"

    let theme: String
    let fps: Int
    let quality: String
    let paused: Bool
    let bloom: Bool
    let sunrays: Bool
    let mouse: Bool
    var customColors: [Int] = []

    /// Used only for gallery previews and WidgetKit placeholders.
    static let preview = Self(theme: "Neon", fps: 30, quality: "balanced", paused: false,
                              bloom: true, sunrays: true, mouse: true,
                              customColors: [0x0A3DFF, 0x7514FF, 0x05E8FA, 0xFF2194])

    static func read(from domain: String = domain) -> Self? {
        let appID = domain as CFString
        CFPreferencesAppSynchronize(appID)
        guard let data = CFPreferencesCopyAppValue(key as CFString, appID) as? Data,
              let state = try? JSONDecoder().decode(Self.self, from: data),
              ["Neon", "Tide", "Ember", "Custom"].contains(state.theme),
              [15, 30, 60].contains(state.fps),
              ["eco", "balanced", "high"].contains(state.quality),
              state.customColors.count == 4,
              state.customColors.allSatisfy({ (0...0xFFFFFF).contains($0) }) else { return nil }
        return state
    }
}
