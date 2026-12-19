import Foundation
import MacIntegration
import SessionCoordinator
import SettingsStore
import XCTest

@testable import Presentation

@MainActor
final class SettingsPreviewViewTests: XCTestCase {
    func testReopeningKeepsDurationOfUnassignedLongBreak() throws {
        let context = makeContext()
        defer { context.defaults.removePersistentDomain(forName: context.suiteName) }
        let original = context.coordinator.programSettings
        var draft = DailyProgramDraft(settings: original)
        draft.longBreakMinutes = 75
        draft.longBreakAfter = nil

        let view = SettingsPreviewView(coordinator: context.coordinator, close: {})
        XCTAssertNil(view.save(draft.settings))

        let reopened = SessionCoordinator(
            settings: SettingsStore(defaults: context.defaults), integration: SettingsTestMacIntegration())
        let reopenedDraft = DailyProgramDraft(settings: reopened.programSettings)
        XCTAssertNil(reopenedDraft.longBreakAfter)
        XCTAssertEqual(reopenedDraft.longBreakMinutes, 75)
    }

    func testSharedSaveTurnsMorningNotificationsOff() throws {
        let context = makeContext()
        defer { context.defaults.removePersistentDomain(forName: context.suiteName) }
        try context.coordinator.saveMorningNotificationPreference(true)
        var closed = false
        let view = SettingsPreviewView(coordinator: context.coordinator, close: { closed = true })

        XCTAssertNil(view.save(context.coordinator.programSettings, morningNotifications: false))
        XCTAssertFalse(context.coordinator.morningNotificationsEnabled)
        XCTAssertTrue(closed)
    }

    func testSuccessfulSaveLogsProgramAppliesItAndCloses() throws {
        let context = makeContext()
        defer { context.defaults.removePersistentDomain(forName: context.suiteName) }
        var messages: [String] = []
        var closeCount = 0
        let view = SettingsPreviewView(
            coordinator: context.coordinator,
            close: { closeCount += 1 },
            log: { messages.append($0) })
        let settings = DailyProgramSettings(
            startMinutes: 570,
            dayHours: 8,
            focusMinutes: 45,
            restMinutes: 15,
            longBreakMinutes: 60,
            longBreakAfter: 4)

        let error = view.save(settings)

        XCTAssertNil(error)
        XCTAssertEqual(context.coordinator.programSettings, settings)
        XCTAssertEqual(closeCount, 1)
        XCTAssertEqual(messages.count, 1)
        XCTAssertTrue(messages[0].contains("Сохранено"))
        XCTAssertTrue(messages[0].contains("начало 09:30"))
        XCTAssertTrue(messages[0].contains("фокусирование 45 мин"))
    }

    func testInvalidSaveDoesNotLogSuccessOrClose() {
        let context = makeContext()
        defer { context.defaults.removePersistentDomain(forName: context.suiteName) }
        let original = context.coordinator.programSettings
        var messages: [String] = []
        var closeCount = 0
        let view = SettingsPreviewView(
            coordinator: context.coordinator,
            close: { closeCount += 1 },
            log: { messages.append($0) })
        let invalid = DailyProgramSettings(
            startMinutes: original.startMinutes,
            dayHours: original.dayHours,
            focusMinutes: 9,
            restMinutes: original.restMinutes,
            longBreakMinutes: original.longBreakMinutes,
            longBreakAfter: original.longBreakAfter)

        XCTAssertNotNil(view.save(invalid))
        XCTAssertEqual(context.coordinator.programSettings, original)
        XCTAssertEqual(closeCount, 0)
        XCTAssertTrue(messages.isEmpty)
    }

    func testCancelLogsWithoutSavingAndCloses() {
        let context = makeContext()
        defer { context.defaults.removePersistentDomain(forName: context.suiteName) }
        let original = context.coordinator.programSettings
        var messages: [String] = []
        var closeCount = 0
        let view = SettingsPreviewView(
            coordinator: context.coordinator,
            close: { closeCount += 1 },
            log: { messages.append($0) })

        view.logChange("Отдых", value: "25 мин")
        view.cancelEditing()

        XCTAssertEqual(context.coordinator.programSettings, original)
        XCTAssertEqual(closeCount, 1)
        XCTAssertEqual(messages, ["[Настройки] Отдых: 25 мин", "[Настройки] Изменения отменены"])
    }

    func testCancelPreservesBothStoredRestAssignments() throws {
        let context = makeContext()
        defer { context.defaults.removePersistentDomain(forName: context.suiteName) }
        let payload = """
            {"startMinutes":540,"dayHours":8,
             "defaults":[{"kind":"focus","durationMinutes":40},{"kind":"rest","durationMinutes":20}],
             "restDurationOverrides":[{"afterFocusNumber":3,"durationMinutes":60},
                                      {"afterFocusNumber":6,"durationMinutes":30}]}
            """
        context.defaults.set(Data(payload.utf8), forKey: "dailyProgram")
        let store = SettingsStore(defaults: context.defaults)
        let original = store.loadProgram()
        XCTAssertEqual(original.restDurationOverrides.count, 2)
        let view = SettingsPreviewView(coordinator: context.coordinator, close: {}, log: { _ in })

        view.logChange("Длинные перерывы", value: "90 мин")
        view.cancelEditing()

        XCTAssertEqual(store.loadProgram(), original)
    }

    func testRangeDraftRetainsLastValidRuleAndSharedSaveRestoresDefaultsAfterCorrection() throws {
        let context = makeContext()
        defer { context.defaults.removePersistentDomain(forName: context.suiteName) }
        let coordinator = context.coordinator
        let selection = SettingsPanelSelection()
        let view = SettingsPreviewView(coordinator: coordinator, selection: selection, close: {})
        var ranges = RangeSettingsDraft(rules: coordinator.dailyProgramRules)
        ranges.rows[1].step = "0"
        ranges.rows[1].updateScale()
        XCTAssertTrue(ranges.hasErrors)
        XCTAssertEqual(ranges.rules.focusScale.step, 5)
        for index in [1, 2] {
            ranges.rows[index].minimum = "1"
            ranges.rows[index].step = "1"
            ranges.rows[index].updateScale()
        }
        selection.panel = .ranges
        selection.panel = .schedule
        XCTAssertEqual(ranges.rules.focusScale.range.lowerBound, 1)
        XCTAssertFalse(ranges.hasErrors)
        view.cancelEditing()
        XCTAssertEqual(coordinator.dailyProgramRules, SessionCoordinator.defaultDailyProgramRules)

        let short = DailyProgramSettings(
            startMinutes: 570, dayHours: 8, focusMinutes: 1, restMinutes: 1,
            longBreakMinutes: 60, longBreakAfter: nil)
        selection.panel = .signals
        XCTAssertNil(view.save(short, morningNotifications: true, rules: ranges.rules))
        XCTAssertEqual(coordinator.programSettings, short)
        XCTAssertEqual(coordinator.dailyProgramRules.focusScale.step, 1)
        XCTAssertTrue(coordinator.morningNotificationsEnabled)

        let restored = RangeSettingsDraft(rules: SessionCoordinator.defaultDailyProgramRules)
        let form = DailyProgramView(
            draft: .constant(.init(settings: short)), endTime: "17:30", breakOptions: .init(options: []),
            showsRanges: true, scheduleError: coordinator.scheduleError(for: short, rules: restored.rules),
            validatesScheduleExternally: true, save: {}, cancel: {})
        XCTAssertFalse(form.isSaveEnabled)
        XCTAssertEqual(form.rangeScheduleMessage, "Исправь расписание")
        XCTAssertEqual(coordinator.programSettings.focusMinutes, 1)

        let corrected = DailyProgramSettings(
            startMinutes: 570, dayHours: 8, focusMinutes: 40, restMinutes: 20,
            longBreakMinutes: 60, longBreakAfter: nil)
        XCTAssertNil(view.save(corrected, morningNotifications: false, rules: restored.rules))
        XCTAssertEqual(coordinator.programSettings, corrected)
        XCTAssertEqual(coordinator.dailyProgramRules, SessionCoordinator.defaultDailyProgramRules)
        XCTAssertFalse(coordinator.morningNotificationsEnabled)
    }

    func testSecondAssignmentRemainsVisibleAndCanBeCorrected() throws {
        let context = makeContext()
        defer { context.defaults.removePersistentDomain(forName: context.suiteName) }
        let coordinator = context.coordinator
        let settings = DailyProgramSettings(
            startMinutes: 540, dayHours: 8, focusMinutes: 40, restMinutes: 20,
            longBreakMinutes: 60, longBreakAfter: 2,
            otherOverrides: [.init(afterFocusNumber: 4, durationMinutes: 30)])
        try coordinator.saveSettings(settings, rules: coordinator.dailyProgramRules, morningNotifications: false)

        var ranges = RangeSettingsDraft(rules: coordinator.dailyProgramRules)
        ranges.rows[3].minimum = "40"
        ranges.rows[3].updateScale()
        var draft = DailyProgramDraft(settings: coordinator.programSettings)
        XCTAssertNotNil(coordinator.scheduleError(for: draft.settings, rules: ranges.rules))
        XCTAssertEqual(draft.secondBreakMinutes, 30)
        XCTAssertEqual(draft.secondBreakAfter, 4)

        draft.secondBreakMinutes = 40
        let request = try XCTUnwrap(draft.secondOptionsRequest)
        let options = SessionCoordinator.longBreakOptions(for: request, rules: ranges.rules)
        draft.reconcileSecondBreak(with: options)
        XCTAssertEqual(draft.secondBreakAfter, 4)
        try coordinator.saveSettings(draft.settings, rules: ranges.rules, morningNotifications: false)
        XCTAssertEqual(coordinator.programSettings.otherOverrides, [.init(afterFocusNumber: 4, durationMinutes: 40)])
    }

    func testReminderDefaultsAndSharedSavePersistCheckboxAndThresholds() throws {
        let context = makeContext()
        defer { context.defaults.removePersistentDomain(forName: context.suiteName) }
        let coordinator = context.coordinator
        XCTAssertTrue(coordinator.alertSettings.pausedTimerReminderEnabled)
        XCTAssertEqual(coordinator.alertSettings.pausedTimerReminderIdleMinutes, 1)
        XCTAssertEqual(coordinator.alertSettings.pausedTimerReminderAfterReturnMinutes, 1)
        let view = SettingsPreviewView(coordinator: coordinator, close: {})
        let thresholds = PausedTimerReminderDraft(idleMinutes: "3", afterReturnMinutes: "5")

        XCTAssertNil(
            view.save(
                coordinator.programSettings, morningNotifications: false,
                pausedTimerReminderEnabled: false, reminderThresholds: thresholds))
        XCTAssertFalse(coordinator.alertSettings.pausedTimerReminderEnabled)
        XCTAssertEqual(coordinator.alertSettings.pausedTimerReminderIdleMinutes, 3)
        XCTAssertEqual(coordinator.alertSettings.pausedTimerReminderAfterReturnMinutes, 5)
        XCTAssertFalse(coordinator.alertSettings.morningNotificationsEnabled)
    }

    func testInvalidReminderThresholdsRejectSaveAndRestoreDefaultsResetsDraft() throws {
        let context = makeContext()
        defer { context.defaults.removePersistentDomain(forName: context.suiteName) }
        let coordinator = context.coordinator
        let original = coordinator.alertSettings
        let view = SettingsPreviewView(coordinator: coordinator, close: {})
        for invalid in [
            PausedTimerReminderDraft(idleMinutes: "", afterReturnMinutes: "1"),
            PausedTimerReminderDraft(idleMinutes: "0", afterReturnMinutes: "1"),
            PausedTimerReminderDraft(idleMinutes: "11", afterReturnMinutes: "1"),
            PausedTimerReminderDraft(idleMinutes: "1", afterReturnMinutes: "абв"),
            PausedTimerReminderDraft(idleMinutes: "1", afterReturnMinutes: "1.5"),
        ] {
            XCTAssertTrue(invalid.hasErrors)
            XCTAssertNil(invalid.applying(to: original))
            XCTAssertEqual(
                view.save(
                    coordinator.programSettings, morningNotifications: false,
                    pausedTimerReminderEnabled: true, reminderThresholds: invalid),
                "Проверьте пороги напоминания.")
            XCTAssertEqual(coordinator.alertSettings, original)
        }

        var draft = PausedTimerReminderDraft(idleMinutes: "3", afterReturnMinutes: "5")
        draft.restoreDefaults()
        XCTAssertEqual(draft.idleMinutes, "1")
        XCTAssertEqual(draft.afterReturnMinutes, "1")
        XCTAssertFalse(draft.hasErrors)
        XCTAssertEqual(PausedTimerReminderDraft(idleMinutes: "10", afterReturnMinutes: "1").idleValue, 10)
    }

    func testReminderDraftChangesAreDetectedForEscConfirmationAndCancelDiscards() throws {
        let context = makeContext()
        defer { context.defaults.removePersistentDomain(forName: context.suiteName) }
        let coordinator = context.coordinator
        let view = SettingsPreviewView(coordinator: coordinator, close: {})
        let program = coordinator.programSettings
        let ranges = RangeSettingsDraft(rules: coordinator.dailyProgramRules)
        let thresholds = PausedTimerReminderDraft(alertSettings: coordinator.alertSettings)
        XCTAssertFalse(
            view.hasDraftChanges(
                program: program, ranges: ranges, morningNotifications: false,
                reminderEnabled: true, reminderThresholds: thresholds))
        XCTAssertTrue(
            view.hasDraftChanges(
                program: program, ranges: ranges, morningNotifications: false,
                reminderEnabled: false, reminderThresholds: thresholds))
        XCTAssertTrue(
            view.hasDraftChanges(
                program: program, ranges: ranges, morningNotifications: false,
                reminderEnabled: true,
                reminderThresholds: PausedTimerReminderDraft(idleMinutes: "2", afterReturnMinutes: "1")))

        var alerts = coordinator.alertSettings
        alerts.pausedTimerReminderEnabled = false
        alerts.pausedTimerReminderIdleMinutes = 3
        alerts.pausedTimerReminderAfterReturnMinutes = 5
        try coordinator.saveSettings(program, rules: coordinator.dailyProgramRules, alerts: alerts)
        view.cancelEditing()
        XCTAssertEqual(coordinator.alertSettings, alerts)
    }

    func testTimeComboDraftAcceptsCustomMinutesAndRetainsLastValidScaleOnInvalidInput() {
        var ranges = RangeSettingsDraft(rules: SessionCoordinator.defaultDailyProgramRules)
        ranges.rows[0].minimum = "06:05"
        ranges.rows[0].maximum = "06:35"
        ranges.rows[0].step = "15"
        ranges.rows[0].updateScale()
        XCTAssertFalse(ranges.hasErrors)
        XCTAssertEqual(ranges.rules.startMinutes.range, 365...395)
        for invalidTime in ["24:00", "06:60", "06:", "-1:00"] {
            ranges.rows[0].minimum = invalidTime
            ranges.rows[0].updateScale()
            XCTAssertTrue(ranges.hasErrors)
            XCTAssertEqual(ranges.rules.startMinutes.range, 365...395)
        }
    }

    func testTimeOptionsFollowEditedStepBeforeTheEndIsCorrected() {
        var row = RangeSettingsDraft(rules: SessionCoordinator.defaultDailyProgramRules).rows[0]
        XCTAssertEqual(Array(row.timeOptions(isEnd: false).prefix(3)), ["00:00", "00:30", "01:00"])
        row.minimum = "06:05"
        row.step = "15"
        row.updateScale()
        XCTAssertTrue(row.hasError)
        XCTAssertEqual(Array(row.timeOptions(isEnd: false).prefix(3)), ["00:00", "00:15", "00:30"])
        XCTAssertEqual(Array(row.timeOptions(isEnd: true).prefix(3)), ["06:05", "06:20", "06:35"])
        row.step = "1"
        XCTAssertEqual(Array(row.timeOptions(isEnd: true).prefix(3)), ["06:05", "06:06", "06:07"])
    }

    private func makeContext() -> TestContext {
        let suiteName = "SettingsPreviewViewTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let coordinator = SessionCoordinator(
            settings: SettingsStore(defaults: defaults),
            integration: SettingsTestMacIntegration())
        return TestContext(suiteName: suiteName, defaults: defaults, coordinator: coordinator)
    }
}

@MainActor
private struct TestContext {
    let suiteName: String
    let defaults: UserDefaults
    let coordinator: SessionCoordinator
}

@MainActor
private final class SettingsTestMacIntegration: MacIntegrating {
    func startObserving(_ handler: @escaping (MacSystemEvent) -> Void) {}
    func stopObserving() {}
    func scheduleBoundary(after seconds: TimeInterval, handler: @escaping () -> Void) {}
    func cancelScheduledBoundary() {}
}
