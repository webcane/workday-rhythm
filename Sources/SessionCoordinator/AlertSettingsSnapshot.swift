import Foundation
import Program

/// Значения настроек сигналов, доступные интерфейсу без импорта Program.
public struct AlertSettingsSnapshot: Equatable, Sendable {
    public static let pausedTimerReminderMinuteBounds = AlertSettings.pausedTimerReminderMinuteBounds
    public static let defaultPausedTimerReminderMinutes = AlertSettings.defaultPausedTimerReminderMinutes

    public var morningNotificationsEnabled: Bool
    public var pausedTimerReminderEnabled: Bool
    public var pausedTimerReminderIdleMinutes: Int
    public var pausedTimerReminderAfterReturnMinutes: Int

    public init(
        morningNotificationsEnabled: Bool = false,
        pausedTimerReminderEnabled: Bool = true,
        pausedTimerReminderIdleMinutes: Int = AlertSettingsSnapshot.defaultPausedTimerReminderMinutes,
        pausedTimerReminderAfterReturnMinutes: Int = AlertSettingsSnapshot.defaultPausedTimerReminderMinutes
    ) {
        self.morningNotificationsEnabled = morningNotificationsEnabled
        self.pausedTimerReminderEnabled = pausedTimerReminderEnabled
        self.pausedTimerReminderIdleMinutes = pausedTimerReminderIdleMinutes
        self.pausedTimerReminderAfterReturnMinutes = pausedTimerReminderAfterReturnMinutes
    }

    init(_ settings: AlertSettings) {
        morningNotificationsEnabled = settings.morningNotificationsEnabled
        pausedTimerReminderEnabled = settings.pausedTimerReminderEnabled
        pausedTimerReminderIdleMinutes = settings.pausedTimerReminderIdleMinutes
        pausedTimerReminderAfterReturnMinutes = settings.pausedTimerReminderAfterReturnMinutes
    }

    var settings: AlertSettings {
        AlertSettings(
            morningNotificationsEnabled: morningNotificationsEnabled,
            pausedTimerReminderEnabled: pausedTimerReminderEnabled,
            pausedTimerReminderIdleMinutes: pausedTimerReminderIdleMinutes,
            pausedTimerReminderAfterReturnMinutes: pausedTimerReminderAfterReturnMinutes)
    }

    public var hasValidReminderThresholds: Bool {
        Self.pausedTimerReminderMinuteBounds.contains(pausedTimerReminderIdleMinutes)
            && Self.pausedTimerReminderMinuteBounds.contains(pausedTimerReminderAfterReturnMinutes)
    }
}
