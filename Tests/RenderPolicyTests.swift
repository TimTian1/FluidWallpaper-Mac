import Foundation

@main
enum RenderPolicyTests {
    static func main() {
        var settings = WallpaperSettings()
        func decide(battery: Bool = false, suspended: Bool = false, sleeping: Bool = false,
                    covered: Bool = false, fullScreen: Bool = false) -> RenderPlan {
            RenderPlan.choose(settings: settings, onBattery: battery, suspended: suspended,
                displaySleeping: sleeping, desktopCovered: covered, fullScreen: fullScreen)
        }
        for fps in [15, 30, 60] {
            settings.fps = fps
            precondition(decide().fps == fps)
            precondition(decide(battery: true).fps == 15)
            precondition(decide(sleeping: true).fps == 0)
            precondition(decide(suspended: true).fps == 0)
            precondition(decide(fullScreen: true).fps == 0)
            precondition(decide(covered: true).fps == 0)
        }
        settings.batteryMode = .pause
        precondition(decide(battery: true).fps == 0 && decide().fps == 60)
        settings.pauseFullscreen = false
        precondition(decide(fullScreen: true).fps == 60)
        precondition(decide(covered: true, fullScreen: true).fps == 0)
        settings.manuallyPaused = true
        precondition(decide().fps == 0 && decide(battery: true).fps == 0)
        settings.manuallyPaused = false
        precondition(decide().fps == 60)
        print("Power, full-screen, occlusion and manual pause policy checks passed")
    }
}
