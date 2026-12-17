import AppKit
import MacIntegration
import Presentation
import SessionCoordinator
import SettingsStore

@main
@MainActor
struct WorkdayRhythmApp {
    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        if let iconFile = Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String,
            let iconURL = Bundle.main.url(forResource: iconFile, withExtension: nil),
            let icon = NSImage(contentsOf: iconURL)
        {
            application.applicationIconImage = icon
        }
        let integration = MacIntegration()
        let coordinator = SessionCoordinator(
            settings: SettingsStore(),
            integration: integration,
            morningNotifications: Bundle.main.bundleIdentifier == nil ? nil : MorningNotifications(),
            playIntervalSound: integration.playIntervalSound
        )
        let shell = AppShell(coordinator: coordinator, makeRestWindow: MacIntegration.makeRestWindow)
        application.delegate = shell
        withExtendedLifetime(shell) {
            application.run()
        }
    }
}
