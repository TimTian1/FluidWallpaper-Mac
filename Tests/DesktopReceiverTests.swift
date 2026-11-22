import AppKit

/// The same system process owns desktop widgets and the Notification Center panel.
@main
enum DesktopReceiverTests {
    @MainActor static func main() {
        let icon = Int(CGWindowLevelForKey(.desktopIconWindow))
        let widgets = "com.apple.notificationcenterui"
        precondition(DesktopHitTest.classify(layer: icon + 2, bundle: widgets) == .desktop)
        for layer in [icon + 1, icon + 3, 0, 23, Int(CGWindowLevelForKey(.popUpMenuWindow))] {
            precondition(DesktopHitTest.classify(layer: layer, bundle: widgets) == .other)
        }
        precondition(DesktopHitTest.classify(layer: icon + 2, bundle: "example.app") == .other)
        precondition(DesktopHitTest.classify(layer: icon + 2, bundle: nil) == .other)
        precondition(DesktopHitTest.classify(layer: icon, bundle: "com.apple.finder") == .desktop)
        precondition(DesktopHitTest.classify(layer: 0, bundle: "com.apple.finder") == .other)
        print("PASS desktop widget receiver, Notification Center panel and foreground window classification")
    }
}
