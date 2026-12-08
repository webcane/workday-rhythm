import AppKit
import SessionCoordinator
import XCTest

@testable import Presentation

@MainActor
final class LongBreakMenuTests: XCTestCase {
    func testMenuListsTimesWithWorkNumbersAndAvailability() throws {
        _ = NSApplication.shared
        let snapshot = SessionCoordinator.longBreakOptions(for: DailyProgramDraft().optionsRequest)
        let menu = LongBreakMenu(options: snapshot.options, select: { _ in })

        XCTAssertEqual(menu.items.count, snapshot.options.count)
        XCTAssertEqual(menu.items.map(\.title).prefix(3), ["С 09:40", "С 10:40", "С 11:40"])
        XCTAssertTrue(menu.items[0].isEnabled)
        XCTAssertEqual(
            menu.items[0].accessibilityLabel(),
            "Длинный перерыв после работы №1, С 09:40"
        )
        XCTAssertFalse(menu.autoenablesItems)
    }

    func testDisabledOptionCannotBeChosen() throws {
        _ = NSApplication.shared
        var draft = DailyProgramDraft()
        draft.dayHours = 4
        draft.longBreakAfter = nil
        let snapshot = SessionCoordinator.longBreakOptions(for: draft.optionsRequest)
        var chosen: [Int] = []
        let menu = LongBreakMenu(options: snapshot.options, select: { chosen.append($0) })

        let disabledIndex = try XCTUnwrap(snapshot.options.firstIndex { !$0.isAvailable })
        XCTAssertFalse(menu.items[disabledIndex].isEnabled)
        menu.performActionForItem(at: disabledIndex)
        XCTAssertTrue(chosen.isEmpty)

        menu.performActionForItem(at: 1)
        XCTAssertEqual(chosen, [2])
    }
}
