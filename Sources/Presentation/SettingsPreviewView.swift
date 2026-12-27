import AppKit
import SessionCoordinator
import SwiftUI

/// Редактируемая панель параметров рабочего дня.
struct SettingsPreviewView: View {
    @StateObject private var loginItem = LoginItemSettings()
    @State private var draft: DailyProgramDraft
    @State private var ranges: RangeSettingsDraft
    @State private var morningNotifications: Bool
    @State private var pausedTimerReminderEnabled: Bool
    @State private var reminderThresholds: PausedTimerReminderDraft
    @ObservedObject private var selection: SettingsPanelSelection
    @State private var confirmsClosing = false
    @State private var saveError: String?
    private let coordinator: SessionCoordinator
    private let close: () -> Void
    private let log: (String) -> Void

    init(
        coordinator: SessionCoordinator,
        selection: SettingsPanelSelection = SettingsPanelSelection(),
        close: @escaping () -> Void,
        log: @escaping (String) -> Void = { print($0) }
    ) {
        self.coordinator = coordinator
        self.close = close
        self.selection = selection
        let alerts = coordinator.alertSettings
        _ranges = State(initialValue: RangeSettingsDraft(rules: coordinator.dailyProgramRules))
        _morningNotifications = State(initialValue: alerts.morningNotificationsEnabled)
        _pausedTimerReminderEnabled = State(initialValue: alerts.pausedTimerReminderEnabled)
        _reminderThresholds = State(initialValue: PausedTimerReminderDraft(alertSettings: alerts))
        self.log = log
        _draft = State(initialValue: DailyProgramDraft(settings: coordinator.programSettings))
    }

    var body: some View {
        let options = coordinator.projectLongBreakOptions(draft.optionsRequest, rules: ranges.rules)
        let secondOptions = draft.secondOptionsRequest.map {
            coordinator.projectLongBreakOptions($0, rules: ranges.rules)
        }
        let form = DailyProgramView(
            draft: $draft, endTime: endTime,
            breakOptions: options,
            secondBreakOptions: secondOptions,
            rules: ranges.rules,
            morningNotifications: $morningNotifications,
            reminderEnabled: $pausedTimerReminderEnabled, reminderThresholds: $reminderThresholds,
            showsReminderThresholds: selection.showsReminderThresholds, loginItem: loginItem,
            showsSignals: selection.panel == .signals,
            ranges: $ranges, showsRanges: selection.panel == .ranges,
            restoreReminderThresholds: { reminderThresholds.restoreDefaults() },
            scheduleError: scheduleError, validatesScheduleExternally: true,
            isSaveAvailable: !ranges.hasErrors && !reminderThresholds.hasErrors,
            saveError: saveError,
            restoreSchedule: { draft.restoreDefaults() },
            save: saveDraft,
            cancel: discardDraft
        )
        return
            form
            .onExitCommand {
                if hasUnsavedChanges {
                    confirmsClosing = true
                } else {
                    discardDraft()
                }
            }
            .sheet(isPresented: $confirmsClosing) {
                SettingsCloseConfirmation(
                    canSave: form.isSaveEnabled,
                    keepEditing: { confirmsClosing = false },
                    save: {
                        confirmsClosing = false
                        saveDraft()
                    }
                )
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                loginItem.refresh()
            }
            .onAppear {
                loginItem.refresh()
                reconcileBreaks(first: options, second: secondOptions)
            }
            .onChange(of: options) { snapshot in
                reconcileBreaks(first: snapshot, second: secondOptions)
            }
            .onChange(of: secondOptions) { snapshot in
                reconcileBreaks(first: options, second: snapshot)
            }
            .onChange(of: draft.startMinutes) { value in
                logChange("Начало дня", value: formattedTime(value))
            }
            .onChange(of: draft.dayHours) { value in
                logChange("Длительность дня", value: "\(value) ч")
            }
            .onChange(of: draft.focusMinutes) { value in
                logChange("Фокусирование", value: "\(value) мин")
            }
            .onChange(of: draft.restMinutes) { value in
                logChange("Перерыв", value: "\(value) мин")
            }
            .onChange(of: draft.longBreakMinutes) { value in
                logChange("Отдых", value: "\(value) мин")
            }
            .onChange(of: draft.longBreakAfter) { value in
                let description = value.map { "после фокусирования №\($0)" } ?? "не выбран"
                logChange("Начало длинного перерыва", value: description)
            }
    }

    private var hasUnsavedChanges: Bool {
        hasDraftChanges(
            program: draft.settings, ranges: ranges, morningNotifications: morningNotifications,
            reminderEnabled: pausedTimerReminderEnabled, reminderThresholds: reminderThresholds)
    }

    func hasDraftChanges(
        program: DailyProgramSettings, ranges: RangeSettingsDraft, morningNotifications: Bool,
        reminderEnabled: Bool, reminderThresholds: PausedTimerReminderDraft
    ) -> Bool {
        let alerts = coordinator.alertSettings
        return program != coordinator.programSettings
            || ranges != RangeSettingsDraft(rules: coordinator.dailyProgramRules)
            || morningNotifications != alerts.morningNotificationsEnabled
            || reminderEnabled != alerts.pausedTimerReminderEnabled
            || !reminderThresholds.matches(alerts)
    }

    private func saveDraft() {
        guard !ranges.hasErrors, scheduleError == nil, !reminderThresholds.hasErrors else { return }
        saveError = save(
            draft.settings, morningNotifications: morningNotifications,
            pausedTimerReminderEnabled: pausedTimerReminderEnabled, reminderThresholds: reminderThresholds,
            rules: ranges.rules)
    }

    private func discardDraft() {
        ranges = RangeSettingsDraft(rules: coordinator.dailyProgramRules)
        draft = DailyProgramDraft(settings: coordinator.programSettings)
        let alerts = coordinator.alertSettings
        morningNotifications = alerts.morningNotificationsEnabled
        pausedTimerReminderEnabled = alerts.pausedTimerReminderEnabled
        reminderThresholds = PausedTimerReminderDraft(alertSettings: alerts)
        saveError = nil
        cancelEditing()
    }

    private var endTime: String {
        guard let end = draft.settings.planningWindow?.end, end > draft.startMinutes else { return "—" }
        return formattedTime(min(end, 1440))
    }

    private func reconcileBreaks(first: LongBreakOptionsSnapshot, second: LongBreakOptionsSnapshot?) {
        if first.errorMessage == nil { draft.reconcileBreakSelection(with: first) }
        if let second, second.errorMessage == nil { draft.reconcileSecondBreak(with: second) }
    }

    private var scheduleError: String? {
        if draft.requiresBreakPosition {
            return "Выберите допустимое начало отдыха или удалите отдых."
        }
        if draft.requiresSecondBreakPosition {
            return "Выберите допустимое начало второго отдыха или удалите второй отдых."
        }
        return coordinator.scheduleError(for: draft.settings, rules: ranges.rules)
    }

    func save(
        _ settings: DailyProgramSettings, morningNotifications: Bool? = nil,
        pausedTimerReminderEnabled: Bool? = nil, reminderThresholds: PausedTimerReminderDraft? = nil,
        rules: DailyProgramRulesSnapshot? = nil
    ) -> String? {
        var alerts = coordinator.alertSettings
        alerts.morningNotificationsEnabled = morningNotifications ?? self.morningNotifications
        alerts.pausedTimerReminderEnabled = pausedTimerReminderEnabled ?? self.pausedTimerReminderEnabled
        guard
            let updatedAlerts = (reminderThresholds ?? self.reminderThresholds).applying(to: alerts)
        else {
            return "Проверьте пороги напоминания."
        }
        do {
            try coordinator.saveSettings(
                settings, rules: rules ?? coordinator.dailyProgramRules, alerts: updatedAlerts)
            log("[Настройки] Сохранено: \(programDescription(settings))")
            close()
            return nil
        } catch {
            return "Не удалось сохранить программу. Проверьте значения полей."
        }
    }

    func cancelEditing() {
        log("[Настройки] Изменения отменены")
        close()
    }

    func logChange(_ name: String, value: String) {
        log("[Настройки] \(name): \(value)")
    }

    private func formattedTime(_ minutes: Int) -> String {
        String(format: "%02d:%02d", (minutes / 60) % 24, minutes % 60)
    }

    private func programDescription(_ settings: DailyProgramSettings) -> String {
        let longBreak =
            settings.longBreakAfter.map {
                "\(settings.longBreakMinutes) мин после фокусирования №\($0)"
            } ?? "не задан"
        return "начало \(formattedTime(settings.startMinutes)), день \(settings.dayHours) ч, "
            + "фокусирование \(settings.focusMinutes) мин, отдых \(settings.restMinutes) мин, "
            + "длинный перерыв \(longBreak)"
    }
}
