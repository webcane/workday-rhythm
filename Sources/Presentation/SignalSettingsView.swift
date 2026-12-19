import SessionCoordinator
import SwiftUI

struct SignalSettingsView: View {
    @Binding var enabled: Bool
    @ObservedObject var loginItem: LoginItemSettings
    var reminderEnabled: Binding<Bool>? = nil
    var reminderThresholds: Binding<PausedTimerReminderDraft>? = nil
    var showsReminderThresholds = false

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.section) {
            VStack(alignment: .leading, spacing: DesignTokens.Space.small) {
                Text("Сигналы")
                    .font(DesignTokens.Typography.windowTitle)
                    .accessibilityAddTraits(.isHeader)
                Toggle("Утренние уведомления", isOn: $enabled)
                if let reminderEnabled {
                    Toggle("Напоминать о таймере на паузе", isOn: reminderEnabled)
                        .toggleStyle(.checkbox)
                }
            }
            if let reminderThresholds {
                reminderThresholdsSection(reminderThresholds)
                    .opacity(showsReminderThresholds ? 1 : 0)
                    .disabled(!showsReminderThresholds)
                    .allowsHitTesting(showsReminderThresholds)
                    .accessibilityHidden(!showsReminderThresholds)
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

    private func reminderThresholdsSection(_ thresholds: Binding<PausedTimerReminderDraft>) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.small) {
            Text("Напоминание на паузе")
                .font(DesignTokens.Typography.windowTitle)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: DesignTokens.Space.section) {
                minuteField(
                    title: "Без ввода, мин", text: thresholds.idleMinutes,
                    error: thresholds.wrappedValue.idleValue == nil ? PausedTimerReminderDraft.errorMessage : nil)
                minuteField(
                    title: "После возвращения, мин", text: thresholds.afterReturnMinutes,
                    error: thresholds.wrappedValue.afterReturnValue == nil
                        ? PausedTimerReminderDraft.errorMessage : nil)
            }
        }
    }

    private func minuteField(title: String, text: Binding<String>, error: String?) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.tiny) {
            Text(title)
                .font(DesignTokens.Typography.caption)
            TextField("", text: text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 72)
                .accessibilityLabel(title)
            Text(error ?? " ")
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(DesignTokens.Palette.danger)
                .lineLimit(1, reservesSpace: true)
                .opacity(error == nil ? 0 : 1)
                .accessibilityHidden(error == nil)
        }
    }
}
