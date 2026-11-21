import AppKit
import SwiftUI

@MainActor
final class WallpaperControls: NSObject, NSMenuDelegate, NSWindowDelegate {
    private let store: SettingsStore
    private let status: () -> String
    private let login = LoginItem()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let menu = NSMenu()
    private var window: NSWindow?

    init(store: SettingsStore, status: @escaping () -> String) {
        self.store = store
        self.status = status
        super.init()
        if let button = item.button {
            if let icon = NSImage(systemSymbolName: "water.waves", accessibilityDescription: "Fluid Wallpaper") {
                icon.isTemplate = true
                button.image = icon
            } else {
                button.title = "≈"
            }
            button.toolTip = "Fluid Wallpaper"
            button.setAccessibilityLabel("Fluid Wallpaper")
        }
        menu.delegate = self
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        let state = menu.addItem(withTitle: status(), action: nil, keyEquivalent: "")
        state.isEnabled = false
        menu.addItem(.separator())
        add("Settings…", #selector(showSettings), key: ",")
        add(store.settings.manuallyPaused ? "Resume Animation" : "Pause Animation", #selector(togglePause))
        add("Desktop Mouse Interaction", #selector(toggleMouse)).state = store.settings.mouseEnabled ? .on : .off
        let quality = menu.addItem(withTitle: "Quality Preset", action: nil, keyEquivalent: "")
        let choices = NSMenu()
        for mode in PerformanceMode.allCases {
            let choice = choices.addItem(withTitle: mode.rawValue, action: #selector(setQuality(_:)), keyEquivalent: "")
            choice.target = self
            choice.representedObject = mode.rawValue
            choice.state = store.settings.performanceMode == mode ? .on : .off
        }
        menu.setSubmenu(choices, for: quality)
        login.refresh()
        add("Open at Login", #selector(toggleLogin)).state = login.requested ? .on : .off
        if login.needsApproval { add("Approve in Login Items…", #selector(approveLogin)) }
        menu.addItem(.separator())
        add("Quit Fluid Wallpaper", #selector(quit), key: "q")
    }

    @discardableResult private func add(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        entry.target = self
        return entry
    }

    @objc private func togglePause() { store.settings.manuallyPaused.toggle() }
    @objc private func toggleMouse() { store.settings.mouseEnabled.toggle() }
    @objc private func setQuality(_ sender: NSMenuItem) {
        if let value = sender.representedObject as? String, let mode = PerformanceMode(rawValue: value) {
            store.settings.applyPreset(mode)
        }
    }

    @objc private func toggleLogin() {
        login.setEnabled(!login.requested)
        if login.errorMessage != nil || login.needsApproval { openSettings() }
    }

    @objc private func approveLogin() { login.openLoginItems() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func showSettings() { openSettings() }

    func openSettings() {
        if window == nil {
            let view = SettingsView(store: store, login: login)
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Fluid Wallpaper Settings"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.setFrameAutosaveName("FluidWallpaper.Settings")
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
