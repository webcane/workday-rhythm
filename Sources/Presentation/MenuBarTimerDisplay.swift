import Foundation
import SessionCoordinator

struct MenuBarTimerDisplay {
    let progress: Double
    let countdown: String?
    let countdownWidthSample: String?
    let marker: String?
    let tooltip: String

    var accessibilityLabel: String {
        countdown.map { "\(tooltip), осталось \($0)" } ?? tooltip
    }

    init(status: SessionStatus) {
        switch status.stage {
        case .ready:
            tooltip = "Готов к началу дня"
            marker = nil
        case .focus:
            tooltip = "Фокусирование №\(status.focusNumber ?? 1)"
            marker = nil
        case .paused:
            tooltip = "Пауза в фокусировании №\(status.focusNumber ?? 1)"
            marker = "pause.fill"
        case .rest:
            tooltip = "Отдых №\(status.restNumber ?? 1)"
            marker = "moon.fill"
        case .awaitingConfirmation:
            tooltip = "Ожидается продолжение перед фокусированием №\(status.focusNumber ?? 1)"
            marker = "play.fill"
        case .finished:
            tooltip = "Рабочий день завершён"
            marker = "checkmark"
        }

        switch status.stage {
        case .focus, .rest, .paused:
            let duration = max(0, status.intervalDurationSeconds ?? 0)
            let remaining = min(duration, max(0, status.remainingSeconds ?? 0))
            progress = duration > 0 ? 1 - remaining / duration : 0
            countdown = Self.format(seconds: remaining)
            countdownWidthSample = Self.format(seconds: duration)
        case .awaitingConfirmation:
            progress = 1
            countdown = "0:00"
            countdownWidthSample = countdown
        case .ready, .finished:
            progress = status.stage == .finished ? 1 : 0
            countdown = nil
            countdownWidthSample = nil
        }
    }

    private static func format(seconds: TimeInterval) -> String {
        let wholeSeconds = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", wholeSeconds / 60, wholeSeconds % 60)
    }
}
