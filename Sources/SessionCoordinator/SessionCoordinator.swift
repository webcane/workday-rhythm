import Foundation
import MacIntegration
import Program
import SettingsStore
import TimerEngine

/// Последовательно связывает чистое ядро, настройки и системные события macOS.
@MainActor
public final class SessionCoordinator {
    public nonisolated static let defaultDailyProgramSettings = DailyProgramSettings(program: .initial)
    public nonisolated static let defaultDailyProgramRules = DailyProgramRulesSnapshot(DailyProgramRules.standard)

    private var engine: TimerEngine
    private let settings: SettingsStore
    private let integration: any MacIntegrating
    private let timeSource: any SystemTimeProviding
    private let calendarProvider: () -> Calendar
    private let morningNotifications: (any MorningNotifying)?
    private let waitForMorning: @MainActor (TimeInterval) async throws -> Void
    private let pausedReminderNotifications: (any PausedTimerNotifying)?
    private let inputIdleSource: any SystemInputIdleProviding
    private let waitForReminderPoll: @MainActor (TimeInterval) async throws -> Void
    private static let reminderPollInterval: TimeInterval = 1
    private var morningTimer: Task<Void, Never>?
    private var reminderPollTask: Task<Void, Never>?
    private var checkingMorning = false
    private var stopped = false
    private var activePauseID: String?
    private var activePauseCount: Int?
    private var reminderTracker: PausedTimerReminderTracker?
    private var reminderNotifiedPauseID: String?
    private var reminderDeliveredPauseID: String?
    private let playIntervalSound: () -> Void
    private let signalHandler: (SessionSignal) -> Void
    private let log: (String) -> Void

    /// Получает снимок после обработки события; чтение status само не отправляет уведомлений.
    public private(set) var completedRest = false

    public var onStatusChange: ((SessionStatus) -> Void)?

    public var status: SessionStatus {
        let snapshot = engine.snapshot(atElapsedSeconds: timeSource.snapshot().elapsedSeconds)
        return SessionStatus(
            stage: stage(for: snapshot.phase),
            focusNumber: snapshot.focusNumber,
            restNumber: snapshot.restNumber,
            pauseCount: snapshot.pauseCount,
            remainingSeconds: snapshot.remainingSeconds,
            dayEnd: snapshot.dayEnd,
            intervalDurationSeconds: snapshot.intervalDurationSeconds
        )
    }

    public var program: DailyProgram {
        settings.loadProgram()
    }

    public var programSettings: DailyProgramSettings {
        let current = settings.loadConfiguredProgram()
        return DailyProgramSettings(program: current.program, unassignedBreakMinutes: current.unassignedBreakMinutes)
    }

    /// Ограничения формы как независимый от Program снимок.
    public var dailyProgramRules: DailyProgramRulesSnapshot {
        DailyProgramRulesSnapshot(settings.loadConfiguredProgram().rules)
    }

    /// Запрос формы через координатор, переданный оболочке приложения.
    public func projectLongBreakOptions(
        _ request: LongBreakOptionsRequest, rules: DailyProgramRulesSnapshot? = nil
    ) -> LongBreakOptionsSnapshot {
        let current = settings.loadConfiguredProgram()
        return Self.longBreakOptions(
            for: request, programRules: rules?.programRules ?? current.rules,
            preserving: current.program, originalRules: current.rules)
    }

    /// Синхронный расчёт черновика без изменения настроек и состояния сессии.
    public static func longBreakOptions(
        for request: LongBreakOptionsRequest, rules: DailyProgramRulesSnapshot? = nil
    ) -> LongBreakOptionsSnapshot {
        longBreakOptions(for: request, programRules: rules?.programRules)
    }

    private nonisolated static func longBreakOptions(
        for request: LongBreakOptionsRequest, programRules: DailyProgramRules?,
        preserving original: DailyProgram? = nil, originalRules: DailyProgramRules = .standard
    ) -> LongBreakOptionsSnapshot {
        do {
            let options = try LongBreakProjection.options(
                for: .init(
                    startMinutes: request.startMinutes, dayHours: request.dayHours,
                    defaults: [
                        .init(kind: .focus, durationMinutes: request.focusMinutes),
                        .init(kind: .rest, durationMinutes: request.restMinutes),
                    ], durationMinutes: request.durationMinutes,
                    otherOverrides: request.otherOverrides.map {
                        .init(afterFocusNumber: $0.afterFocusNumber, durationMinutes: $0.durationMinutes)
                    }, afterFocusNumber: request.afterFocusNumber),
                rules: programRules, preserving: original, originalRules: originalRules)
            return LongBreakOptionsSnapshot(
                options: options.map {
                    .init(
                        afterFocusNumber: $0.afterFocusNumber, startMinutes: $0.startMinutes,
                        isAvailable: $0.isAvailable)
                })
        } catch {
            return LongBreakOptionsSnapshot(
                options: [], errorMessage: "Исправьте параметры дня и длительности интервалов.")
        }
    }

    public init(
        settings: SettingsStore,
        integration: any MacIntegrating,
        timeSource: any SystemTimeProviding = MacSystemTimeSource(),
        calendarProvider: @escaping () -> Calendar = { .autoupdatingCurrent },
        morningNotifications: (any MorningNotifying)? = nil,
        waitForMorning: @escaping @MainActor (TimeInterval) async throws -> Void = { delay in
            try await Task.sleep(for: .seconds(delay))
        },
        pausedReminderNotifications: (any PausedTimerNotifying)? = nil,
        inputIdleSource: any SystemInputIdleProviding = MacSystemInputIdleSource(),
        waitForReminderPoll: @escaping @MainActor (TimeInterval) async throws -> Void = { delay in
            try await Task.sleep(for: .seconds(delay))
        },
        playIntervalSound: @escaping () -> Void = {},
        signalHandler: @escaping (SessionSignal) -> Void = { _ in },
        log: @escaping (String) -> Void = { print($0) }
    ) {
        self.engine = TimerEngine()
        self.settings = settings
        self.integration = integration
        self.timeSource = timeSource
        self.calendarProvider = calendarProvider
        self.morningNotifications = morningNotifications
        self.waitForMorning = waitForMorning
        self.pausedReminderNotifications = pausedReminderNotifications
        self.inputIdleSource = inputIdleSource
        self.waitForReminderPoll = waitForReminderPoll
        self.playIntervalSound = playIntervalSound
        self.signalHandler = signalHandler
        self.log = log
        integration.startObserving { [weak self] event in
            self?.handleSystemEvent(event)
        }
        morningNotifications?.onStart = { [weak self] date in
            self?.startFromNotification(date)
        }
        pausedReminderNotifications?.onResumePausedTimer = { [weak self] pauseID in
            self?.resumeFromPausedReminder(pauseID)
        }
        scheduleMorningCheck()
    }

    @discardableResult
    public func startDay() -> String? {
        let time = currentTime()
        let previous = status.stage
        process(engine.start(program: settings.loadProgram(), at: time, calendar: calendarProvider()))
        if status.stage == .focus && previous != .focus {
            settings.saveLastStartedDay(time.date)
        }
        finishUpdate()
        log(
            "[Таймер] Начать день: \(previous) → \(status.stage); время \(time.date); конец дня \(settings.loadProgram().endMinutes) мин от полуночи"
        )
        if status.stage != .focus {
            let program = settings.loadProgram()
            let formatter = DateFormatter()
            formatter.calendar = calendarProvider()
            formatter.timeZone = formatter.calendar.timeZone
            formatter.dateFormat = "HH:mm"
            func clock(_ minutes: Int) -> String {
                String(format: "%02d:%02d", minutes / 60, minutes % 60)
            }
            let reason =
                status.stage == .finished
                ? "Сессия сегодняшнего дня уже завершена."
                : "Полный интервал фокусирования (\(program.duration(for: .focus)) мин) не помещается до конца дня."
            let message =
                "\(reason)\n\nНачало дня по настройкам: \(clock(program.startMinutes)).\n"
                + "Конец дня по настройкам: \(clock(program.endMinutes)).\n"
                + "Сейчас: \(formatter.string(from: time.date)).\n\nПроверьте настройки рабочего дня."
            log("[Таймер] Запуск не выполнен: \(message)")
            return message
        }
        return nil
    }

    public func pause() {
        process(engine.pause(at: currentTime(), calendar: calendarProvider()))
        finishUpdate()
        log("[Таймер] Пауза: \(status.stage), остаток \(status.remainingSeconds ?? 0) с")
    }

    public func resume() {
        process(engine.resume(at: currentTime(), calendar: calendarProvider()))
        finishUpdate()
        log("[Таймер] Продолжить работу: \(status.stage), остаток \(status.remainingSeconds ?? 0) с")
    }

    public func continueAfterRest() {
        process(engine.continueAfterRest(at: currentTime(), calendar: calendarProvider()))
        finishUpdate()
    }

    public func saveProgram(_ program: DailyProgram) throws {
        try settings.saveProgram(program)
        applySavedProgram(program)
    }

    private func applySavedProgram(_ program: DailyProgram) {
        process(engine.updateProgram(program, at: currentTime(), calendar: calendarProvider()))
        finishUpdate()
        scheduleMorningCheck()
    }

    public func saveProgram(_ values: DailyProgramSettings) throws {
        try saveProgram(values.makeProgram(preserving: settings.loadProgram()))
    }

    public func scheduleError(for values: DailyProgramSettings, rules: DailyProgramRulesSnapshot) -> String? {
        let current = settings.loadConfiguredProgram()
        do {
            _ = try values.makeProgram(
                preserving: current.program, rules: rules.programRules, originalRules: current.rules)
            return nil
        } catch DailyProgram.ValidationError.invalidStartMinutes {
            return "Выберите начало дня по шкале."
        } catch DailyProgram.ValidationError.invalidDuration(.focus) {
            return "Выберите длительность фокусирования по шкале."
        } catch DailyProgram.ValidationError.invalidDuration(.rest) {
            return "Выберите длительность отдыха по шкале."
        } catch DailyProgram.ValidationError.invalidEnd {
            return "Конец дня должен быть позже его начала."
        } catch DailyProgram.ValidationError.focusDoesNotFit {
            return "Фокусирование не помещается до конца дня."
        } catch DailyProgram.ValidationError.restDoesNotFit {
            return "Обычный отдых после фокусирования не помещается до конца дня."
        } catch DailyProgram.ValidationError.unavailableRestOverride(let number) {
            return "Перерыв после фокусирования №\(number) не помещается в расписание."
        } catch {
            return "Исправьте длительность или начало перерыва."
        }
    }

    public func saveSettings(
        _ values: DailyProgramSettings, rules: DailyProgramRulesSnapshot, morningNotifications: Bool
    ) throws {
        var alerts = alertSettings
        alerts.morningNotificationsEnabled = morningNotifications
        try saveSettings(values, rules: rules, alerts: alerts)
    }

    public func saveSettings(
        _ values: DailyProgramSettings, rules: DailyProgramRulesSnapshot, alerts: AlertSettingsSnapshot
    ) throws {
        guard alerts.hasValidReminderThresholds else {
            throw AlertSettingsValidationError.invalidPausedTimerReminderThresholds
        }
        let current = settings.loadConfiguredProgram()
        let previousAlerts = settings.loadAlertSettings()
        let proposed = rules.programRules
        let program = try values.makeProgram(preserving: current.program, rules: proposed, originalRules: current.rules)
        let nextAlerts = alerts.settings
        let changedMorning = previousAlerts.morningNotificationsEnabled != nextAlerts.morningNotificationsEnabled
        let changedReminderEnabled =
            previousAlerts.pausedTimerReminderEnabled != nextAlerts.pausedTimerReminderEnabled
        let changedThresholds =
            previousAlerts.pausedTimerReminderIdleMinutes != nextAlerts.pausedTimerReminderIdleMinutes
            || previousAlerts.pausedTimerReminderAfterReturnMinutes
                != nextAlerts.pausedTimerReminderAfterReturnMinutes
        try settings.saveConfiguredProgram(
            program, rules: proposed, alerts: nextAlerts,
            unassignedBreakMinutes: values.longBreakAfter == nil ? values.longBreakMinutes : nil)
        if program != current.program {
            applySavedProgram(program)
        } else {
            scheduleMorningCheck()
        }
        if changedReminderEnabled || changedThresholds {
            applyReminderPreferenceChange(previous: previousAlerts, next: nextAlerts)
        }
        if (changedMorning && nextAlerts.morningNotificationsEnabled)
            || (changedReminderEnabled && nextAlerts.pausedTimerReminderEnabled)
        {
            requestNotificationPermissionAfterSave()
        }
    }

    public func handleSystemEvent(_ event: MacSystemEvent) {
        let time = currentTime()
        switch event {
        case .clockChanged, .timeZoneChanged:
            process(engine.calendarChanged(at: time, calendar: calendarProvider()))
            process(engine.advance(to: time, calendar: calendarProvider()))
        case .activity, .wake, .dayChanged:
            process(engine.advance(to: time, calendar: calendarProvider()))
        }
        finishUpdate()
        scheduleMorningCheck()
        switch event {
        case .wake:
            resetPausedReminderAfterWake()
        case .activity:
            pollPausedReminder()
        default:
            break
        }
    }

    public func stopSession() {
        stopped = true
        morningTimer?.cancel()
        morningNotifications?.onStart = nil
        pausedReminderNotifications?.onResumePausedTimer = nil
        reminderPollTask?.cancel()
        reminderPollTask = nil
        if let activePauseID {
            pausedReminderNotifications?.removeDeliveredPausedReminder(pauseID: activePauseID)
            pausedReminderNotifications?.removePendingPausedReminder(pauseID: activePauseID)
        }
        activePauseID = nil
        activePauseCount = nil
        reminderTracker = nil
        reminderNotifiedPauseID = nil
        reminderDeliveredPauseID = nil
        integration.cancelScheduledBoundary()
        integration.stopObserving()
        engine.stop()
        onStatusChange?(status)
    }

    public var morningNotificationsEnabled: Bool {
        settings.loadAlertSettings().morningNotificationsEnabled
    }

    public var alertSettings: AlertSettingsSnapshot {
        AlertSettingsSnapshot(settings.loadAlertSettings())
    }

    public func saveMorningNotificationPreference(_ enabled: Bool) throws {
        var alerts = settings.loadAlertSettings()
        alerts.morningNotificationsEnabled = enabled
        try settings.saveAlertSettings(alerts)
        scheduleMorningCheck()
        if enabled { requestNotificationPermissionAfterSave() }
    }

    private func requestNotificationPermissionAfterSave() {
        Task { [weak self] in
            guard let self else { return }
            do {
                try await requestNotificationPermissionIfNeeded()
            } catch {
                log("[Таймер] Не удалось запросить разрешение на уведомления: \(error)")
            }
            scheduleMorningCheck()
        }
    }

    public func setMorningNotificationsEnabled(_ enabled: Bool) async throws {
        var alerts = settings.loadAlertSettings()
        alerts.morningNotificationsEnabled = enabled
        try settings.saveAlertSettings(alerts)
        if enabled { try await requestNotificationPermissionIfNeeded() }
        scheduleMorningCheck()
    }

    private func requestNotificationPermissionIfNeeded() async throws {
        guard !stopped else { return }
        let alerts = alertSettings
        guard alerts.morningNotificationsEnabled || alerts.pausedTimerReminderEnabled else { return }
        if let morningNotifications {
            guard await morningNotifications.authorization() == .undetermined else { return }
            try await morningNotifications.requestAuthorization()
        } else if let pausedReminderNotifications {
            guard await pausedReminderNotifications.authorization() == .undetermined else { return }
            try await pausedReminderNotifications.requestAuthorization()
        }
    }

    private func scheduleMorningCheck() {
        morningTimer?.cancel()
        guard morningNotificationsEnabled, morningNotifications != nil, !stopped else { return }
        let now = timeSource.snapshot().date
        let minutes = settings.loadProgram().startMinutes
        guard
            let start = calendarProvider().date(
                bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: now
            )
        else { return }
        let delay = max(0, start.timeIntervalSince(now))
        morningTimer = Task { [weak self, waitForMorning] in
            if delay > 0 {
                do {
                    try await waitForMorning(delay)
                } catch {
                    return
                }
            }
            guard !Task.isCancelled else { return }
            self?.morningTimer = nil
            await self?.checkMorning()
        }
    }

    private func checkMorning() async {
        guard !checkingMorning, let morningNotifications, canOfferMorning else { return }
        checkingMorning = true
        defer { checkingMorning = false }
        guard await morningNotifications.authorization() == .allowed, canOfferMorning, !Task.isCancelled else {
            return
        }
        let date = timeSource.snapshot().date
        settings.saveLastStartPromptDate(date)
        do {
            try await morningNotifications.send(for: date)
        } catch {
            settings.clearLastStartPromptDate()
            log("[Таймер] Не удалось отправить утреннее уведомление: \(error)")
        }
    }

    private var canOfferMorning: Bool {
        guard !stopped, morningNotificationsEnabled, status.stage == .ready || status.stage == .finished else {
            return false
        }
        let now = timeSource.snapshot().date
        let calendar = calendarProvider()
        let local = calendar.dateComponents([.hour, .minute], from: now)
        let minutes = (local.hour ?? 0) * 60 + (local.minute ?? 0)
        guard minutes >= settings.loadProgram().startMinutes else { return false }
        return ![settings.lastStartedDay(), settings.lastStartPromptDate()].compactMap { $0 }.contains {
            calendar.isDate($0, inSameDayAs: now)
        }
    }

    private func startFromNotification(_ date: Date) {
        let now = timeSource.snapshot().date
        let calendar = calendarProvider()
        guard !stopped, morningNotificationsEnabled,
            calendar.isDate(date, inSameDayAs: now),
            status.stage == .ready || status.stage == .finished,
            settings.lastStartedDay().map({ !calendar.isDate($0, inSameDayAs: now) }) ?? true
        else { return }
        startDay()
    }

    private func currentTime() -> TimerTime {
        let time = timeSource.snapshot()
        return TimerTime(date: time.date, elapsedSeconds: time.elapsedSeconds)
    }

    /// Завершает истёкший отдых, если плановый callback ещё не обработан.
    @discardableResult
    public func reconcileExpiredRest() -> Bool {
        let current = status
        guard !stopped, current.stage == .rest, current.remainingSeconds == 0 else { return false }
        timerFired()
        return true
    }

    private func timerFired() {
        process(engine.advance(to: currentTime(), calendar: calendarProvider()))
        finishUpdate()
    }

    private func finishUpdate() {
        if status.stage != .awaitingConfirmation { completedRest = false }
        synchronizePausedReminder()
        rescheduleBoundary()
        onStatusChange?(status)
    }

    private func rescheduleBoundary() {
        integration.cancelScheduledBoundary()
        let now = timeSource.snapshot()
        if let remaining = engine.snapshot.remainingSeconds, remaining > 0 {
            integration.scheduleBoundary(after: remaining) { [weak self] in
                self?.timerFired()
            }
        } else if engine.snapshot.phase == .awaitingConfirmation,
            let dayEnd = engine.snapshot.dayEnd
        {
            integration.scheduleBoundary(after: max(0.05, dayEnd.timeIntervalSince(now.date))) {
                [weak self] in
                self?.timerFired()
            }
        }
    }

    private func process(_ effects: [TimerEffect]) {
        guard let effect = effects.last else { return }
        switch effect {
        case .focusCompleted(let number):
            playIntervalSound()
            signalHandler(.focusCompleted(number: number))
        case .restCompleted(let number):
            completedRest = true
            playIntervalSound()
            signalHandler(.restCompleted(number: number))
        case .dayFinished:
            signalHandler(.dayFinished)
        }
    }

    private var alertsAllowNotifications: Bool {
        let alerts = alertSettings
        return alerts.morningNotificationsEnabled || alerts.pausedTimerReminderEnabled
    }

    private var reminderConfiguration: PausedTimerReminderTracker.Configuration {
        let alerts = alertSettings
        return .init(
            idleThreshold: TimeInterval(alerts.pausedTimerReminderIdleMinutes * 60),
            afterReturnThreshold: TimeInterval(alerts.pausedTimerReminderAfterReturnMinutes * 60))
    }

    private var canRunPausedReminder: Bool {
        guard !stopped, activePauseID != nil, reminderNotifiedPauseID != activePauseID,
            pausedReminderNotifications != nil, alertSettings.pausedTimerReminderEnabled
        else { return false }
        return true
    }

    private func synchronizePausedReminder() {
        let current = status
        if current.stage == .paused {
            if activePauseID == nil || activePauseCount != current.pauseCount {
                if activePauseID != nil { endActivePause() }
                activePauseID = UUID().uuidString
                activePauseCount = current.pauseCount
            }
            ensurePausedReminderTracking()
        } else if activePauseID != nil {
            endActivePause()
        }
    }

    private func ensurePausedReminderTracking() {
        guard canRunPausedReminder, let pauseID = activePauseID else {
            reminderPollTask?.cancel()
            reminderPollTask = nil
            reminderTracker = nil
            return
        }
        if reminderTracker == nil {
            let snapshot = timeSource.snapshot()
            reminderTracker = PausedTimerReminderTracker(
                pauseID: pauseID, now: snapshot.elapsedSeconds,
                idleSeconds: inputIdleSource.secondsSinceLastInput(), configuration: reminderConfiguration,
                notifiedBy: reminderNotifiedPauseID)
        }
        if reminderPollTask == nil { scheduleReminderPoll() }
    }

    private func endActivePause() {
        reminderPollTask?.cancel()
        reminderPollTask = nil
        if let activePauseID {
            pausedReminderNotifications?.removeDeliveredPausedReminder(pauseID: activePauseID)
            pausedReminderNotifications?.removePendingPausedReminder(pauseID: activePauseID)
        }
        activePauseID = nil
        activePauseCount = nil
        reminderTracker = nil
        reminderNotifiedPauseID = nil
        reminderDeliveredPauseID = nil
    }

    private func scheduleReminderPoll() {
        reminderPollTask?.cancel()
        guard canRunPausedReminder else {
            reminderPollTask = nil
            return
        }
        let wait = waitForReminderPoll
        reminderPollTask = Task { [weak self] in
            do {
                try await wait(Self.reminderPollInterval)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            self.reminderPollTask = nil
            self.pollPausedReminder()
        }
    }

    private func pollPausedReminder() {
        guard canRunPausedReminder, let pauseID = activePauseID,
            let notifications = pausedReminderNotifications, var tracker = reminderTracker
        else { return }
        let snapshot = timeSource.snapshot()
        let shouldNotify = tracker.update(
            now: snapshot.elapsedSeconds, idleSeconds: inputIdleSource.secondsSinceLastInput(),
            configuration: reminderConfiguration)
        reminderTracker = tracker
        if shouldNotify {
            reminderNotifiedPauseID = pauseID
            sendPausedReminder(pauseID: pauseID, notifications: notifications)
        }
        if canRunPausedReminder { scheduleReminderPoll() } else { reminderPollTask = nil }
    }

    private func sendPausedReminder(pauseID: String, notifications: any PausedTimerNotifying) {
        Task { [weak self] in
            guard await notifications.authorization() == .allowed else {
                self?.log("[Таймер] Напоминание о паузе пропущено: уведомления запрещены")
                return
            }
            guard let self, self.isActivePausedReminder(pauseID) else { return }
            do {
                try await notifications.sendPausedReminder(pauseID: pauseID)
                guard self.isActivePausedReminder(pauseID) else {
                    notifications.removeDeliveredPausedReminder(pauseID: pauseID)
                    return
                }
                self.reminderDeliveredPauseID = pauseID
                self.log("[Таймер] Отправлено напоминание о паузе")
            } catch {
                self.log("[Таймер] Не удалось отправить напоминание о паузе: \(error)")
            }
        }
    }

    private func isActivePausedReminder(_ pauseID: String) -> Bool {
        !stopped && activePauseID == pauseID && alertSettings.pausedTimerReminderEnabled
    }

    private func resetPausedReminderAfterWake() {
        guard canRunPausedReminder, var tracker = reminderTracker else { return }
        let snapshot = timeSource.snapshot()
        tracker.handleWake(
            now: snapshot.elapsedSeconds, idleSeconds: inputIdleSource.secondsSinceLastInput(),
            configuration: reminderConfiguration)
        reminderTracker = tracker
        scheduleReminderPoll()
    }

    private func applyReminderPreferenceChange(previous: AlertSettings, next: AlertSettings) {
        guard let pauseID = activePauseID else { return }
        if !next.pausedTimerReminderEnabled {
            reminderPollTask?.cancel()
            reminderPollTask = nil
            reminderTracker = nil
            if reminderDeliveredPauseID != pauseID {
                pausedReminderNotifications?.removePendingPausedReminder(pauseID: pauseID)
            }
            return
        }
        guard pausedReminderNotifications != nil, reminderNotifiedPauseID != pauseID else {
            reminderPollTask?.cancel()
            reminderPollTask = nil
            reminderTracker = nil
            return
        }
        let snapshot = timeSource.snapshot()
        let idle = inputIdleSource.secondsSinceLastInput()
        if previous.pausedTimerReminderEnabled, var tracker = reminderTracker {
            tracker.resetCountdown(
                now: snapshot.elapsedSeconds, idleSeconds: idle, configuration: reminderConfiguration,
                previouslyNotifiedPauseID: reminderNotifiedPauseID)
            reminderTracker = tracker
        } else {
            reminderTracker = PausedTimerReminderTracker(
                pauseID: pauseID, now: snapshot.elapsedSeconds, idleSeconds: idle,
                configuration: reminderConfiguration, notifiedBy: reminderNotifiedPauseID)
        }
        scheduleReminderPoll()
    }

    private func resumeFromPausedReminder(_ pauseID: String) {
        guard !stopped, alertSettings.pausedTimerReminderEnabled, status.stage == .paused,
            activePauseID == pauseID
        else { return }
        resume()
    }

    private func stage(for phase: TimerSessionPhase) -> SessionStage {
        switch phase {
        case .ready: .ready
        case .focus: .focus
        case .paused: .paused
        case .rest: .rest
        case .awaitingConfirmation: .awaitingConfirmation
        case .finished: .finished
        }
    }
}
