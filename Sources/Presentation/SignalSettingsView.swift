import SwiftUI

struct SignalSettingsView: View {
    @Binding var enabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.small) {
            Text("Сигналы").font(DesignTokens.Typography.windowTitle)
            Toggle("Утренние уведомления", isOn: $enabled)
        }
        .padding(DesignTokens.Space.small)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
