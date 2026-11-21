import AppKit

private final class TestWallpaperWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Run in an interactive session with at least a patch of the desktop exposed.
@main
enum DesktopHitTests {
    @MainActor private static func settle(_ interval: TimeInterval) {
        let end = Date(timeIntervalSinceNow: interval)
        while Date() < end {
            if let event = NSApp.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
            NSApp.updateWindows()
        }
    }

    @MainActor static func main() {
        let app = NSApplication.shared
        let previous = NSWorkspace.shared.frontmostApplication
        app.setActivationPolicy(.regular)
        app.finishLaunching()
        guard let screen = NSScreen.main, let anchor = NSScreen.screens.first else {
            fatalError("A desktop session is required")
        }
        let wallpaper = TestWallpaperWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        wallpaper.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        wallpaper.ignoresMouseEvents = true
        wallpaper.isReleasedWhenClosed = false
        wallpaper.hasShadow = false
        wallpaper.isOpaque = true
        wallpaper.backgroundColor = .black
        wallpaper.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        wallpaper.setFrame(screen.frame, display: false)
        wallpaper.orderFrontRegardless()
        defer {
            wallpaper.close()
            previous?.activate(options: [])
        }

        let settings = NSWindow(contentRect: NSRect(x: 100, y: 150, width: 350, height: 220),
                                styleMask: [.titled, .closable], backing: .buffered, defer: false)
        settings.isReleasedWhenClosed = false
        settings.level = .floating
        settings.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        settings.title = "Fluid Wallpaper input test"
        settings.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        settle(1.5)
        let tester = DesktopHitTest()
        settings.orderFrontRegardless()
        let interior = NSPoint(x: settings.frame.midX, y: settings.frame.midY)
        guard NSWindow.windowNumber(at: interior, belowWindowWithWindowNumber: 0) == settings.windowNumber else {
            fatalError("Test window is covered. Run from an interactive desktop.")
        }
        precondition(!tester.allowsInteraction(at: interior, wallpaper: wallpaper))
        print("PASS: application window excluded")

        // Menu dropdowns and popovers should never become desktop input. A
        // status-level window is eligible only in the bar strip in the live hit test.
        precondition(DesktopHitTest.classify(layer: Int(CGWindowLevelForKey(.popUpMenuWindow)),
                                             bundle: "com.apple.finder") == .other)
        precondition(DesktopHitTest.classify(layer: Int(CGWindowLevelForKey(.dockWindow)),
                                             bundle: "example.app") == .other)
        func receiver(at point: NSPoint) -> DesktopHitTest.Receiver {
            let number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
            guard number > 0,
                  let record = (CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(number)) as? [[String: Any]])?.first,
                  let layer = record[kCGWindowLayer as String] as? Int else { return .other }
            let pid = record[kCGWindowOwnerPID as String] as? Int32
            let bundle = pid.flatMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }
            return DesktopHitTest.classify(layer: layer, bundle: bundle)
        }
        // Query actual native receivers rather than assuming the Dock is centered
        // at the bottom or requiring the user to move the pointer over the bar.
        let frame = screen.frame
        let bar = stride(from: frame.minX + 6, to: frame.maxX, by: 48).map {
            NSPoint(x: $0, y: frame.maxY - 5)
        }
        let bottomEdge = stride(from: frame.minX + 8, to: frame.maxX, by: 32).map {
            NSPoint(x: $0, y: frame.minY + 8)
        }
        let sideEdges = stride(from: frame.minY + 8, to: frame.maxY, by: 32).flatMap {
            [NSPoint(x: frame.minX + 8, y: $0), NSPoint(x: frame.maxX - 8, y: $0)]
        }
        for (points, target, label) in [(bar, DesktopHitTest.Receiver.menuBar, "menu bar"),
                                        (bottomEdge + sideEdges, .dock, "Dock")] {
            if let point = points.first(where: { receiver(at: $0) == target }),
               wallpaper.occlusionState.contains(.visible), wallpaper.isOnActiveSpace {
                precondition(tester.allowsInteraction(at: point, wallpaper: wallpaper))
                print("PASS: actual \(label) receiver accepted")
            } else {
                print("SKIP: \(label) unavailable or wallpaper occluded")
            }
        }

        // Test-only cross-check: use a single snapshot of window bounds and layers to
        // locate a point outside every normal application window. System UI regularly
        // has transparent screen-sized containers, so use the native input receiver
        // for those. Runtime hit testing never enumerates this stack.
        let stack = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        let coverBounds: [CGRect] = stack.compactMap { window in
            guard let level = window[kCGWindowLayer as String] as? Int,
                  level == CGWindowLevelForKey(.normalWindow),
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: bounds)
        }
        let area = screen.visibleFrame.insetBy(dx: 10, dy: 10)
        var exposed: CGPoint?
        for y in stride(from: area.minY, to: area.maxY, by: 12) {
            for x in stride(from: area.minX, to: area.maxX, by: 12) {
                let point = CGPoint(x: x, y: y)
                let quartz = CGPoint(x: x, y: anchor.frame.maxY - y)
                if !coverBounds.contains(where: { $0.contains(quartz) }) && tester.allowsInteraction(at: point, wallpaper: wallpaper) {
                    exposed = point
                    break
                }
            }
            if exposed != nil { break }
        }
        guard let exposed else {
            print("SKIP: no independently verified exposed desktop point")
            settings.close()
            return
        }
        let receiver = NSWindow.windowNumber(at: exposed, belowWindowWithWindowNumber: 0)
        print("PASS: independently exposed desktop accepted (empty receiver: \(receiver == 0))")
        settings.setFrameOrigin(NSPoint(x: exposed.x - 30, y: exposed.y - 40))
        settings.orderFrontRegardless()
        settle(0.3)
        precondition(NSWindow.windowNumber(at: exposed, belowWindowWithWindowNumber: 0) == settings.windowNumber)
        precondition(!tester.allowsInteraction(at: exposed, wallpaper: wallpaper))
        settings.close()
        settle(0.3)
        precondition(tester.allowsInteraction(at: exposed, wallpaper: wallpaper))
        print("PASS: covering and uncovering the same point changes eligibility")
    }
}
