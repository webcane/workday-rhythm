import Foundation

/// Чистое отслеживание возвращения к Mac во время одной ручной паузы.
struct PausedTimerReminderTracker: Equatable {
    struct Configuration: Equatable, Sendable {
        let idleThreshold: TimeInterval
        let afterReturnThreshold: TimeInterval
    }

    let pauseID: String
    private(set) var lastInput: TimeInterval
    private(set) var idleObserved: Bool
    private(set) var returnAt: TimeInterval?
    private(set) var notified: Bool
    private var notifiedPauseID: String?

    init(
        pauseID: String, now: TimeInterval, idleSeconds: TimeInterval, configuration: Configuration,
        notifiedBy pauseAlreadyNotified: String? = nil
    ) {
        let idle = max(0, idleSeconds)
        self.pauseID = pauseID
        lastInput = now - idle
        idleObserved = idle >= configuration.idleThreshold
        returnAt = nil
        notifiedPauseID = pauseAlreadyNotified
        notified = pauseAlreadyNotified == pauseID
    }

    /// Возвращает `true` в момент, когда пора показать единственное напоминание паузы.
    mutating func update(now: TimeInterval, idleSeconds: TimeInterval, configuration: Configuration) -> Bool {
        let idle = max(0, idleSeconds)
        let inputAt = now - idle
        let gapSincePreviousInput = inputAt - lastInput

        if idle >= configuration.idleThreshold {
            idleObserved = true
            returnAt = nil
        } else {
            if idleObserved {
                idleObserved = false
                returnAt = inputAt
            } else if returnAt == nil, gapSincePreviousInput >= configuration.idleThreshold {
                returnAt = inputAt
            }
        }
        lastInput = max(lastInput, inputAt)

        guard !notified, !idleObserved, let returnAt else { return false }
        guard now - returnAt >= configuration.afterReturnThreshold else { return false }
        notified = true
        return true
    }

    /// Сбрасывает накопленный отсчёт, сохраняя факт уже отправленного уведомления.
    mutating func resetCountdown(
        now: TimeInterval, idleSeconds: TimeInterval, configuration: Configuration,
        previouslyNotifiedPauseID: String?
    ) {
        let idle = max(0, idleSeconds)
        let inputAt = now - idle
        let wasAway = idleObserved
        let wasCounting = returnAt != nil

        if idle >= configuration.idleThreshold {
            idleObserved = true
            returnAt = nil
        } else if wasAway || wasCounting {
            idleObserved = false
            returnAt = now
        } else {
            idleObserved = false
            returnAt = nil
        }
        lastInput = max(lastInput, inputAt)
        notifiedPauseID = previouslyNotifiedPauseID
        notified = previouslyNotifiedPauseID == pauseID
    }

    /// После пробуждения время сна не приближает показ; действие пробуждения может стать возвращением.
    mutating func handleWake(now: TimeInterval, idleSeconds: TimeInterval, configuration: Configuration) {
        let idle = max(0, idleSeconds)
        let inputAt = now - idle
        let wasAway = idleObserved
        let wasCounting = returnAt != nil

        if idle >= configuration.idleThreshold {
            idleObserved = true
            returnAt = nil
        } else if wasAway || wasCounting {
            idleObserved = false
            returnAt = inputAt
        } else {
            idleObserved = false
            returnAt = nil
        }
        lastInput = inputAt
    }
}
