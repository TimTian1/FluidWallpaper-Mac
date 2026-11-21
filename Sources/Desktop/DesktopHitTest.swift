import AppKit

/// Classifies the receiver of a hypothetical mouse-down at an AppKit screen point.
/// No event is generated. Click-through overlays follow the underlying input destination.
@MainActor
final class DesktopHitTest {
    private var lastWindow: Int?
    private var lastWasDesktop = false

    func isDesktop(at point: CGPoint, wallpaper: NSWindow) -> Bool {
        let desktopLevel = Int(CGWindowLevelForKey(.desktopWindow))
        guard wallpaper.level.rawValue == desktopLevel + 1, wallpaper.ignoresMouseEvents,
              wallpaper.isVisible, wallpaper.isOnActiveSpace, wallpaper.occlusionState.contains(.visible),
              wallpaper.frame.contains(point), let screen = wallpaper.screen,
              screen.visibleFrame.contains(point) else { return false }

        let hit = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        // A bare desktop can have no mouse-down window at all. Failed metadata lookups
        // for nonzero IDs below never use this path.
        if hit == 0 { return true }
        if hit == wallpaper.windowNumber { return true }
        if hit == lastWindow { return lastWasDesktop }
        lastWindow = hit
        lastWasDesktop = identifyWindow(hit, desktopLevel: desktopLevel)
        return lastWasDesktop
    }

    private func identifyWindow(_ number: Int, desktopLevel: Int) -> Bool {
        guard let id = CGWindowID(exactly: number), id != kCGNullWindowID,
              let record = (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]])?.first,
              let layer = record[kCGWindowLayer as String] as? Int,
              layer <= Int(CGWindowLevelForKey(.desktopIconWindow)),
              let pid = record[kCGWindowOwnerPID as String] as? Int32,
              let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else { return false }

        if layer == Int(CGWindowLevelForKey(.desktopIconWindow)) {
            return bundle == "com.apple.finder"
        }
        guard layer <= desktopLevel else { return false }
        switch bundle {
        case "com.apple.finder", "com.apple.WindowManager", "com.apple.dock",
             "com.apple.wallpaper.agent", "com.apple.Wallpaper":
            return true
        default:
            return false
        }
    }
}
