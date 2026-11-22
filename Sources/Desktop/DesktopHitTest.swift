import AppKit

/// Classifies the receiver of a hypothetical mouse-down at an AppKit screen point.
/// The query generates no event. Click-through overlays follow their underlying destination.
@MainActor
final class DesktopHitTest {
    enum Receiver {
        case desktop, dock, menuBar, other
    }
    private var lastWindow: Int?
    private var lastReceiver: Receiver = .other

    func allowsInteraction(at point: CGPoint, wallpaper: NSWindow) -> Bool {
        let desktopLevel = Int(CGWindowLevelForKey(.desktopWindow))
        guard wallpaper.level.rawValue == desktopLevel + 1, wallpaper.ignoresMouseEvents,
              wallpaper.isVisible, wallpaper.isOnActiveSpace, wallpaper.occlusionState.contains(.visible),
              wallpaper.frame.contains(point), let screen = wallpaper.screen else { return false }

        let hit = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        // On bare desktop the OS may have no input receiver. A failed lookup for
        // a real receiver remains ineligible, even in the normally reserved strips.
        if hit == 0 || hit == wallpaper.windowNumber { return true }
        if hit != lastWindow {
            lastWindow = hit
            lastReceiver = identifyWindow(hit)
        }
        switch lastReceiver {
        case .desktop, .dock: return true
        case .menuBar:
            let barHeight = max(NSStatusBar.system.thickness,
                                screen.frame.maxY - screen.visibleFrame.maxY)
            return point.y >= screen.frame.maxY - barHeight
        case .other: return false
        }
    }

    private func identifyWindow(_ number: Int) -> Receiver {
        guard let id = CGWindowID(exactly: number), id != kCGNullWindowID,
              let record = (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]])?.first,
              let layer = record[kCGWindowLayer as String] as? Int else { return .other }
        let pid = record[kCGWindowOwnerPID as String] as? Int32
        let bundle = pid.flatMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }
        return Self.classify(layer: layer, bundle: bundle)
    }

    static func classify(layer: Int, bundle: String?) -> Receiver {
        if layer == Int(CGWindowLevelForKey(.mainMenuWindow)) ||
           layer == Int(CGWindowLevelForKey(.statusWindow)) { return .menuBar }
        if layer == Int(CGWindowLevelForKey(.dockWindow)) && bundle == "com.apple.dock" { return .dock }
        let iconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
        // WidgetKit's desktop tiles on macOS 27 are NotificationCenter windows
        // two levels above the Finder icons. Its panel uses a foreground layer.
        if layer == iconLevel + 2 && bundle == "com.apple.notificationcenterui" { return .desktop }
        if layer == iconLevel {
            return bundle == "com.apple.finder" ? .desktop : .other
        }
        guard layer <= Int(CGWindowLevelForKey(.desktopWindow)) else { return .other }
        switch bundle {
        case "com.apple.finder", "com.apple.WindowManager", "com.apple.dock",
             "com.apple.wallpaper.agent", "com.apple.Wallpaper": return .desktop
        default: return .other
        }
    }
}
