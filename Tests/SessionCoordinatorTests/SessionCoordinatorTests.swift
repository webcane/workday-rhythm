import Foundation
import XCTest

@testable import MacIntegration
@testable import Program
@testable import SessionCoordinator
@testable import SettingsStore

@MainActor
final class SessionCoordinatorTests: XCTestCase {
    func testMorningDeadlineReplansAndFiresWithoutSystemEvent() async throws {
        let environment = makeEnvironment()
        environment.time.advance(minutes: -10)
        let notifications = FakeMorningNotifications()
        let wait = FakeMorningWait()
        let coordinator = environment.coordinator(morningNotifications: notifications, waitForMorning: wait.sleep)
        try await coordinator.setMorningNotificationsEnabled(true)
        await waitFor { wait.delays.count == 1 }
        XCTAssertEqual(wait.delays, [600])

        let saved = coordinator.programSettings
        let later = DailyProgramSettings(
            startMinutes: 570, dayHours: saved.dayHours, focusMinutes: saved.focusMinutes,
            restMinutes: saved.restMinutes, longBreakMinutes: saved.longBreakMinutes,
            longBreakAfter: saved.longBreakAfter)
        try coordinator.saveProgram(later)
        await waitFor { wait.delays.count == 2 }
        XCTAssertEqual(wait.delays, [600, 2400])
        environment.time.advance(minutes: 5)
        environment.integration.emit(.clockChanged)
        await waitFor { wait.delays.count == 3 }
        XCTAssertEqual(wait.delays.last, 2100)
        environment.integration.emit(.timeZoneChanged)
        await waitFor { wait.delays.count == 4 }
        XCTAssertEqual(wait.delays.last, 2100)

        wait.fireFirst()
        wait.fireFirst()
        wait.fireFirst()
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(notifications.attempts, 0)
        environment.time.advance(minutes: 35)
        wait.fireFirst()
        await waitFor { notifications.dates.count == 1 }
        XCTAssertEqual(notifications.dates, [environment.time.date])
        XCTAssertEqual(coordinator.status.stage, .ready)
    }

    func testMorningFailureReleasesReservationAndNextWakeRetries() async throws {
        let environment = makeEnvironment()
        let notifications = FakeMorningNotifications()
        notifications.failNext = true
        try environment.settings.saveAlertSettings(.init(morningNotificationsEnabled: true))
        let coordinator = environment.coordinator(morningNotifications: notifications)
        await waitFor { notifications.attempts == 1 && environment.settings.lastStartPromptDate() == nil }
        XCTAssertTrue(notifications.dates.isEmpty)
        environment.integration.emit(.wake)
        await waitFor { notifications.dates.count == 1 }
        XCTAssertEqual(notifications.attempts, 2)
        XCTAssertEqual(environment.settings.lastStartPromptDate(), environment.time.date)
        XCTAssertEqual(coordinator.status.stage, .ready)
    }

    private func waitFor(_ predicate: () -> Bool) async {
        for _ in 0..<1000 {
            if predicate() { return }
            await Task.yield()
        }
        XCTFail("Ожидаемое событие не наступило")
    }

    func testMorningNotificationDoesNotStartDayAndRejectsStaleAction() async throws {
        let environment = makeEnvironment()
        let notifications = FakeMorningNotifications()
        let coordinator = environment.coordinator(morningNotifications: notifications)
        try await coordinator.setMorningNotificationsEnabled(true)
        environment.integration.emit(.wake)
        environment.integration.emit(.activity)
        for _ in 0..<100 where notifications.dates.isEmpty { await Task.yield() }
        XCTAssertEqual(notifications.dates.count, 1)
        XCTAssertEqual(coordinator.status.stage, .ready)

        let now = environment.time.snapshot().date
        notifications.onStart?(now.addingTimeInterval(-86_400))
        XCTAssertEqual(coordinator.status.stage, .ready)
        notifications.onStart?(now)
        XCTAssertEqual(coordinator.status.stage, .focus)
        let status = coordinator.status
        notifications.onStart?(now)
        XCTAssertEqual(coordinator.status, status)
        XCTAssertEqual(environment.settings.lastStartedDay(), now)
    }

    func testMorningPermissionIsRequestedOnlyWhenUndetermined() async throws {
        let environment = makeEnvironment()
        let notifications = FakeMorningNotifications()
        notifications.permission = .undetermined
        let coordinator = environment.coordinator(morningNotifications: notifications)
        try await coordinator.setMorningNotificationsEnabled(true)
        XCTAssertEqual(notifications.permissionRequests, 1)
        XCTAssertTrue(coordinator.morningNotificationsEnabled)
        try await coordinator.setMorningNotificationsEnabled(false)
        try await coordinator.setMorningNotificationsEnabled(true)
        XCTAssertEqual(notifications.permissionRequests, 1)
        XCTAssertTrue(notifications.dates.isEmpty)
        XCTAssertNil(environment.settings.lastStartPromptDate())
        XCTAssertEqual(coordinator.status.stage, .ready)
    }

    func testExternalPermissionRevocationPreventsMorningDelivery() async throws {
        let environment = makeEnvironment()
        let notifications = FakeMorningNotifications()
        notifications.permission = .denied
        try environment.settings.saveAlertSettings(.init(morningNotificationsEnabled: true))
        let coordinator = environment.coordinator(morningNotifications: notifications)
        await waitFor { notifications.permissionReads == 1 }
        XCTAssertEqual(notifications.attempts, 0)
        XCTAssertNil(environment.settings.lastStartPromptDate())
        notifications.permission = .allowed
        environment.integration.emit(.activity)
        await waitFor { notifications.dates.count == 1 }
        XCTAssertEqual(notifications.permissionRequests, 0)
        XCTAssertEqual(coordinator.status.stage, .ready)
    }

    func testRestWindowStateClearsOnStopAndStaleBoundaryIsSilent() throws {
        let environment = makeEnvironment()
        var sounds = 0
        let coordinator = environment.coordinator(playIntervalSound: { sounds += 1 })
        var stages: [SessionStage] = []
        coordinator.onStatusChange = { stages.append($0.stage) }
        coordinator.startDay()
        environment.time.advance(minutes: 40)
        environment.integration.emit(.wake)
        let boundary = try XCTUnwrap(environment.integration.boundaryHandler)
        try coordinator.saveProgram(program(focusMinutes: 45))
        coordinator.stopSession()
        environment.time.advance(minutes: 30)
        boundary()
        XCTAssertEqual(stages, [.focus, .rest, .rest, .ready, .ready])
        XCTAssertFalse(coordinator.completedRest)
        XCTAssertEqual(sounds, 1)
    }

    func testExpiredRestReconcilesEvenWhenBoundaryCallbackIsLate() throws {
        let environment = makeEnvironment()
        var sounds = 0
        let coordinator = environment.coordinator(playIntervalSound: { sounds += 1 })
        try coordinator.saveProgram(program(focusMinutes: 40))
        coordinator.startDay()
        environment.time.advance(minutes: 40)
        try XCTUnwrap(environment.integration.boundaryHandler)()
        let lateCallback = try XCTUnwrap(environment.integration.boundaryHandler)
        environment.time.advance(minutes: 19)
        XCTAssertFalse(coordinator.reconcileExpiredRest())
        XCTAssertEqual(coordinator.status.stage, .rest)

        environment.time.advance(minutes: 1)
        XCTAssertTrue(coordinator.reconcileExpiredRest())
        XCTAssertEqual(coordinator.status.stage, .awaitingConfirmation)
        XCTAssertTrue(coordinator.completedRest)
        lateCallback()
        XCTAssertFalse(coordinator.reconcileExpiredRest())
        XCTAssertEqual(sounds, 2)
    }

    func testRestBoundaryPublishesConfirmationWithoutSystemEvent() throws {
        let environment = makeEnvironment()
        let coordinator = environment.coordinator()
        try coordinator.saveProgram(program(focusMinutes: 40))
        var published: [SessionStage] = []
        coordinator.onStatusChange = { published.append($0.stage) }
        coordinator.startDay()
        environment.time.advance(minutes: 40)
        try XCTUnwrap(environment.integration.boundaryHandler)()
        XCTAssertEqual(published.last, .rest)
        XCTAssertEqual(environment.integration.boundaryDelay, 1200)

        environment.time.advance(minutes: 20)
        try XCTUnwrap(environment.integration.boundaryHandler)()
        XCTAssertEqual(published, [.focus, .rest, .awaitingConfirmation])
        XCTAssertTrue(coordinator.completedRest)
    }

    func testPlaysOnceAtEachIntervalBoundary() throws {
        let environment = makeEnvironment()
        var soundCount = 0
        let coordinator = environment.coordinator(playIntervalSound: { soundCount += 1 })
        try coordinator.saveProgram(program(focusMinutes: 40))
        coordinator.startDay()
        XCTAssertEqual(soundCount, 0)

        environment.time.advance(minutes: 40)
        environment.integration.emit(.wake)
        environment.integration.emit(.activity)
        XCTAssertEqual(coordinator.status.stage, .rest)
        XCTAssertEqual(soundCount, 1)

        environment.time.advance(minutes: 20)
        environment.integration.emit(.wake)
        environment.integration.emit(.activity)
        XCTAssertEqual(coordinator.status.stage, .awaitingConfirmation)
        XCTAssertEqual(soundCount, 2)
    }

    func testLongBreakOptionsAreIndependentOfSessionState() throws {
        let environment = makeEnvironment()
        let coordinator = environment.coordinator()
        let saved = try program(focusMinutes: 45)
        try coordinator.saveProgram(saved)
        let request = LongBreakOptionsRequest(
            startMinutes: 540, dayHours: 8, focusMinutes: 40, restMinutes: 20, durationMinutes: 60)

        func checkProjection(_ coordinator: SessionCoordinator, stage: SessionStage) {
            let status = coordinator.status
            XCTAssertEqual(status.stage, stage)
            let snapshot = coordinator.projectLongBreakOptions(request)
            XCTAssertNil(snapshot.errorMessage)
            XCTAssertEqual(Array(snapshot.options.prefix(3).map(\.startMinutes)), [580, 640, 700])
            XCTAssertEqual(coordinator.status, status)
            XCTAssertEqual(coordinator.program, saved)
            XCTAssertEqual(environment.settings.loadProgram(), saved)
        }

        checkProjection(coordinator, stage: .ready)
        coordinator.startDay()
        checkProjection(coordinator, stage: .focus)
        coordinator.pause()
        checkProjection(coordinator, stage: .paused)
        environment.time.advance(minutes: 75)
        environment.integration.emit(.wake)
        checkProjection(coordinator, stage: .paused)
        coordinator.stopSession()
        checkProjection(environment.coordinator(), stage: .ready)
    }

    func testUnavailableAndInvalidDraftsDoNotReuseSuccessfulProjection() {
        let coordinator = makeEnvironment().coordinator()
        let valid = coordinator.projectLongBreakOptions(
            .init(startMinutes: 540, dayHours: 8, focusMinutes: 40, restMinutes: 20, durationMinutes: 60))
        XCTAssertEqual(valid.options.first?.startMinutes, 580)
        XCTAssertEqual(valid.options.first?.isAvailable, true)

        let unavailable = coordinator.projectLongBreakOptions(
            .init(startMinutes: 540, dayHours: 4, focusMinutes: 120, restMinutes: 35, durationMinutes: 20))
        XCTAssertEqual(unavailable.options, [.init(afterFocusNumber: 1, startMinutes: 660, isAvailable: false)])
        XCTAssertNil(unavailable.errorMessage)

        let invalid = coordinator.projectLongBreakOptions(
            .init(startMinutes: 540, dayHours: 4, focusMinutes: 0, restMinutes: 20, durationMinutes: 60))
        XCTAssertTrue(invalid.options.isEmpty)
        XCTAssertFalse(invalid.errorMessage?.isEmpty ?? true)
    }

    func testRulesSnapshotDoesNotExposeProgramModelToPresentation() {
        let coordinator = makeEnvironment().coordinator()

        let rules = coordinator.dailyProgramRules

        XCTAssertEqual(rules.startMinutes.range, 480...780)
        XCTAssertEqual(rules.startMinutes.step, 30)
        XCTAssertEqual(rules.allowedDayHours, [4, 6, 8, 10])
        XCTAssertEqual(rules.focusDurationMinutes, 10...120)
        XCTAssertEqual(rules.restDurationMinutes, 5...35)
        XCTAssertEqual(rules.restOverrideDurationMinutes, 20...240)
    }

    func testSavingEditableSettingsPersistsAndAppliesProgram() throws {
        let environment = makeEnvironment()
        let coordinator = environment.coordinator()
        let values = DailyProgramSettings(
            startMinutes: 540,
            dayHours: 8,
            focusMinutes: 45,
            restMinutes: 15,
            longBreakMinutes: 60,
            longBreakAfter: 4
        )

        try coordinator.saveProgram(values)

        XCTAssertEqual(coordinator.programSettings, values)
        XCTAssertEqual(environment.settings.loadProgram().endMinutes, 17 * 60 + 45)
    }

    func testSaveAndBoundaryAreSerializedAndStaleBoundaryDoesNotDuplicateSignal() throws {
        let environment = makeEnvironment()
        var signals: [SessionSignal] = []
        let coordinator = environment.coordinator(signalHandler: { signals.append($0) })
        coordinator.startDay()
        let staleBoundary = environment.integration.boundaryHandler
        XCTAssertNotNil(staleBoundary)

        environment.time.advance(minutes: 30)
        try coordinator.saveProgram(try program(focusMinutes: 20))
        XCTAssertEqual(signals, [.focusCompleted(number: 1)])
        XCTAssertEqual(coordinator.status.stage, .rest)

        staleBoundary?()
        XCTAssertEqual(signals, [.focusCompleted(number: 1)])
        XCTAssertGreaterThanOrEqual(environment.integration.cancelCount, 2)
    }

    func testRepeatedWakeProducesOneCurrentSignal() throws {
        let environment = makeEnvironment()
        var signals: [SessionSignal] = []
        var sounds = 0
        let coordinator = environment.coordinator(
            playIntervalSound: { sounds += 1 },
            signalHandler: { signals.append($0) })
        coordinator.startDay()
        environment.time.advance(minutes: 75)

        environment.integration.emit(.wake)
        environment.integration.emit(.wake)

        XCTAssertEqual(sounds, 1)
        XCTAssertTrue(coordinator.completedRest)
        XCTAssertEqual(signals, [.restCompleted(number: 1)])
        XCTAssertEqual(coordinator.status.stage, .awaitingConfirmation)
    }

    func testSaveAndBoundaryAtSameTimeInEitherOrder() throws {
        for boundaryFirst in [false, true] {
            let environment = makeEnvironment()
            var signals: [SessionSignal] = []
            let coordinator = environment.coordinator(signalHandler: { signals.append($0) })
            coordinator.startDay()
            let boundary = try XCTUnwrap(environment.integration.boundaryHandler)
            environment.time.advance(minutes: 40)

            if boundaryFirst { boundary() }
            try coordinator.saveProgram(try program(focusMinutes: 20))
            if !boundaryFirst { boundary() }

            XCTAssertEqual(coordinator.status.stage, .rest)
            XCTAssertEqual(signals, [.focusCompleted(number: 1)])
            XCTAssertEqual(environment.integration.boundaryDelay, 1200)
        }
    }

    func testOverdueSaveAndRepeatedCommandsScheduleOnlyCurrentStage() throws {
        let environment = makeEnvironment()
        var signals: [SessionSignal] = []
        let coordinator = environment.coordinator(signalHandler: { signals.append($0) })
        coordinator.startDay()
        coordinator.startDay()
        let overdue = try XCTUnwrap(environment.integration.boundaryHandler)
        environment.time.advance(minutes: 45)
        try coordinator.saveProgram(try program(focusMinutes: 20))
        overdue()
        XCTAssertEqual(coordinator.status.stage, .rest)
        XCTAssertEqual(signals, [.focusCompleted(number: 1)])
        XCTAssertEqual(environment.integration.boundaryDelay, 1200)

        environment.time.advance(minutes: 20)
        try XCTUnwrap(environment.integration.boundaryHandler)()
        coordinator.continueAfterRest()
        coordinator.continueAfterRest()
        environment.time.advance(minutes: 5)
        coordinator.pause()
        environment.time.advance(minutes: 10)
        coordinator.resume()
        coordinator.resume()
        XCTAssertEqual(coordinator.status.stage, .focus)
        XCTAssertEqual(signals, [.focusCompleted(number: 1), .restCompleted(number: 1)])
        XCTAssertEqual(environment.integration.boundaryDelay, 900)
    }

    func testClockChangeKeepsRemainingDuration() {
        let environment = makeEnvironment()
        let coordinator = environment.coordinator()
        coordinator.startDay()
        environment.time.advance(minutes: 25)
        environment.time.date = environment.time.date.addingTimeInterval(3_600)

        environment.integration.emit(.clockChanged)

        XCTAssertEqual(coordinator.status.remainingSeconds, 15 * 60)
    }

    func testReadingFocusProgressUsesCurrentMonotonicTime() async {
        let environment = makeEnvironment()
        let coordinator = environment.coordinator()
        coordinator.startDay()
        environment.time.advance(minutes: 10)
        environment.time.date = environment.time.date.addingTimeInterval(3_600)

        let status = coordinator.status

        XCTAssertEqual(status.stage, .focus)
        XCTAssertEqual(status.intervalDurationSeconds, 2_400)
        XCTAssertEqual(status.remainingSeconds, 1_800)
    }

    func testPausedFocusProgressStaysFrozenAndResumesFromRemainingTime() async {
        let environment = makeEnvironment()
        let coordinator = environment.coordinator()
        coordinator.startDay()
        environment.time.advance(minutes: 10)
        coordinator.pause()
        environment.time.advance(minutes: 15)

        XCTAssertEqual(coordinator.status.stage, .paused)
        XCTAssertEqual(coordinator.status.intervalDurationSeconds, 2_400)
        XCTAssertEqual(coordinator.status.remainingSeconds, 1_800)

        coordinator.resume()
        XCTAssertEqual(coordinator.status.stage, .focus)
        XCTAssertEqual(coordinator.status.remainingSeconds, 1_800)
        environment.time.advance(minutes: 5)
        XCTAssertEqual(coordinator.status.intervalDurationSeconds, 2_400)
        XCTAssertEqual(coordinator.status.remainingSeconds, 1_500)
    }

    func testReadingLongRestProgressUsesItsIndividualDuration() async throws {
        let environment = makeEnvironment()
        let coordinator = environment.coordinator()
        try coordinator.saveProgram(
            .init(
                startMinutes: 540, dayHours: 8, focusMinutes: 40, restMinutes: 20,
                longBreakMinutes: 60, longBreakAfter: 1))
        coordinator.startDay()
        environment.time.advance(minutes: 40)
        try XCTUnwrap(environment.integration.boundaryHandler)()
        environment.time.advance(minutes: 10)

        let status = coordinator.status

        XCTAssertEqual(status.stage, .rest)
        XCTAssertEqual(status.intervalDurationSeconds, 3_600)
        XCTAssertEqual(status.remainingSeconds, 3_000)
    }

    func testStatusUpdatesFollowBoundariesWakeAndDayEnd() throws {
        let environment = makeEnvironment()
        var signals: [SessionSignal] = []
        var updates: [SessionStatus] = []
        let coordinator = environment.coordinator(signalHandler: { signals.append($0) })
        coordinator.onStatusChange = { updates.append($0) }

        coordinator.startDay()
        environment.time.advance(minutes: 40)
        try XCTUnwrap(environment.integration.boundaryHandler)()
        XCTAssertEqual(updates.last?.remainingSeconds, 1_200)

        environment.time.advance(minutes: 25)
        environment.integration.emit(.wake)
        environment.time.advance(minutes: 415)
        try XCTUnwrap(environment.integration.boundaryHandler)()

        XCTAssertEqual(updates.map(\.stage), [.focus, .rest, .awaitingConfirmation, .finished])
        XCTAssertEqual(signals, [.focusCompleted(number: 1), .restCompleted(number: 1), .dayFinished])
    }

    func testStatusReadsAtExpiredBoundaryDoNotAdvanceOrSendSignals() throws {
        let environment = makeEnvironment()
        var signals: [SessionSignal] = []
        var updates: [SessionStage] = []
        let coordinator = environment.coordinator(signalHandler: { signals.append($0) })
        coordinator.onStatusChange = { updates.append($0.stage) }
        coordinator.startDay()
        environment.time.advance(minutes: 41)

        XCTAssertEqual(coordinator.status.remainingSeconds, 0)
        XCTAssertEqual(coordinator.status.stage, .focus)
        XCTAssertTrue(signals.isEmpty)
        XCTAssertEqual(updates, [.focus])

        try XCTUnwrap(environment.integration.boundaryHandler)()
        XCTAssertEqual(updates, [.focus, .rest])
        XCTAssertEqual(signals, [.focusCompleted(number: 1)])
    }

    func testStatusUpdatesAfterPauseResumeSaveAndStop() throws {
        let environment = makeEnvironment()
        var updates: [SessionStatus] = []
        let coordinator = environment.coordinator()
        coordinator.onStatusChange = { updates.append($0) }
        coordinator.startDay()
        environment.time.advance(minutes: 10)
        coordinator.pause()
        coordinator.resume()
        try coordinator.saveProgram(try program(focusMinutes: 50))
        coordinator.stopSession()

        XCTAssertEqual(updates.map(\.stage), [.focus, .paused, .focus, .focus, .ready])
        XCTAssertEqual(updates.map(\.remainingSeconds), [2_400, 1_800, 1_800, 2_400, nil])
    }

    func testExitDropsSessionButKeepsSettings() throws {
        let environment = makeEnvironment()
        let saved = try program(focusMinutes: 45)
        let coordinator = environment.coordinator()
        try coordinator.saveProgram(saved)
        coordinator.startDay()
        XCTAssertEqual(coordinator.status.stage, .focus)

        coordinator.stopSession()
        XCTAssertEqual(coordinator.status.stage, .ready)

        let replacement = environment.coordinator()
        XCTAssertEqual(replacement.status.stage, .ready)
        XCTAssertEqual(replacement.program, saved)
    }

    func testSavingSettingsBeforeStartingDayStartsFullFocus() throws {
        let environment = makeEnvironment()
        let coordinator = environment.coordinator()
        try coordinator.saveProgram(coordinator.programSettings)
        coordinator.startDay()
        XCTAssertEqual(coordinator.status.stage, .focus)
        XCTAssertEqual(coordinator.status.remainingSeconds, 2400)
        XCTAssertNotNil(environment.integration.boundaryHandler)
    }

    func testRejectedStartExplainsConfiguredHoursAndCurrentTime() throws {
        let environment = makeEnvironment()
        let coordinator = environment.coordinator()
        environment.time.advance(minutes: 500)
        let message = try XCTUnwrap(coordinator.startDay())
        XCTAssertTrue(message.contains("09:00"))
        XCTAssertTrue(message.contains("17:00"))
        XCTAssertTrue(message.contains("17:20"))
        XCTAssertTrue(message.contains("40 мин"))
        XCTAssertEqual(coordinator.status.stage, .ready)
        XCTAssertNil(environment.integration.boundaryHandler)
    }

    func testEditingFirstRestPreservesSecondSavedAssignment() throws {
        let environment = makeEnvironment()
        let coordinator = environment.coordinator()
        let second = RestDurationOverride(afterFocusNumber: 7, durationMinutes: 30)
        let original = try DailyProgram(
            startMinutes: 540, dayHours: 10,
            defaults: [.init(kind: .focus, durationMinutes: 40), .init(kind: .rest, durationMinutes: 20)],
            restDurationOverrides: [.init(afterFocusNumber: 3, durationMinutes: 60), second])
        try coordinator.saveProgram(original)
        for restMinutes in [20, 15] {
            try coordinator.saveProgram(
                DailyProgramSettings(
                    startMinutes: 540, dayHours: 10, focusMinutes: 40, restMinutes: restMinutes,
                    longBreakMinutes: 90, longBreakAfter: 4))
            XCTAssertEqual(
                environment.settings.loadProgram().restDurationOverrides,
                [.init(afterFocusNumber: 4, durationMinutes: 90), second])
        }
    }

    func testInvalidSaveDuringFocusDoesNotChangeSessionStorageOrSignals() throws {
        let environment = makeEnvironment()
        var signals: [SessionSignal] = []
        let coordinator = environment.coordinator(signalHandler: { signals.append($0) })
        coordinator.startDay()
        environment.time.advance(minutes: 10)
        let original = coordinator.status
        let saved = environment.settings.loadProgram()
        XCTAssertThrowsError(
            try coordinator.saveProgram(
                DailyProgramSettings(
                    startMinutes: 540, dayHours: 8, focusMinutes: 0, restMinutes: 20,
                    longBreakMinutes: 60, longBreakAfter: 4)))
        XCTAssertEqual(coordinator.status, original)
        XCTAssertEqual(environment.settings.loadProgram(), saved)
        XCTAssertTrue(signals.isEmpty)
    }

    func testCallbackAfterStopCannotRestartSession() throws {
        let environment = makeEnvironment()
        var signals: [SessionSignal] = []
        let coordinator = environment.coordinator(signalHandler: { signals.append($0) })
        coordinator.startDay()
        let callback = try XCTUnwrap(environment.integration.boundaryHandler)
        coordinator.stopSession()
        environment.time.advance(minutes: 75)
        callback()
        XCTAssertEqual(coordinator.status.stage, .ready)
        XCTAssertNil(coordinator.status.remainingSeconds)
        XCTAssertNil(environment.integration.boundaryHandler)
        XCTAssertTrue(signals.isEmpty)
    }

    func testConfiguredMinuteCycleAppliesDuringFocusAndRejectsInvalidDraft() throws {
        let environment = makeEnvironment()
        let coordinator = environment.coordinator()
        let standard = SessionCoordinator.defaultDailyProgramRules
        let rules = DailyProgramRulesSnapshot(
            start: standard.startMinutes, focus: .init(range: 1...120, step: 1),
            rest: .init(range: 1...35, step: 1), restOverride: standard.restOverrideScale)
        let short = DailyProgramSettings(
            startMinutes: 540, dayHours: 8, focusMinutes: 1, restMinutes: 1,
            longBreakMinutes: 60, longBreakAfter: nil)
        coordinator.startDay()
        try coordinator.saveSettings(short, rules: rules, morningNotifications: false)
        XCTAssertEqual(coordinator.dailyProgramRules, rules)
        XCTAssertEqual(coordinator.status.remainingSeconds, 60)
        XCTAssertThrowsError(try coordinator.saveSettings(short, rules: standard, morningNotifications: true))
        XCTAssertEqual(coordinator.programSettings, short)
        XCTAssertFalse(coordinator.morningNotificationsEnabled)
        XCTAssertEqual(coordinator.status.remainingSeconds, 60)

        environment.time.advance(seconds: 59)
        environment.integration.emit(.wake)
        XCTAssertEqual(coordinator.status.stage, .focus)
        environment.time.advance(seconds: 1)
        try XCTUnwrap(environment.integration.boundaryHandler)()
        XCTAssertEqual(coordinator.status.stage, .rest)
        environment.time.advance(seconds: 59)
        environment.integration.emit(.wake)
        XCTAssertEqual(coordinator.status.stage, .rest)
        environment.time.advance(seconds: 1)
        try XCTUnwrap(environment.integration.boundaryHandler)()
        XCTAssertEqual(coordinator.status.stage, .awaitingConfirmation)
    }

    private func makeEnvironment() -> Environment {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = calendar.date(
            from: DateComponents(year: 2026, month: 1, day: 1, hour: 9))!
        return Environment(
            time: FakeTimeSource(date: date),
            integration: FakeMacIntegration(),
            settings: SettingsStore(defaults: isolatedDefaults()),
            calendar: calendar
        )
    }

    private func isolatedDefaults() -> UserDefaults {
        let name = "SessionCoordinatorTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func program(focusMinutes: Int = 40) throws -> DailyProgram {
        try DailyProgram(
            startMinutes: 540,
            dayHours: 8,
            defaults: [
                .init(kind: .focus, durationMinutes: focusMinutes),
                .init(kind: .rest, durationMinutes: 20),
            ]
        )
    }
}

@MainActor
private struct Environment {
    let time: FakeTimeSource
    let integration: FakeMacIntegration
    let settings: SettingsStore
    let calendar: Calendar

    func coordinator(
        morningNotifications: (any MorningNotifying)? = nil,
        waitForMorning: @escaping @MainActor (TimeInterval) async throws -> Void = { delay in
            try await Task.sleep(for: .seconds(delay))
        },
        playIntervalSound: @escaping () -> Void = {},
        signalHandler: @escaping (SessionSignal) -> Void = { _ in }
    ) -> SessionCoordinator {
        SessionCoordinator(
            settings: settings,
            integration: integration,
            timeSource: time,
            calendarProvider: { calendar },
            morningNotifications: morningNotifications,
            waitForMorning: waitForMorning,
            playIntervalSound: playIntervalSound,
            signalHandler: signalHandler
        )
    }
}

@MainActor
private final class FakeTimeSource: SystemTimeProviding {
    var date: Date
    var elapsedSeconds: TimeInterval

    init(date: Date, elapsedSeconds: TimeInterval = 0) {
        self.date = date
        self.elapsedSeconds = elapsedSeconds
    }

    func snapshot() -> SystemTimeSnapshot {
        SystemTimeSnapshot(date: date, elapsedSeconds: elapsedSeconds)
    }

    func advance(minutes: Int) {
        advance(seconds: minutes * 60)
    }

    func advance(seconds: Int) {
        let seconds = TimeInterval(seconds)
        date = date.addingTimeInterval(seconds)
        elapsedSeconds += seconds
    }
}

@MainActor
private final class FakeMacIntegration: MacIntegrating {
    private var eventHandler: ((MacSystemEvent) -> Void)?
    var boundaryHandler: (() -> Void)?
    var boundaryDelay: TimeInterval?
    var cancelCount = 0

    func startObserving(_ handler: @escaping (MacSystemEvent) -> Void) {
        eventHandler = handler
    }

    func stopObserving() {
        eventHandler = nil
        cancelScheduledBoundary()
    }

    func scheduleBoundary(after seconds: TimeInterval, handler: @escaping () -> Void) {
        boundaryHandler = handler
        boundaryDelay = seconds
    }

    func cancelScheduledBoundary() {
        cancelCount += 1
        boundaryHandler = nil
        boundaryDelay = nil
    }

    func emit(_ event: MacSystemEvent) {
        eventHandler?(event)
    }
}

@MainActor
private final class FakeMorningNotifications: MorningNotifying {
    var onStart: ((Date) -> Void)?
    private(set) var dates: [Date] = []

    var permission: MorningAuthorization = .allowed
    private(set) var permissionRequests = 0

    private(set) var permissionReads = 0

    func authorization() async -> MorningAuthorization {
        permissionReads += 1
        return permission
    }

    func requestAuthorization() async throws {
        permissionRequests += 1
        permission = .denied
    }

    var failNext = false
    private(set) var attempts = 0

    func send(for date: Date) async throws {
        attempts += 1
        if failNext {
            failNext = false
            throw CocoaError(.fileWriteUnknown)
        }
        dates.append(date)
    }
}

@MainActor
private final class FakeMorningWait {
    private(set) var delays: [TimeInterval] = []
    private var continuations: [CheckedContinuation<Void, Never>] = []

    func sleep(_ delay: TimeInterval) async {
        delays.append(delay)
        await withCheckedContinuation { continuations.append($0) }
    }

    func fireFirst() {
        guard !continuations.isEmpty else { return }
        continuations.removeFirst().resume()
    }
}
