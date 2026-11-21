import Combine
import Foundation

struct RGBColor: Codable, Equatable {
    var red: Double
    var green: Double
    var blue: Double

    init(_ red: Double, _ green: Double, _ blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    fileprivate var clamped: RGBColor {
        RGBColor(red.clamped(to: 0...1), green.clamped(to: 0...1), blue.clamped(to: 0...1))
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Self>) -> Double {
        min(range.upperBound, max(range.lowerBound, self))
    }
}

enum ColorTheme: String, Codable, CaseIterable {
    case neon = "Neon"
    case tide = "Tide"
    case ember = "Ember"
    case custom = "Custom"

    static let neonPalette = [
        RGBColor(0.04, 0.24, 1), RGBColor(0.46, 0.08, 1),
        RGBColor(0.02, 0.91, 0.98), RGBColor(1, 0.13, 0.58)
    ]
}

enum PerformanceMode: String, Codable, CaseIterable {
    case eco = "Energy Saver"
    case balanced = "Balanced"
    case high = "High Quality"
}

enum BatteryMode: String, Codable, CaseIterable {
    case limitFPS = "Limit to 15 FPS"
    case pause = "Pause animation"
}

struct WallpaperSettings: Codable, Equatable {
    static let frameRates = [15, 30, 60]
    static let resolutions = [64, 96, 128, 192, 256]

    var fps = 30
    var resolution = 128
    var speed = 1.0
    var diffusion = 0.18
    var colorSpeed = 0.65
    var mouseEnabled = true
    var mouseStrength = 1.0
    var mouseRadius = 0.045
    var useMouseColor = false
    var mouseColor = RGBColor(0.16, 0.75, 1)
    var bloomEnabled = true
    var bloomStrength = 0.55
    var sunraysEnabled = true
    var sunraysStrength = 0.25
    var background = RGBColor(0, 0, 0)
    var theme: ColorTheme = .neon
    var customPalette = ColorTheme.neonPalette
    var performanceMode: PerformanceMode = .balanced
    var batteryMode: BatteryMode = .limitFPS
    var pauseFullscreen = true
    var manuallyPaused = false

    var fixedMouseColor: RGBColor? { useMouseColor ? mouseColor : nil }

    var palette: [RGBColor] {
        switch theme {
        case .neon: return ColorTheme.neonPalette
        case .tide:
            return [RGBColor(0.04, 0.23, 0.62), RGBColor(0.00, 0.62, 0.79),
                    RGBColor(0.14, 0.95, 0.73), RGBColor(0.48, 0.75, 1.00)]
        case .ember:
            return [RGBColor(0.78, 0.06, 0.10), RGBColor(1.00, 0.29, 0.04),
                    RGBColor(1.00, 0.67, 0.14), RGBColor(0.76, 0.10, 0.43)]
        case .custom: return customPalette
        }
    }

    mutating func applyPreset(_ mode: PerformanceMode) {
        performanceMode = mode
        switch mode {
        case .eco:
            resolution = 96
            bloomEnabled = false
            sunraysEnabled = false
        case .balanced:
            resolution = 128
            bloomEnabled = true
            sunraysEnabled = true
        case .high:
            resolution = 192
            bloomEnabled = true
            sunraysEnabled = true
        }
    }

    fileprivate mutating func normalize() {
        if !Self.frameRates.contains(fps) { fps = 30 }
        if !Self.resolutions.contains(resolution) { resolution = 128 }
        speed = speed.clamped(to: 0.2...2)
        diffusion = diffusion.clamped(to: 0...1)
        colorSpeed = colorSpeed.clamped(to: 0...2)
        mouseStrength = mouseStrength.clamped(to: 0.1...3)
        mouseRadius = mouseRadius.clamped(to: 0.01...0.15)
        bloomStrength = bloomStrength.clamped(to: 0...2)
        sunraysStrength = sunraysStrength.clamped(to: 0...1)
        mouseColor = mouseColor.clamped
        background = background.clamped
        customPalette = customPalette.count == 4 ? customPalette.map(\.clamped) : ColorTheme.neonPalette
    }
}

final class SettingsStore: ObservableObject {
    private let defaults: UserDefaults
    private static let key = "wallpaper.settings.v1"

    @Published var settings: WallpaperSettings {
        didSet {
            if settings != oldValue, let data = try? JSONEncoder().encode(settings) {
                defaults.set(data, forKey: Self.key)
            }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.settings = Self.load(from: defaults)
    }

    private static func load(from defaults: UserDefaults) -> WallpaperSettings {
        let factory = WallpaperSettings()
        guard let storedData = defaults.data(forKey: key),
              let stored = try? JSONSerialization.jsonObject(with: storedData) as? [String: Any],
              let factoryData = try? JSONEncoder().encode(factory),
              var merged = try? JSONSerialization.jsonObject(with: factoryData) as? [String: Any] else {
            return factory
        }
        // New fields inherit their factory defaults when opening an older preferences file.
        merged.merge(stored) { _, saved in saved }
        guard let data = try? JSONSerialization.data(withJSONObject: merged),
              var result = try? JSONDecoder().decode(WallpaperSettings.self, from: data) else { return factory }
        result.normalize()
        return result
    }
}
