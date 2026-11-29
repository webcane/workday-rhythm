import SessionCoordinator
import XCTest

@testable import Presentation

final class MenuBarTimerDisplayTests: XCTestCase {
    func testProgressUsesActualDurationAndClampsAtIntervalBounds() {
        for (remaining, expected) in [(3_601.0, 0.0), (1_800, 0.5), (0, 1), (-1, 1)] {
            XCTAssertEqual(display(.rest, remaining: remaining, duration: 3_600).progress, expected)
        }
    }

    func testCountdownRoundsUpAndKeepsTheCapacityOfTheInterval() {
        let active = display(.focus, remaining: 0.01, duration: 7_200)
        XCTAssertEqual(active.countdown, "0:01")
        XCTAssertEqual(active.countdownWidthSample, "120:00")
        XCTAssertEqual(display(.focus, remaining: 0, duration: 7_200).countdown, "0:00")
    }

    func testStageControlsMarkerCountdownAndAccessibleDescription() {
        let ready = display(.ready)
        XCTAssertEqual(ready.tooltip, "Готов к началу дня")
        XCTAssertNil(ready.countdown)
        XCTAssertNil(ready.marker)
        XCTAssertEqual(ready.progress, 0)

        let focus = display(.focus, remaining: 90, duration: 120)
        XCTAssertNil(focus.marker)
        XCTAssertEqual(focus.accessibilityLabel, "Фокусирование №2, осталось 1:30")

        let rest = display(.rest, remaining: 90, duration: 120)
        XCTAssertEqual(rest.marker, "moon.fill")
        XCTAssertEqual(rest.accessibilityLabel, "Отдых №2, осталось 1:30")

        let paused = display(.paused, remaining: 60, duration: 120)
        XCTAssertEqual(paused.marker, "pause.fill")
        XCTAssertEqual(paused.progress, 0.5)
        XCTAssertEqual(paused.countdown, "1:00")
        XCTAssertTrue(paused.tooltip.hasPrefix("Пауза"))

        let waiting = display(.awaitingConfirmation)
        XCTAssertEqual(waiting.marker, "play.fill")
        XCTAssertEqual(waiting.progress, 1)
        XCTAssertEqual(waiting.countdown, "0:00")
        XCTAssertTrue(waiting.accessibilityLabel.hasSuffix("0:00"))

        let finished = display(.finished)
        XCTAssertEqual(finished.marker, "checkmark")
        XCTAssertEqual(finished.progress, 1)
        XCTAssertNil(finished.countdown)
        XCTAssertEqual(finished.accessibilityLabel, "Рабочий день завершён")
    }

    private func display(
        _ stage: SessionStage, remaining: Double? = nil, duration: Double? = nil
    ) -> MenuBarTimerDisplay {
        MenuBarTimerDisplay(
            status: .init(
                stage: stage, focusNumber: 2, restNumber: 2, pauseCount: 0,
                remainingSeconds: remaining, dayEnd: nil, intervalDurationSeconds: duration))
    }
}
