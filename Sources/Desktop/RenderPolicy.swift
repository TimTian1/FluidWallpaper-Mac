import Foundation

struct RenderPlan: Equatable {
    let fps: Int
    let reason: String

    static func choose(settings: WallpaperSettings, onBattery: Bool,
                       suspended: Bool, displaySleeping: Bool, desktopCovered: Bool,
                       fullScreen: Bool) -> Self {
        if suspended || displaySleeping { return Self(fps: 0, reason: "Screen or session inactive") }
        if settings.manuallyPaused { return Self(fps: 0, reason: "Paused manually") }
        if onBattery && settings.batteryMode == .pause { return Self(fps: 0, reason: "Paused on battery") }
        if settings.pauseFullscreen && fullScreen { return Self(fps: 0, reason: "Full-screen app") }
        if desktopCovered { return Self(fps: 0, reason: "Desktop covered") }
        if onBattery { return Self(fps: min(settings.fps, 15), reason: "Battery") }
        return Self(fps: settings.fps, reason: "Running")
    }
}
