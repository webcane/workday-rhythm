import Foundation

public struct AlertSettings: Codable, Equatable, Sendable {
    public static let pausedTimerReminderMinuteBounds = 1...10
    public static let defaultPausedTimerReminderMinutes = 1

    public var morningNotificationsEnabled: Bool
    public var pausedTimerReminderEnabled: Bool
    public var pausedTimerReminderIdleMinutes: Int
    public var pausedTimerReminderAfterReturnMinutes: Int

    public init(
        morningNotificationsEnabled: Bool = false,
        pausedTimerReminderEnabled: Bool = true,
        pausedTimerReminderIdleMinutes: Int = AlertSettings.defaultPausedTimerReminderMinutes,
        pausedTimerReminderAfterReturnMinutes: Int = AlertSettings.defaultPausedTimerReminderMinutes
    ) {
        self.morningNotificationsEnabled = morningNotificationsEnabled
        self.pausedTimerReminderEnabled = pausedTimerReminderEnabled
        self.pausedTimerReminderIdleMinutes = Self.normalizedMinutes(pausedTimerReminderIdleMinutes)
        self.pausedTimerReminderAfterReturnMinutes = Self.normalizedMinutes(pausedTimerReminderAfterReturnMinutes)
    }

    public static let initial = AlertSettings()

    private enum CodingKeys: String, CodingKey {
        case morningNotificationsEnabled
        case pausedTimerReminderEnabled
        case pausedTimerReminderIdleMinutes
        case pausedTimerReminderAfterReturnMinutes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        morningNotificationsEnabled = try container.decode(Bool.self, forKey: .morningNotificationsEnabled)
        pausedTimerReminderEnabled =
            try container.decodeIfPresent(Bool.self, forKey: .pausedTimerReminderEnabled) ?? true
        pausedTimerReminderIdleMinutes = Self.normalizedMinutes(
            try container.decodeIfPresent(Int.self, forKey: .pausedTimerReminderIdleMinutes))
        pausedTimerReminderAfterReturnMinutes = Self.normalizedMinutes(
            try container.decodeIfPresent(Int.self, forKey: .pausedTimerReminderAfterReturnMinutes))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(morningNotificationsEnabled, forKey: .morningNotificationsEnabled)
        try container.encode(pausedTimerReminderEnabled, forKey: .pausedTimerReminderEnabled)
        try container.encode(pausedTimerReminderIdleMinutes, forKey: .pausedTimerReminderIdleMinutes)
        try container.encode(pausedTimerReminderAfterReturnMinutes, forKey: .pausedTimerReminderAfterReturnMinutes)
    }

    private static func normalizedMinutes(_ value: Int?) -> Int {
        guard let value, pausedTimerReminderMinuteBounds.contains(value) else {
            return defaultPausedTimerReminderMinutes
        }
        return value
    }
}
