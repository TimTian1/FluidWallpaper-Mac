import SwiftUI
import WidgetKit
#if !FLUID_LINK_CONTROLS
import AppIntents
#endif

private let settingsURL = URL(string: "fluidwallpaper://settings")!

private struct ControlsEntry: TimelineEntry {
    var date = Date()
    let state: WidgetControlState?
}

private struct ControlsProvider: TimelineProvider {
    func placeholder(in context: Context) -> ControlsEntry { ControlsEntry(state: .preview) }

    func getSnapshot(in context: Context, completion: @escaping (ControlsEntry) -> Void) {
        completion(ControlsEntry(state: context.isPreview ? .preview : .read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ControlsEntry>) -> Void) {
        let state = WidgetControlState.read()
        // The host requests updates on changes. Retry a missing initial snapshot once the
        // system grants another reload; avoid waking regularly for a populated snapshot.
        let policy: TimelineReloadPolicy = state == nil ? .after(.now.addingTimeInterval(300)) : .never
        completion(Timeline(entries: [ControlsEntry(state: state)], policy: policy))
    }
}

private enum Palette: String, CaseIterable {
    case neon = "Neon", tide = "Tide", ember = "Ember", custom = "Custom"

    func swatch(_ custom: [Int]) -> [Color] {
        let rgb: [Int]
        switch self {
        case .neon: rgb = [0x1769EF, 0x721CFF, 0x20DFEF, 0xF329A5]
        case .tide: rgb = [0x103B97, 0x009DCB, 0x21E6C7, 0x79ACEF]
        case .ember: rgb = [0xA82024, 0xF95510, 0xFFA80B, 0xC31857]
        case .custom: rgb = custom
        }
        return rgb.map { value in
            Color(red: Double(value >> 16 & 255) / 255,
                  green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
        }
    }
}

private struct Choice<Label: View>: View {
    let action: ControlAction
    let value: String
    let name: String
    let selected: Bool
    @ViewBuilder var label: () -> Label

    var body: some View {
        Group {
            #if FLUID_LINK_CONTROLS
            Link(destination: action.url(value), label: label)
            #else
            Button(intent: WallpaperControlIntent(action, value), label: label)
            #endif
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(name))
        .accessibilityValue(Text(selected ? "Selected" : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct SwitchFace<Label: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isOn: Bool
    let tint: Color
    let compact: Bool
    let label: Label

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            label
                .font(.system(size: compact ? 11 : 12, weight: .semibold))
                .lineLimit(1)
            HStack(spacing: 6) {
                Text(isOn ? "On" : "Off")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isOn ? tint : .secondary)
                    .contentTransition(.opacity)
                Spacer(minLength: 0)
                Capsule()
                    .fill(isOn ? tint : Color.secondary.opacity(0.38))
                    .frame(width: 30, height: 17)
                    .overlay(alignment: .leading) {
                        Circle().fill(.white).frame(width: 13, height: 13)
                            .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
                            .offset(x: isOn ? 15 : 2)
                    }
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, compact ? 5 : 6)
        .background(isOn ? tint.opacity(0.13) : Color.primary.opacity(0.055),
                    in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.20), value: isOn)
    }
}

private struct ControlSwitchStyle: ToggleStyle {
    let tint: Color
    let compact: Bool

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            SwitchFace(isOn: configuration.isOn, tint: tint, compact: compact, label: configuration.label)
        }
        .buttonStyle(.plain)
    }
}

struct ControlsView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let state: WidgetControlState?
    private var compact: Bool { family == .systemSmall }
    private var tint: Color {
        let dark = scheme == .dark
        switch state?.theme {
        case "Tide": return dark ? Color(red: 0.31, green: 0.85, blue: 0.75)
                                 : Color(red: 0.00, green: 0.42, blue: 0.37)
        case "Ember": return dark ? Color(red: 1.00, green: 0.66, blue: 0.39)
                                  : Color(red: 0.64, green: 0.28, blue: 0.11)
        default: return dark ? Color(red: 0.68, green: 0.67, blue: 1.00)
                             : Color(red: 0.31, green: 0.29, blue: 0.69)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 9) {
            HStack {
                Text(compact ? "Fluid" : "Fluid Wallpaper")
                    .font(.system(size: compact ? 15 : 19, weight: .semibold))
                Spacer(minLength: 3)
                Link(destination: settingsURL) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 26, height: 24)
                        .background(.primary.opacity(0.065), in: Capsule())
                }
                .accessibilityLabel("Open all wallpaper settings")
            }
            if let state {
                palettePicker(state)
                if compact {
                    controlSwitch("Playback", symbol: "play.fill", action: .pause, isOn: !state.paused)
                } else {
                    segmentRow("FPS", choices: [("15", "15"), ("30", "30"), ("60", "60")],
                               action: .fps, selected: String(state.fps))
                    segmentRow("Quality", choices: [("Eco", "eco"), ("Balanced", "balanced"), ("High", "high")],
                               action: .quality, selected: state.quality)
                    VStack(spacing: 5) {
                        HStack(spacing: 5) {
                            controlSwitch("Playback", symbol: "play.fill", action: .pause, isOn: !state.paused)
                            controlSwitch("Mouse", symbol: "cursorarrow", action: .mouse, isOn: state.mouse)
                        }
                        HStack(spacing: 5) {
                            controlSwitch("Bloom", symbol: "sparkles", action: .bloom, isOn: state.bloom)
                            controlSwitch("Sunrays", symbol: "sun.max", action: .sunrays, isOn: state.sunrays)
                        }
                    }
                }
            } else {
                Spacer(minLength: 0)
                Text("Controls unavailable").font(.headline)
                Link("Open wallpaper settings", destination: settingsURL)
                    .font(.caption).foregroundStyle(tint)
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .widgetURL(settingsURL)
        .containerBackground(.background, for: .widget)
    }

    private func palettePicker(_ state: WidgetControlState) -> some View {
        VStack(alignment: .leading, spacing: compact ? 3 : 5) {
            if compact {
                Text(state.theme)
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
            HStack(spacing: compact ? 4 : 5) {
                ForEach(Palette.allCases, id: \.self) { palette in
                    let selected = state.theme == palette.rawValue
                    Choice(action: .theme, value: palette.rawValue, name: "\(palette.rawValue) palette",
                           selected: selected) {
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: compact ? 7 : 5)
                                .fill(LinearGradient(colors: palette.swatch(state.customColors),
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(height: compact ? 22 : 15)
                                .overlay {
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.black, .white)
                                            .font(.system(size: 12, weight: .bold))
                                    }
                                }
                            if !compact {
                                Text(palette.rawValue)
                                    .font(.system(size: 11, weight: selected ? .bold : .medium))
                                    .foregroundStyle(selected ? .primary : .secondary)
                            }
                        }
                        .padding(compact ? 2 : 4)
                        .frame(maxWidth: .infinity)
                        .background(selected ? tint.opacity(0.12) : .clear,
                                    in: RoundedRectangle(cornerRadius: 7))
                        .overlay {
                            RoundedRectangle(cornerRadius: 7)
                                .strokeBorder(selected ? tint : Color.secondary.opacity(0.20),
                                              lineWidth: selected ? 1.5 : 0.65)
                        }
                        .contentShape(Rectangle())
                    }
                }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: state.theme)
    }

    private func segmentRow(_ title: String, choices: [(String, String)],
                            action: ControlAction, selected: String) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 48, alignment: .leading)
            HStack(spacing: 2) {
                ForEach(choices, id: \.1) { choice in
                    let active = choice.1 == selected
                    Choice(action: action, value: choice.1, name: "\(choice.0) \(title)", selected: active) {
                        HStack(spacing: 2) {
                            if active {
                                Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                            }
                            Text(choice.0)
                                .font(.system(size: 12, weight: active ? .bold : .medium))
                        }
                        .lineLimit(1).minimumScaleFactor(0.80)
                        .frame(maxWidth: .infinity, minHeight: 22)
                        .background(active ? tint.opacity(0.20) : .clear,
                                    in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                    }
                }
            }
            .padding(2).background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7))
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: selected)
    }

    @ViewBuilder
    private func controlSwitch(_ title: String, symbol: String, action: ControlAction,
                               isOn: Bool) -> some View {
        // Playback's positive display value is the inverse of the host's manual pause flag.
        let next = (action == .pause ? isOn : !isOn) ? "on" : "off"
        let label = Label(title, systemImage: symbol)
            .labelStyle(.titleAndIcon)
        #if FLUID_LINK_CONTROLS
        Link(destination: action.url(next)) {
            SwitchFace(isOn: isOn, tint: tint, compact: compact, label: label)
        }
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
        #else
        Toggle(isOn: isOn, intent: WallpaperControlIntent(action, next)) { label }
            .toggleStyle(ControlSwitchStyle(tint: tint, compact: compact))
            .accessibilityLabel(title)
        #endif
    }
}

@main
struct FluidWallpaperWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetControlState.kind, provider: ControlsProvider()) { entry in
            ControlsView(state: entry.state)
        }
        .configurationDisplayName("Fluid Wallpaper")
        .description("Control playback, color, frame rate and light effects.")
        .supportedFamilies([.systemSmall, .systemLarge])
    }
}
