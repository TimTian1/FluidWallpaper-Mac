import Foundation
#if !FLUID_LINK_CONTROLS
import AppIntents
import AppKit
#endif

/// Stable wire values also understood by the host's WidgetCommand allowlist.
enum ControlAction: String {
    case theme, fps, quality, pause, bloom, sunrays, mouse

    func accepts(_ value: String) -> Bool {
        switch self {
        case .theme: return ["Neon", "Tide", "Ember", "Custom"].contains(value)
        case .fps: return ["15", "30", "60"].contains(value)
        case .quality: return ["eco", "balanced", "high"].contains(value)
        case .pause, .bloom, .sunrays, .mouse: return ["on", "off"].contains(value)
        }
    }

    func url(_ value: String) -> URL {
        URL(string: "fluidwallpaper://control/\(rawValue)/\(value)")!
    }

    func matches(_ value: String, in state: WidgetControlState) -> Bool {
        switch self {
        case .theme: return state.theme == value
        case .fps: return String(state.fps) == value
        case .quality: return state.quality == value
        case .pause: return state.paused == (value == "on")
        case .bloom: return state.bloom == (value == "on")
        case .sunrays: return state.sunrays == (value == "on")
        case .mouse: return state.mouse == (value == "on")
        }
    }
}

#if !FLUID_LINK_CONTROLS
private enum ControlError: LocalizedError {
    case notConfirmed
    var errorDescription: String? { "Fluid Wallpaper has not confirmed this change yet." }
}

/// Each click sends a specific setting to the containing app. Its acknowledgement is the
/// same published snapshot that supplies the next timeline. Never persist a predicted value.
struct WallpaperControlIntent: AppIntent {
    static var title: LocalizedStringResource = "Set wallpaper control"
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Control") var control: String
    @Parameter(title: "Value") var setting: String

    init() {}

    init(_ control: ControlAction, _ value: String) {
        self.control = control.rawValue
        self.setting = value
    }

    func perform() async throws -> some IntentResult {
        guard let action = ControlAction(rawValue: control), action.accepts(setting) else {
            throw CocoaError(.validationMissingMandatoryProperty)
        }
        // Target our own installation even when another build registered the URL scheme.
        let host = Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        guard Bundle(url: host)?.bundleIdentifier == "io.github.TimTian1.FluidWallpaper" else {
            throw CocoaError(.fileNoSuchFile)
        }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = false
        _ = try await NSWorkspace.shared.open([action.url(setting)], withApplicationAt: host,
                                              configuration: options)
        for _ in 0..<20 {
            if let state = WidgetControlState.read(), action.matches(setting, in: state) {
                return .result()
            }
            try await Task.sleep(nanoseconds: 75_000_000)
        }
        // Allow WidgetKit to reconcile optimistic switches to the actual persisted state.
        throw ControlError.notConfirmed
    }
}
#endif
