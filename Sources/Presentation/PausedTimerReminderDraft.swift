import SessionCoordinator

/// Текстовый черновик порогов напоминания с проверкой допустимого диапазона.
struct PausedTimerReminderDraft: Equatable {
    var idleMinutes: String
    var afterReturnMinutes: String

    init(alertSettings: AlertSettingsSnapshot) {
        idleMinutes = String(alertSettings.pausedTimerReminderIdleMinutes)
        afterReturnMinutes = String(alertSettings.pausedTimerReminderAfterReturnMinutes)
    }

    init(
        idleMinutes: String = String(AlertSettingsSnapshot.defaultPausedTimerReminderMinutes),
        afterReturnMinutes: String = String(AlertSettingsSnapshot.defaultPausedTimerReminderMinutes)
    ) {
        self.idleMinutes = idleMinutes
        self.afterReturnMinutes = afterReturnMinutes
    }

    static let errorMessage = "От 1 до 10 минут."

    var idleValue: Int? { Self.parse(idleMinutes) }
    var afterReturnValue: Int? { Self.parse(afterReturnMinutes) }
    var hasErrors: Bool { idleValue == nil || afterReturnValue == nil }

    mutating func restoreDefaults() {
        idleMinutes = String(AlertSettingsSnapshot.defaultPausedTimerReminderMinutes)
        afterReturnMinutes = String(AlertSettingsSnapshot.defaultPausedTimerReminderMinutes)
    }

    func applying(to settings: AlertSettingsSnapshot) -> AlertSettingsSnapshot? {
        guard let idleValue, let afterReturnValue else { return nil }
        var updated = settings
        updated.pausedTimerReminderIdleMinutes = idleValue
        updated.pausedTimerReminderAfterReturnMinutes = afterReturnValue
        return updated
    }

    func matches(_ settings: AlertSettingsSnapshot) -> Bool {
        idleValue == settings.pausedTimerReminderIdleMinutes
            && afterReturnValue == settings.pausedTimerReminderAfterReturnMinutes
    }

    private static func parse(_ text: String) -> Int? {
        guard let value = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)),
            AlertSettingsSnapshot.pausedTimerReminderMinuteBounds.contains(value)
        else { return nil }
        return value
    }
}
