import Combine
import Foundation
import ServiceManagement

@MainActor
final class LoginItem: ObservableObject {
    @Published private(set) var state = SMAppService.mainApp.status
    @Published private(set) var errorMessage: String?

    var requested: Bool { state == .enabled || state == .requiresApproval }
    var needsApproval: Bool { state == .requiresApproval }

    func refresh() { state = SMAppService.mainApp.status }

    func setEnabled(_ enabled: Bool) {
        refresh()
        guard requested != enabled else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        refresh()
    }

    func openLoginItems() { SMAppService.openSystemSettingsLoginItems() }
}
