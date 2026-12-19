import ServiceManagement
import SwiftUI

@MainActor
protocol LoginItemRegistering {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
    func openSystemSettings()
}

@MainActor
private struct MainAppLoginItem: LoginItemRegistering {
    var status: SMAppService.Status { SMAppService.mainApp.status }
    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}

/// Состояние регистрации принадлежит macOS и перечитывается при активации приложения.
@MainActor
final class LoginItemSettings: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var requiresApproval = false
    @Published private(set) var errorMessage: String?
    private let registration: any LoginItemRegistering

    init(registration: any LoginItemRegistering = MainAppLoginItem()) {
        self.registration = registration
        refresh()
    }

    func refresh() {
        let status = registration.status
        isEnabled = status == .enabled
        requiresApproval = status == .requiresApproval
    }

    func setEnabled(_ enabled: Bool) {
        errorMessage = nil
        do {
            if enabled {
                try registration.register()
            } else {
                try registration.unregister()
            }
        } catch {
            errorMessage = "Не удалось изменить запуск при входе: \(error.localizedDescription)"
        }
        refresh()
    }

    func openSystemSettings() {
        registration.openSystemSettings()
    }
}
