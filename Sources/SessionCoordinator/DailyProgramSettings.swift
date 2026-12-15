import Foundation
import Program

/// Редактируемые значения программы на границе между формой и координатором.
public struct DailyProgramSettings: Equatable, Sendable {
    public let startMinutes: Int
    public let dayHours: Int
    public let focusMinutes: Int
    public let restMinutes: Int
    public let longBreakMinutes: Int
    public let longBreakAfter: Int?
    public let otherOverrides: [LongBreakOptionsRequest.AssignedRest]?

    public init(
        startMinutes: Int,
        dayHours: Int,
        focusMinutes: Int,
        restMinutes: Int,
        longBreakMinutes: Int,
        longBreakAfter: Int?,
        otherOverrides: [LongBreakOptionsRequest.AssignedRest]? = nil
    ) {
        self.startMinutes = startMinutes
        self.dayHours = dayHours
        self.focusMinutes = focusMinutes
        self.restMinutes = restMinutes
        self.longBreakMinutes = longBreakMinutes
        self.longBreakAfter = longBreakAfter
        self.otherOverrides = otherOverrides
    }

    init(program: DailyProgram, unassignedBreakMinutes: Int? = nil) {
        startMinutes = program.startMinutes
        dayHours = program.dayHours
        focusMinutes = program.duration(for: .focus)
        restMinutes = program.duration(for: .rest)
        longBreakMinutes = program.restDurationOverrides.first?.durationMinutes ?? unassignedBreakMinutes ?? 60
        longBreakAfter = program.restDurationOverrides.first?.afterFocusNumber
        otherOverrides =
            program.restDurationOverrides.count > 1
            ? program.restDurationOverrides.dropFirst().map {
                .init(afterFocusNumber: $0.afterFocusNumber, durationMinutes: $0.durationMinutes)
            } : nil
    }

    public var planningWindow: (end: Int, focusLimit: Int, restLimit: Int)? {
        let rules = DailyProgramRules.standard
        let durations =
            (longBreakAfter == nil ? [] : [longBreakMinutes])
            + (otherOverrides ?? []).map(\.durationMinutes)
        guard DailyProgramRules.startBounds.contains(startMinutes), rules.allowedDayHours.contains(dayHours),
            DailyProgramRules.durationBounds.contains(focusMinutes),
            DailyProgramRules.durationBounds.contains(restMinutes),
            durations.count <= rules.maximumRestOverrides,
            durations.allSatisfy(DailyProgramRules.durationBounds.contains)
        else { return nil }
        let end = DailyProgram.planningEnd(
            start: startMinutes, dayHours: dayHours, rest: restMinutes, overrideDurations: durations)
        let focusLimit = min(end, DailyProgramRules.durationBounds.upperBound) - startMinutes
        let restLimit = DailyProgram.availableRestMinutes(
            start: startMinutes, dayHours: dayHours, focus: focusMinutes, overrideDurations: durations)
        return (end, focusLimit, restLimit)
    }

    func makeProgram(
        preserving original: DailyProgram,
        rules: DailyProgramRules? = nil,
        originalRules: DailyProgramRules = .standard
    ) throws -> DailyProgram {
        let overrides =
            otherOverrides?.map {
                RestDurationOverride(afterFocusNumber: $0.afterFocusNumber, durationMinutes: $0.durationMinutes)
            } ?? Array(original.restDurationOverrides.dropFirst())
        return try DailyProgram(
            startMinutes: startMinutes,
            dayHours: dayHours,
            defaults: [
                .init(kind: .focus, durationMinutes: focusMinutes),
                .init(kind: .rest, durationMinutes: restMinutes),
            ],
            restDurationOverrides: (longBreakAfter.map {
                [.init(afterFocusNumber: $0, durationMinutes: longBreakMinutes)]
            } ?? []) + overrides,
            rules: rules, preserving: original, originalRules: originalRules
        )
    }
}
