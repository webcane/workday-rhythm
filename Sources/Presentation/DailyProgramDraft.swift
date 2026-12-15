import SessionCoordinator

/// Только редактируемые значения эталонного интерфейса, без хранения и правил сессии.
struct DailyProgramDraft: Equatable {
    var startMinutes: Int
    var dayHours: Int
    var focusMinutes: Int
    var restMinutes: Int
    var longBreakMinutes = 60
    var longBreakAfter: Int? = 4
    var requiresBreakPosition = false
    var secondBreakMinutes: Int?
    var secondBreakAfter: Int?
    var requiresSecondBreakPosition = false
    private var editsSecondBreak = false

    init(rules: DailyProgramRulesSnapshot = SessionCoordinator.defaultDailyProgramRules) {
        startMinutes = rules.initialStartMinutes
        dayHours = rules.initialDayHours
        focusMinutes = rules.initialFocusDurationMinutes
        restMinutes = rules.initialRestDurationMinutes
    }

    init(settings: DailyProgramSettings) {
        startMinutes = settings.startMinutes
        dayHours = settings.dayHours
        focusMinutes = settings.focusMinutes
        restMinutes = settings.restMinutes
        longBreakMinutes = settings.longBreakMinutes
        longBreakAfter = settings.longBreakAfter
        secondBreakMinutes = settings.otherOverrides?.first?.durationMinutes
        secondBreakAfter = settings.otherOverrides?.first?.afterFocusNumber
        editsSecondBreak = settings.otherOverrides != nil
    }

    mutating func restoreDefaults() {
        let replacesSecondAssignment = editsSecondBreak
        self = DailyProgramDraft(settings: SessionCoordinator.defaultDailyProgramSettings)
        editsSecondBreak = replacesSecondAssignment
    }

    mutating func reconcileBreakSelection(with snapshot: LongBreakOptionsSnapshot) {
        guard snapshot.options.contains(where: { $0.isAvailable && $0.afterFocusNumber == longBreakAfter }) else {
            if longBreakAfter != nil { requiresBreakPosition = true }
            longBreakAfter = nil
            return
        }
    }

    mutating func reconcileSecondBreak(with snapshot: LongBreakOptionsSnapshot) {
        guard let number = secondBreakAfter,
            !snapshot.options.contains(where: { $0.isAvailable && $0.afterFocusNumber == number })
        else { return }
        requiresSecondBreakPosition = true
        secondBreakAfter = nil
    }

    mutating func selectBreak(after number: Int?, in snapshot: LongBreakOptionsSnapshot) {
        guard let number else {
            longBreakAfter = nil
            requiresBreakPosition = false
            return
        }
        guard snapshot.options.contains(where: { $0.isAvailable && $0.afterFocusNumber == number }) else { return }
        longBreakAfter = number
        requiresBreakPosition = false
    }

    mutating func selectSecondBreak(after number: Int?, in snapshot: LongBreakOptionsSnapshot) {
        if let number {
            guard snapshot.options.contains(where: { $0.isAvailable && $0.afterFocusNumber == number }) else { return }
        } else {
            secondBreakMinutes = nil
        }
        secondBreakAfter = number
        requiresSecondBreakPosition = false
    }

    var optionsRequest: LongBreakOptionsRequest {
        .init(
            startMinutes: startMinutes, dayHours: dayHours, focusMinutes: focusMinutes,
            restMinutes: restMinutes, durationMinutes: longBreakMinutes,
            otherOverrides: assignment(secondBreakAfter, secondBreakMinutes), afterFocusNumber: longBreakAfter)
    }

    var secondOptionsRequest: LongBreakOptionsRequest? {
        guard let secondBreakMinutes else { return nil }
        return .init(
            startMinutes: startMinutes, dayHours: dayHours, focusMinutes: focusMinutes,
            restMinutes: restMinutes, durationMinutes: secondBreakMinutes,
            otherOverrides: assignment(longBreakAfter, longBreakMinutes), afterFocusNumber: secondBreakAfter)
    }

    private func assignment(_ number: Int?, _ duration: Int?) -> [LongBreakOptionsRequest.AssignedRest] {
        guard let number, let duration else { return [] }
        return [.init(afterFocusNumber: number, durationMinutes: duration)]
    }

    var settings: DailyProgramSettings {
        .init(
            startMinutes: startMinutes,
            dayHours: dayHours,
            focusMinutes: focusMinutes,
            restMinutes: restMinutes,
            longBreakMinutes: longBreakMinutes,
            longBreakAfter: longBreakAfter,
            otherOverrides: editsSecondBreak ? assignment(secondBreakAfter, secondBreakMinutes) : nil
        )
    }

    func hasAllowedDayHours(in rules: DailyProgramRulesSnapshot) -> Bool {
        rules.allowedDayHours.contains(dayHours)
    }

    var hasAllowedDayHours: Bool {
        hasAllowedDayHours(in: SessionCoordinator.defaultDailyProgramRules)
    }

    static var allowedDayHours: [Int] {
        SessionCoordinator.defaultDailyProgramRules.allowedDayHours
    }

    func allowedDayHoursDescription(in rules: DailyProgramRulesSnapshot) -> String {
        let initialHours = rules.allowedDayHours.dropLast().map(String.init).joined(separator: ", ")
        guard let finalHours = rules.allowedDayHours.last else { return "" }
        return "\(initialHours) или \(finalHours)"
    }
}
