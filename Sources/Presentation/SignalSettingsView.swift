import SwiftUI

struct SignalSettingsView: View {
    @Binding var enabled: Bool
    @ObservedObject var loginItem: LoginItemSettings

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.section) {
            VStack(alignment: .leading, spacing: DesignTokens.Space.small) {
                Text("Сигналы")
                    .font(DesignTokens.Typography.windowTitle)
                    .accessibilityAddTraits(.isHeader)
                Toggle("Утренние уведомления", isOn: $enabled)
            }
            VStack(alignment: .leading, spacing: DesignTokens.Space.small) {
                Text("Запуск приложения")
                    .font(DesignTokens.Typography.windowTitle)
                    .accessibilityAddTraits(.isHeader)
                Toggle(
                    "автозапуск при старте",
                    isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.setEnabled($0) })
                )
                .toggleStyle(.checkbox)
                if loginItem.requiresApproval {
                    Text("Для запуска при входе требуется разрешение macOS.")
                    Button("Открыть системные настройки") { loginItem.openSystemSettings() }
                }
                if let message = loginItem.errorMessage {
                    Text(message).foregroundStyle(DesignTokens.Palette.danger)
                }
            }
        }
        .padding(DesignTokens.Space.small)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
