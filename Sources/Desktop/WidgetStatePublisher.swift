import Combine
import Foundation
import WidgetKit

extension WidgetControlState {
    init(settings: WallpaperSettings) {
        let quality: String
        switch settings.performanceMode {
        case .eco: quality = "eco"
        case .balanced: quality = "balanced"
        case .high: quality = "high"
        }
        func byte(_ component: Double) -> Int {
            Int((min(1, max(0, component)) * 255).rounded())
        }
        let colors = settings.customPalette.map {
            byte($0.red) << 16 | byte($0.green) << 8 | byte($0.blue)
        }
        self.init(theme: settings.theme.rawValue, fps: settings.fps, quality: quality,
                  paused: settings.manuallyPaused, bloom: settings.bloomEnabled,
                  sunrays: settings.sunraysEnabled, mouse: settings.mouseEnabled,
                  customColors: colors)
    }

    @discardableResult
    func persist(to domain: String = Self.domain) -> Bool {
        guard let data = try? JSONEncoder().encode(self) else { return false }
        let appID = domain as CFString
        CFPreferencesSetAppValue(Self.key as CFString, data as CFData, appID)
        return CFPreferencesAppSynchronize(appID)
    }
}

/// Persist the actual new value before asking WidgetKit for a replacement timeline.
/// Only changes visible in the widget can produce a refresh. Coalesce rapid edits.
@MainActor
final class WidgetStatePublisher {
    private var subscription: AnyCancellable?
    private var pendingRefresh: DispatchWorkItem?
    private let reload: () -> Void

    init(store: SettingsStore, domain: String = WidgetControlState.domain,
         reload: @escaping () -> Void = {
             WidgetCenter.shared.reloadTimelines(ofKind: WidgetControlState.kind)
         }) {
        self.reload = reload
        subscription = store.$settings.map(WidgetControlState.init(settings:))
            .removeDuplicates()
            .sink { [weak self] state in
                guard state.persist(to: domain) else { return }
                self?.scheduleRefresh()
            }
    }

    private func scheduleRefresh() {
        pendingRefresh?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingRefresh = nil
            self.reload()
        }
        pendingRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    func stop() {
        subscription = nil
        if let pendingRefresh {
            pendingRefresh.cancel()
            self.pendingRefresh = nil
            reload()
        }
    }
}
