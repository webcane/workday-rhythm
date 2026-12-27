import SessionCoordinator
import SwiftUI

/// Эталон формы: значения, вычисленный конец и прикладные действия поступают извне.
struct DailyProgramView: View {
    @Binding var draft: DailyProgramDraft
    @State private var isBreakMenuFocused = false
    @State private var isSecondBreakMenuFocused = false
    let endTime: String
    let breakOptions: LongBreakOptionsSnapshot
    var secondBreakOptions: LongBreakOptionsSnapshot? = nil
    var rules = SessionCoordinator.defaultDailyProgramRules
    var morningNotifications: Binding<Bool>? = nil
    var reminderEnabled: Binding<Bool>? = nil
    var reminderThresholds: Binding<PausedTimerReminderDraft>? = nil
    var showsReminderThresholds = false
    var loginItem: LoginItemSettings? = nil
    var showsSignals = false
    var ranges: Binding<RangeSettingsDraft>? = nil
    var showsRanges = false
    var restoreReminderThresholds: (() -> Void)? = nil
    var scheduleError: String? = nil
    var validatesScheduleExternally = false
    var notice: String?
    var isSaving = false
    var isSaveAvailable = true
    var saveError: String?
    var restoreSchedule: (() -> Void)? = nil
    let save: () -> Void
    let cancel: () -> Void

    var body: some View {
        formContent
            .font(DesignTokens.Typography.body)
            .foregroundStyle(DesignTokens.Palette.textPrimary)
            .background(DesignTokens.Palette.surface)
    }

    var formContent: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                editorContent
                    .opacity(showsSignals || showsRanges ? 0 : 1)
                    .disabled(showsSignals || showsRanges)
                    .allowsHitTesting(!showsSignals && !showsRanges)
                    .accessibilityHidden(showsSignals || showsRanges)
                if let morningNotifications, let loginItem {
                    SignalSettingsView(
                        enabled: morningNotifications, loginItem: loginItem,
                        reminderEnabled: reminderEnabled, reminderThresholds: reminderThresholds,
                        showsReminderThresholds: showsReminderThresholds
                    )
                    .opacity(showsSignals ? 1 : 0)
                    .disabled(!showsSignals)
                    .allowsHitTesting(showsSignals)
                    .accessibilityHidden(!showsSignals)
                }
                if let ranges {
                    RangeSettingsView(draft: ranges)
                        .opacity(showsRanges ? 1 : 0)
                        .disabled(!showsRanges)
                        .allowsHitTesting(showsRanges)
                        .accessibilityHidden(!showsRanges)
                }
            }
            Divider()
            actionBar
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(DesignTokens.Palette.surface)
    }

    private var editorContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Space.small) {
                Text("Дневная программа").font(DesignTokens.Typography.windowTitle).fixedSize()
                if restoreSchedule == nil {
                    Text(notice ?? "Настройте ритм работы и отдыха на весь день.")
                        .font(DesignTokens.Typography.caption)
                        .lineLimit(1)
                        .help(notice ?? "Настройте ритм работы и отдыха на весь день.")
                        .foregroundStyle(DesignTokens.Palette.textSecondary)
                }
            }
            if validatesScheduleExternally {
                reservedError(scheduleError)
            }
            SettingsSection(title: "Рабочий день", symbol: "sun.max") {
                VStack(alignment: .leading, spacing: DesignTokens.Space.tiny) {
                    HorizontalRulerPicker(
                        title: "Начало дня", scale: .startTime(for: rules), value: $draft.startMinutes,
                        reservesErrorSpace: true)
                    HStack(spacing: DesignTokens.Space.small) {
                        Picker("Длительность дня", selection: $draft.dayHours) {
                            ForEach(rules.allowedDayHours, id: \.self) { hours in
                                Text("\(hours) ч").tag(hours)
                            }
                        }
                        .pickerStyle(.segmented)
                        .focusable()
                        .onMoveCommand { direction in
                            if let value = movedSelection(
                                from: draft.dayHours,
                                in: rules.allowedDayHours,
                                direction: direction)
                            {
                                draft.dayHours = value
                            }
                        }
                        Label("Конец дня: \(endTime)", systemImage: "sunset")
                            .font(DesignTokens.Typography.caption)
                            .foregroundStyle(DesignTokens.Palette.textSecondary)
                    }
                    reservedError(
                        draft.hasAllowedDayHours(in: rules)
                            ? nil
                            : "Выберите длительность дня: \(draft.allowedDayHoursDescription(in: rules)) часов.")

                }
            }
            SettingsSection(title: "Фокусирование", symbol: "scope") {
                durationRuler(
                    "Фокусирование", scale: .focus(for: rules),
                    limit: draft.settings.planningWindow?.focusLimit, value: $draft.focusMinutes)
            }
            SettingsSection(title: "Перерыв", symbol: "figure.flexibility") {
                durationRuler(
                    "Перерыв", scale: .rest(for: rules),
                    limit: draft.settings.planningWindow?.restLimit, value: $draft.restMinutes)
            }
            SettingsSection(title: "Отдых", symbol: "cup.and.saucer") {
                VStack(alignment: .leading, spacing: DesignTokens.Space.tiny) {
                    breakRuler("Длительность отдыха", request: draft.optionsRequest, value: $draft.longBreakMinutes)
                    HStack(spacing: DesignTokens.Space.small) {
                        Text("Начало отдыха")
                        LongBreakMenuButton(
                            title: breakMenuTitle, accessibilityName: "Начало отдыха",
                            options: breakOptions.options,
                            select: { selectBreak(after: $0) },
                            onFocusChange: { isBreakMenuFocused = $0 })
                        if draft.longBreakAfter != nil || draft.requiresBreakPosition {
                            Button("Удалить отдых") { draft.selectBreak(after: nil, in: breakOptions) }
                        }
                    }
                    let message =
                        validatesScheduleExternally && draft.longBreakAfter == nil && !draft.requiresBreakPosition
                        ? nil : breakErrorMessage
                    reservedError(message)
                    if let secondBreakOptions, let request = draft.secondOptionsRequest,
                        let duration = draft.secondBreakMinutes
                    {
                        breakRuler(
                            "Длительность второго отдыха", request: request,
                            value: Binding(
                                get: { draft.secondBreakMinutes ?? duration },
                                set: { draft.secondBreakMinutes = $0 }))
                        HStack(spacing: DesignTokens.Space.small) {
                            Text("Начало второго отдыха")
                            LongBreakMenuButton(
                                title: secondBreakOptions.options.first {
                                    $0.isAvailable && $0.afterFocusNumber == draft.secondBreakAfter
                                }?.timeLabel ?? "Выберите время",
                                accessibilityName: "Начало второго отдыха",
                                options: secondBreakOptions.options,
                                select: { draft.selectSecondBreak(after: $0, in: secondBreakOptions) },
                                onFocusChange: { isSecondBreakMenuFocused = $0 })
                            Button("Удалить второй отдых") {
                                draft.selectSecondBreak(after: nil, in: secondBreakOptions)
                            }
                        }
                    }
                }
            }
        }
        .padding(DesignTokens.Space.small)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func breakRuler(_ title: String, request: LongBreakOptionsRequest, value: Binding<Int>) -> some View {
        let scale = RulerScale.longBreak(for: rules)
        let available = request.durationLimits.flatMap { scale.limited(from: $0.lowerBound, to: $0.upperBound) }
        return HorizontalRulerPicker(title: title, scale: available ?? scale, value: value, reservesErrorSpace: true)
            .disabled(available == nil)
    }

    private func durationRuler(_ title: String, scale: RulerScale, limit: Int?, value: Binding<Int>) -> some View {
        let available = limit.map { scale.limited(to: $0) } ?? scale
        return HorizontalRulerPicker(title: title, scale: available ?? scale, value: value, reservesErrorSpace: true)
            .disabled(available == nil)
    }

    private var actionBar: some View {
        HStack(spacing: DesignTokens.Space.small) {
            if showsRanges, let ranges {
                DesignButton(title: "Восстановить диапазоны по умолчанию") {
                    ranges.wrappedValue = RangeSettingsDraft(rules: SessionCoordinator.defaultDailyProgramRules)
                    restoreReminderThresholds?()
                }
            } else if !showsSignals, let restoreSchedule {
                DesignButton(title: "Восстановить расписание по умолчанию", action: restoreSchedule)
            }
            reservedError(rangeScheduleMessage ?? saveError)
                .frame(maxWidth: .infinity, alignment: .trailing)
            DesignButton(title: "Отменить", action: cancel)
                .disabled(isSaving)
            DesignButton(
                title: "Сохранить изменения", role: .primary,
                isLoading: isSaving,
                keyboardShortcut: isScheduleMenuFocused ? nil : .defaultAction, action: save
            )
            .disabled(!isSaveEnabled)
        }
        .padding(DesignTokens.Space.small)
    }

    private var isScheduleMenuFocused: Bool {
        !showsSignals && !showsRanges && (isBreakMenuFocused || isSecondBreakMenuFocused)
    }

    private var hasInvalidValues: Bool {
        !RulerScale.startTime(for: rules).contains(draft.startMinutes)
            || !RulerScale.focus(for: rules).contains(draft.focusMinutes)
            || !RulerScale.rest(for: rules).contains(draft.restMinutes)
            || !RulerScale.longBreak(for: rules).contains(draft.longBreakMinutes)
            || !draft.hasAllowedDayHours(in: rules)
            || selectedBreakNumber == nil
    }

    private var workNumbers: [Int] {
        breakOptions.options.filter(\.isAvailable).map(\.afterFocusNumber)
    }

    var selectedBreakNumber: Int? {
        guard let number = draft.longBreakAfter, workNumbers.contains(number) else { return nil }
        return number
    }

    var breakMenuTitle: String {
        breakOptions.options.first {
            $0.isAvailable && $0.afterFocusNumber == draft.longBreakAfter
        }?.timeLabel ?? "Выберите время"
    }

    var breakErrorMessage: String? {
        if let message = breakOptions.errorMessage { return message }
        if workNumbers.isEmpty { return "До конца дня не помещаются отдых и следующее фокусирование." }
        if selectedBreakNumber == nil { return "Выберите допустимое время начала отдыха." }
        return nil
    }

    func selectBreak(after number: Int) {
        draft.selectBreak(after: number, in: breakOptions)
    }

    var rangeScheduleMessage: String? {
        showsRanges && scheduleError != nil ? "Исправь расписание" : nil
    }

    var isSaveEnabled: Bool {
        !isSaving && isSaveAvailable && (validatesScheduleExternally ? scheduleError == nil : !hasInvalidValues)
    }

    private func reservedError(_ message: String?) -> some View {
        Label(message ?? " ", systemImage: "exclamationmark.circle")
            .font(DesignTokens.Typography.caption)
            .foregroundStyle(DesignTokens.Palette.danger)
            .lineLimit(1, reservesSpace: true)
            .opacity(message == nil ? 0 : 1)
            .accessibilityHidden(message == nil)
            .help(message ?? "")
    }

    private func movedSelection(
        from currentValue: Int,
        in values: [Int],
        direction: MoveCommandDirection
    ) -> Int? {
        guard !values.isEmpty else { return nil }
        let offset: Int
        switch direction {
        case .left, .down: offset = -1
        case .right, .up: offset = 1
        default: return nil
        }
        guard let currentIndex = values.firstIndex(of: currentValue) else {
            return offset > 0 ? values.first : values.last
        }
        return values[min(max(currentIndex + offset, values.startIndex), values.index(before: values.endIndex))]
    }
}

struct DailyProgramViewPreviews: PreviewProvider {
    static var previews: some View {
        Group {
            DailyProgramView(
                draft: .constant(.init()), endTime: "18:00",
                breakOptions: SessionCoordinator.longBreakOptions(for: DailyProgramDraft().optionsRequest), save: {},
                cancel: {}
            )
            .frame(width: 720, height: 850).preferredColorScheme(.light)
            DailyProgramView(
                draft: .constant(.init()), endTime: "18:00",
                breakOptions: SessionCoordinator.longBreakOptions(for: DailyProgramDraft().optionsRequest), save: {},
                cancel: {}
            )
            .frame(width: 720, height: 850).preferredColorScheme(.dark)
            DailyProgramView(
                draft: .constant(.init()), endTime: "18:00",
                breakOptions: SessionCoordinator.longBreakOptions(for: DailyProgramDraft().optionsRequest), save: {},
                cancel: {}
            )
            .frame(width: 480, height: 1000)
        }
    }
}
