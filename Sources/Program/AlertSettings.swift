public struct AlertSettings: Codable, Equatable, Sendable {
    public var morningNotificationsEnabled: Bool

    public init(morningNotificationsEnabled: Bool = false) {
        self.morningNotificationsEnabled = morningNotificationsEnabled
    }

    public static let initial = AlertSettings()
}
