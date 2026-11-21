import Foundation

/// Limited Launch Services commands shared by the host's URL handler and settings.
/// Links set explicit values so repeated delivery produces the same result.
enum WidgetCommand: Equatable {
    case settings
    case theme(ColorTheme)
    case fps(Int)
    case pause(Bool)
    case bloom(Bool)
    case sunrays(Bool)
    case mouse(Bool)
    case quality(PerformanceMode)

    init?(url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "fluidwallpaper", parts.user == nil,
              parts.password == nil, parts.port == nil, parts.query == nil,
              parts.fragment == nil else { return nil }
        if parts.host == "settings" && (parts.path.isEmpty || parts.path == "/") {
            self = .settings
            return
        }
        guard parts.host == "control" else { return nil }
        let path = parts.path.components(separatedBy: "/")
        guard path.count == 3, path[0].isEmpty else { return nil }
        let value = path[2]
        switch path[1] {
        case "theme":
            guard let theme = ColorTheme(rawValue: value) else { return nil }
            self = .theme(theme)
        case "fps":
            guard let fps = Int(value), String(fps) == value, WallpaperSettings.frameRates.contains(fps) else { return nil }
            self = .fps(fps)
        case "quality":
            switch value {
            case "eco": self = .quality(.eco)
            case "balanced": self = .quality(.balanced)
            case "high": self = .quality(.high)
            default: return nil
            }
        case "pause", "bloom", "sunrays", "mouse":
            guard value == "on" || value == "off" else { return nil }
            let enabled = value == "on"
            switch path[1] {
            case "pause": self = .pause(enabled)
            case "bloom": self = .bloom(enabled)
            case "sunrays": self = .sunrays(enabled)
            default: self = .mouse(enabled)
            }
        default: return nil
        }
    }

    func apply(to settings: inout WallpaperSettings) {
        switch self {
        case .settings: break
        case .theme(let theme): settings.theme = theme
        case .fps(let fps): settings.fps = fps
        case .pause(let value): settings.manuallyPaused = value
        case .bloom(let value): settings.bloomEnabled = value
        case .sunrays(let value): settings.sunraysEnabled = value
        case .mouse(let value): settings.mouseEnabled = value
        case .quality(let mode): settings.applyPreset(mode)
        }
    }
}
