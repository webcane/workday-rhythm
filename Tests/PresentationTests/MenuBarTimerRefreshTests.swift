import XCTest

@testable import Presentation

@MainActor
final class MenuBarTimerRefreshTests: XCTestCase {
    func testTicksOnlyDuringFocusAndRestAndDoesNotDuplicateScheduling() {
        var tickCount = 0
        var starts = 0
        var stops = 0
        var tick: (() -> Void)?
        let refresh = MenuBarTimerRefresh(
            tick: { tickCount += 1 },
            schedule: { action in
                starts += 1
                tick = action
                return { stops += 1 }
            })

        refresh.update(for: .ready)
        XCTAssertEqual(starts, 0)
        refresh.update(for: .focus)
        refresh.update(for: .focus)
        tick?()
        XCTAssertEqual(starts, 1)
        XCTAssertEqual(tickCount, 1)
        let staleTick = tick

        refresh.update(for: .paused)
        tick?()
        XCTAssertEqual(tickCount, 1)
        XCTAssertEqual(stops, 1)

        refresh.update(for: .focus)
        refresh.update(for: .rest)
        staleTick?()
        tick?()
        XCTAssertEqual(starts, 2)
        XCTAssertEqual(tickCount, 2)

        refresh.update(for: .awaitingConfirmation)
        tick?()
        refresh.update(for: .finished)
        XCTAssertEqual(tickCount, 2)
        XCTAssertEqual(stops, 2)
    }

    func testStoppingForExitCancelsTheActiveTick() {
        var tickCount = 0
        var stops = 0
        var tick: (() -> Void)?
        let refresh = MenuBarTimerRefresh(
            tick: { tickCount += 1 },
            schedule: { action in
                tick = action
                return { stops += 1 }
            })
        refresh.update(for: .rest)
        refresh.stop()
        refresh.stop()
        tick?()
        XCTAssertEqual(stops, 1)
        XCTAssertEqual(tickCount, 0)
    }
}
