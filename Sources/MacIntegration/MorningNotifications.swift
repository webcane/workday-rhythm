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
public final class MorningNotifications: NSObject, MorningNotifying, PausedTimerNotifying,
    UNUserNotificationCenterDelegate
{
    nonisolated private static let action = "start-workday"
    private static let category = "morning-workday"
    nonisolated private static let resumeAction = "resume-paused-timer"
    private static let pausedCategory = "paused-timer"
    nonisolated private static let pauseIDKey = "pauseID"
    private let center: UNUserNotificationCenter
    public var onStart: ((Date) -> Void)?
    public var onResumePausedTimer: ((String) -> Void)?

    public override init() {
        center = .current()
        super.init()
        center.delegate = self
        let start = UNNotificationAction(identifier: Self.action, title: "Начать день")
        let resume = UNNotificationAction(identifier: Self.resumeAction, title: "Продолжить работу")
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.category, actions: [start], intentIdentifiers: []),
            UNNotificationCategory(identifier: Self.pausedCategory, actions: [resume], intentIdentifiers: []),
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

    public func sendPausedReminder(pauseID: String) async throws {
        let content = UNMutableNotificationContent()
        content.title = "Workday Rhythm"
        content.body = "Таймер на паузе. Продолжить работу?"
        content.categoryIdentifier = Self.pausedCategory
        content.userInfo = [Self.pauseIDKey: pauseID]
        try await center.add(
            UNNotificationRequest(identifier: Self.reminderIdentifier(pauseID), content: content, trigger: nil))
    }

    public func removeDeliveredPausedReminder(pauseID: String) {
        center.removeDeliveredNotifications(withIdentifiers: [Self.reminderIdentifier(pauseID)])
    }

    public func removePendingPausedReminder(pauseID: String) {
        center.removePendingNotificationRequests(withIdentifiers: [Self.reminderIdentifier(pauseID)])
    }

    private static func reminderIdentifier(_ pauseID: String) -> String {
        "paused-timer-\(pauseID)"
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
        if response.actionIdentifier == Self.action {
            guard let time = response.notification.request.content.userInfo["day"] as? Double else { return }
            await MainActor.run { onStart?(Date(timeIntervalSinceReferenceDate: time)) }
        } else if response.actionIdentifier == Self.resumeAction {
            guard let pauseID = response.notification.request.content.userInfo[Self.pauseIDKey] as? String else {
                return
            }
            await MainActor.run { onResumePausedTimer?(pauseID) }
        }
    }
}
