import SwiftUI
import WidgetKit

private let settingsURL = URL(string: "fluidwallpaper://settings")!

// This timeline is a control panel. Every link sets an explicit value in the host.
// It needs neither a shared preferences container nor periodic background refreshes.
private struct ControlsEntry: TimelineEntry {
    let date = Date()
}

private struct ControlsProvider: TimelineProvider {
    func placeholder(in context: Context) -> ControlsEntry { ControlsEntry() }

    func getSnapshot(in context: Context, completion: @escaping (ControlsEntry) -> Void) {
        completion(ControlsEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ControlsEntry>) -> Void) {
        completion(Timeline(entries: [ControlsEntry()], policy: .never))
    }
}

private enum Palette: String, CaseIterable {
    case neon = "Neon", tide = "Tide", ember = "Ember"

    var colors: [Color] {
        switch self {
        case .neon: return [.cyan, .purple, .pink]
        case .tide: return [.blue, .teal, .mint]
        case .ember: return [.red, .orange, .yellow]
        }
    }
}

private struct ControlTile<Content: View>: View {
    let url: URL
    let description: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        Link(destination: url) {
            content()
                .frame(maxWidth: .infinity, minHeight: 24)
                .background(.primary.opacity(0.075), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(description))
    }
}

private struct ControlsView: View {
    @Environment(\.widgetFamily) private var family

    private var large: Bool { family == .systemLarge }

    // Callers use only fixed ASCII path components matching the host's allowlist.
    private func url(_ action: String, _ value: String) -> URL {
        URL(string: "fluidwallpaper://control/\(action)/\(value)")!
    }

    var body: some View {
        VStack(alignment: .leading, spacing: large ? 7 : 4) {
            HStack(spacing: 5) {
                Text(large ? "Fluid Wallpaper" : "Fluid")
                    .font(large ? .headline : .subheadline.bold())
                    .lineLimit(1)
                Spacer(minLength: 3)
                Link(destination: settingsURL) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open all wallpaper settings")
            }
            HStack(spacing: 4) {
                ForEach(Palette.allCases, id: \.self) { palette in
                    ControlTile(url: url("theme", palette.rawValue),
                                description: "Apply \(palette.rawValue) color theme") {
                        VStack(spacing: 2) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(LinearGradient(colors: palette.colors, startPoint: .leading,
                                                     endPoint: .trailing))
                                .frame(height: 5)
                            Text(palette.rawValue).lineLimit(1)
                        }
                        .padding(.horizontal, 3)
                        .padding(.vertical, 3)
                    }
                }
            }
            HStack(spacing: 4) {
                tile("Pause", "pause", "on", "Pause wallpaper")
                tile("Resume", "pause", "off", "Resume wallpaper")
            }
            if large {
                labeledRow("Frame rate") {
                    tile("15", "fps", "15", "Set 15 frames per second")
                    tile("30", "fps", "30", "Set 30 frames per second")
                    tile("60", "fps", "60", "Set 60 frames per second")
                }
                labeledRow("Quality") {
                    tile("Eco", "quality", "eco", "Apply Energy Saver quality")
                    tile("Balanced", "quality", "balanced", "Apply Balanced quality")
                    tile("High", "quality", "high", "Apply High Quality")
                }
                switchRow("Bloom", key: "bloom")
                switchRow("Sunrays", key: "sunrays")
                switchRow("Mouse", key: "mouse")
            }
        }
        .font(large ? .caption : .system(size: 11, weight: .medium))
        .foregroundStyle(.primary)
        .widgetURL(settingsURL)
        .containerBackground(.background, for: .widget)
    }

    private func tile(_ label: String, _ key: String, _ value: String,
                      _ description: String) -> some View {
        ControlTile(url: url(key, value), description: description) {
            Text(label).fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private func labeledRow<Items: View>(_ label: String,
                                         @ViewBuilder items: () -> Items) -> some View {
        HStack(spacing: 4) {
            Text(label).frame(width: 61, alignment: .leading).lineLimit(1)
            items()
        }
    }

    private func switchRow(_ label: String, key: String) -> some View {
        labeledRow(label) {
            tile("On", key, "on", "Enable \(label)")
            tile("Off", key, "off", "Disable \(label)")
        }
    }
}

@main
struct FluidWallpaperWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FluidWallpaperControls", provider: ControlsProvider()) { _ in
            ControlsView()
        }
        .configurationDisplayName("Fluid Wallpaper")
        .description("Change fluid colors, playback, frame rate and effects.")
        .supportedFamilies([.systemSmall, .systemLarge])
    }
}
