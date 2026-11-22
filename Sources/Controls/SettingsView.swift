import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var login: LoginItem

    var body: some View {
        TabView {
            motion.tabItem { Label("Motion", systemImage: "waveform.path") }
            appearance.tabItem { Label("Colors & Light", systemImage: "paintpalette") }
            energy.tabItem { Label("Power & Startup", systemImage: "battery.75percent") }
        }
        .frame(width: 550, height: 540)
        .onAppear { login.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in login.refresh() }
    }

    private var motion: some View {
        Form {
            Section("Animation") {
                Picker("Frame rate", selection: $store.settings.fps) {
                    ForEach(WallpaperSettings.frameRates, id: \.self) { Text("\($0) FPS").tag($0) }
                }.pickerStyle(.segmented)
                Picker("Simulation grid", selection: $store.settings.resolution) {
                    ForEach(WallpaperSettings.resolutions, id: \.self) { Text("\($0) cells on short edge").tag($0) }
                }
                slider("Fluid speed", $store.settings.speed, 0.2...2)
                slider("Diffusion", $store.settings.diffusion, 0...1)
                slider("Color cycle speed", $store.settings.colorSpeed, 0...2)
            }
            Section("Pointer") {
                Toggle("Stir over the desktop, widgets, Dock and menu bar", isOn: $store.settings.mouseEnabled)
                Group {
                    slider("Strength", $store.settings.mouseStrength, 0.1...3)
                    slider("Radius", $store.settings.mouseRadius, 0.01...0.15, percent: true)
                    Toggle("Use a fixed pointer color", isOn: $store.settings.useMouseColor)
                    if store.settings.useMouseColor {
                        ColorPicker("Pointer color", selection: color($store.settings.mouseColor), supportsOpacity: false)
                    }
                }.disabled(!store.settings.mouseEnabled)
            }
        }.formStyle(.grouped)
    }

    private var appearance: some View {
        Form {
            Section("Palette") {
                Picker("Theme", selection: $store.settings.theme) {
                    ForEach(ColorTheme.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                if store.settings.theme == .custom {
                    HStack {
                        Text("Dye colors")
                        Spacer()
                        ForEach(0..<4, id: \.self) { i in
                            ColorPicker("Dye color \(i + 1)", selection: color($store.settings.customPalette[i]), supportsOpacity: false)
                                .labelsHidden().accessibilityLabel("Dye color \(i + 1)")
                        }
                    }
                }
                ColorPicker("Background", selection: color($store.settings.background), supportsOpacity: false)
            }
            Section("Light") {
                Toggle("Bloom", isOn: $store.settings.bloomEnabled)
                slider("Bloom strength", $store.settings.bloomStrength, 0...2).disabled(!store.settings.bloomEnabled)
                Toggle("Sunrays", isOn: $store.settings.sunraysEnabled)
                slider("Sunray strength", $store.settings.sunraysStrength, 0...1).disabled(!store.settings.sunraysEnabled)
            }
        }.formStyle(.grouped)
    }

    private var energy: some View {
        Form {
            Section("Rendering") {
                Picker("Quality preset", selection: Binding(get: { store.settings.performanceMode }, set: { store.settings.applyPreset($0) })) {
                    ForEach(PerformanceMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Text("Choosing a preset sets the simulation grid, Bloom and Sunrays. You can fine-tune each setting afterward.")
                    .font(.callout).foregroundStyle(.secondary)
                Picker("On battery", selection: $store.settings.batteryMode) {
                    ForEach(BatteryMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Toggle("Pause for detected full-screen apps", isOn: $store.settings.pauseFullscreen)
                Toggle("Pause animation manually", isOn: $store.settings.manuallyPaused)
            }
            Section("Startup") {
                Toggle("Open at login", isOn: Binding(get: { login.requested }, set: login.setEnabled))
                if login.needsApproval {
                    Text("Allow Fluid Wallpaper in Login Items to finish setup.")
                    Button("Open Login Items…") { login.openLoginItems() }
                }
                if let message = login.errorMessage {
                    Text(message).foregroundStyle(.red).textSelection(.enabled)
                }
            }
        }.formStyle(.grouped)
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, percent: Bool = false) -> some View {
        LabeledContent(title) {
            Slider(value: value, in: range).frame(maxWidth: 190).accessibilityLabel(title)
            Text(percent ? String(format: "%.1f%%", value.wrappedValue * 100) : String(format: "%.2f", value.wrappedValue))
                .monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
        }
    }

    private func color(_ value: Binding<RGBColor>) -> Binding<Color> {
        Binding(get: {
            let c = value.wrappedValue
            return Color(.sRGB, red: c.red, green: c.green, blue: c.blue)
        }, set: { selected in
            guard let c = NSColor(selected).usingColorSpace(.sRGB) else { return }
            value.wrappedValue = RGBColor(c.redComponent, c.greenComponent, c.blueComponent)
        })
    }
}
