import SessionCoordinator
import XCTest

@testable import Presentation

final class DailyProgramDraftTests: XCTestCase {
    func testAllowedDayHoursHaveExpectedOptions() {
        XCTAssertEqual(DailyProgramDraft.allowedDayHours, [4, 6, 8, 10])
    }

    func testDraftAndRulersUseCoordinatorRulesSnapshot() {
        let rules = SessionCoordinator.defaultDailyProgramRules
        let draft = DailyProgramDraft(rules: rules)

        XCTAssertEqual(draft.startMinutes, rules.initialStartMinutes)
        XCTAssertEqual(draft.dayHours, rules.initialDayHours)
        XCTAssertEqual(RulerScale.startTime(for: rules).range, rules.startMinutes.range)
        XCTAssertEqual(RulerScale.startTime(for: rules).step, rules.startMinutes.step)
        XCTAssertEqual(RulerScale.focus(for: rules).range, rules.focusDurationMinutes)
        XCTAssertEqual(RulerScale.rest(for: rules).range, rules.restDurationMinutes)
        XCTAssertEqual(RulerScale.longBreak(for: rules).range, rules.restOverrideDurationMinutes)
    }

    func testInitialDayHoursAreAllowed() {
        XCTAssertTrue(DailyProgramDraft().hasAllowedDayHours)
    }

    func testDayHoursOutsideAllowedOptionsAreRejected() {
        var draft = DailyProgramDraft()

        draft.dayHours = 12

        XCTAssertFalse(draft.hasAllowedDayHours)
    }

    @MainActor
    func testSaveIsEnabledOnlyForValidIdleAvailableDraft() {
        var draft = DailyProgramDraft()
        let view = DailyProgramView(
            draft: .constant(draft), endTime: "18:00",
            breakOptions: SessionCoordinator.longBreakOptions(for: DailyProgramDraft().optionsRequest),
            isSaveAvailable: true, save: {}, cancel: {})
        XCTAssertTrue(view.isSaveEnabled)

        draft.focusMinutes = 42
        let invalidView = DailyProgramView(
            draft: .constant(draft), endTime: "18:00",
            breakOptions: SessionCoordinator.longBreakOptions(for: DailyProgramDraft().optionsRequest),
            isSaveAvailable: true, save: {}, cancel: {})
        XCTAssertFalse(invalidView.isSaveEnabled)

        let unavailableView = DailyProgramView(
            draft: .constant(.init()), endTime: "18:00",
            breakOptions: SessionCoordinator.longBreakOptions(for: DailyProgramDraft().optionsRequest),
            isSaveAvailable: false, save: {}, cancel: {})
        XCTAssertFalse(unavailableView.isSaveEnabled)

        let savingView = DailyProgramView(
            draft: .constant(.init()), endTime: "18:00",
            breakOptions: SessionCoordinator.longBreakOptions(for: DailyProgramDraft().optionsRequest),
            isSaving: true, save: {}, cancel: {})
        XCTAssertFalse(savingView.isSaveEnabled)
    }
    @MainActor
    func testConfiguredStepAndSingleTick() {
        let standard = SessionCoordinator.defaultDailyProgramRules
        let rules = DailyProgramRulesSnapshot(
            start: standard.startMinutes, focus: .init(range: 1...1, step: 7),
            rest: .init(range: 1...150, step: 1), restOverride: standard.restOverrideScale)
        let one = RulerScale.focus(for: rules)
        XCTAssertEqual(one.steppedValue(from: 1, by: -1), 1)
        XCTAssertEqual(one.steppedValue(from: 1, by: 1), 1)
        XCTAssertEqual(one.steppedValue(from: 40, by: -1), 1)
        let rest = RulerScale.rest(for: rules)
        XCTAssertEqual(rest.steppedValue(from: 1, by: 1), 2)
        XCTAssertEqual(rest.limited(to: 120)?.values.last, 120)
    }

    @MainActor
    func testUnavailablePositionRequiresExplicitSelectionAndKeepsDuration() {
        var draft = DailyProgramDraft()
        let originally = SessionCoordinator.longBreakOptions(for: draft.optionsRequest)
        draft.selectBreak(after: 7, in: originally)
        draft.dayHours = 4
        draft.reconcileBreakSelection(with: SessionCoordinator.longBreakOptions(for: draft.optionsRequest))
        XCTAssertNil(draft.longBreakAfter)
        XCTAssertEqual(draft.longBreakMinutes, 60)
        XCTAssertTrue(draft.requiresBreakPosition)
        draft.dayHours = 8
        draft.reconcileBreakSelection(with: originally)
        XCTAssertNil(draft.longBreakAfter)
        draft.selectBreak(after: 4, in: originally)
        XCTAssertFalse(draft.requiresBreakPosition)
    }
    func testRestoringScheduleRemovesBothAssignmentsAndUsesInitialDurations() {
        var draft = DailyProgramDraft(
            settings: .init(
                startMinutes: 360, dayHours: 4, focusMinutes: 1, restMinutes: 1,
                longBreakMinutes: 30, longBreakAfter: 1,
                otherOverrides: [.init(afterFocusNumber: 2, durationMinutes: 30)]))
        draft.restoreDefaults()
        XCTAssertEqual(draft.startMinutes, 540)
        XCTAssertEqual(draft.dayHours, 8)
        XCTAssertEqual(draft.focusMinutes, 40)
        XCTAssertEqual(draft.restMinutes, 20)
        XCTAssertNil(draft.longBreakAfter)
        XCTAssertEqual(draft.settings.otherOverrides, [])
        XCTAssertFalse(draft.requiresSecondBreakPosition)
    }
}
