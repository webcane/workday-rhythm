import Foundation

@MainActor
public protocol PausedTimerNotifying: AnyObject {
    func authorization() async -> MorningAuthorization
    func requestAuthorization() async throws
    func sendPausedReminder(pauseID: String) async throws
    func removeDeliveredPausedReminder(pauseID: String)
    func removePendingPausedReminder(pauseID: String)
    var onResumePausedTimer: ((String) -> Void)? { get set }
}
