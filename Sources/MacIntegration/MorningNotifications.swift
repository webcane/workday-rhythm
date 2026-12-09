import Foundation
import UserNotifications

public enum MorningAuthorization {
    case undetermined
    case denied
    case allowed
}

@MainActor
public protocol MorningNotifying: AnyObject {
    func authorization() async -> MorningAuthorization
    func requestAuthorization() async throws
    func send(for date: Date) async throws
    var onStart: ((Date) -> Void)? { get set }
}

@MainActor
public final class MorningNotifications: NSObject, MorningNotifying, UNUserNotificationCenterDelegate {
    nonisolated private static let action = "start-workday"
    private static let category = "morning-workday"
    private let center: UNUserNotificationCenter
    public var onStart: ((Date) -> Void)?

    public override init() {
        center = .current()
        super.init()
        center.delegate = self
        let action = UNNotificationAction(identifier: Self.action, title: "Начать день")
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.category, actions: [action], intentIdentifiers: [])
        ])
    }

    public func authorization() async -> MorningAuthorization {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .undetermined
        case .authorized, .provisional, .ephemeral: .allowed
        default: .denied
        }
    }

    public func requestAuthorization() async throws {
        _ = try await center.requestAuthorization(options: [.alert])
    }

    public func send(for date: Date) async throws {
        let content = UNMutableNotificationContent()
        content.title = "Workday Rhythm"
        content.body = "Пора начать запланированный рабочий день."
        content.categoryIdentifier = Self.category
        content.userInfo = ["day": date.timeIntervalSinceReferenceDate]
        try await center.add(UNNotificationRequest(identifier: Self.category, content: content, trigger: nil))
    }

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == Self.action,
            let time = response.notification.request.content.userInfo["day"] as? Double
        else { return }
        await MainActor.run { onStart?(Date(timeIntervalSinceReferenceDate: time)) }
    }
}
