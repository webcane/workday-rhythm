/// Чистая проекция черновика в номинальные позиции редактируемого отдыха.
public struct LongBreakProjection {
    public struct Input {
        public let startMinutes: Int
        public let dayHours: Int
        public let defaults: [WorkdayDefaults]
        public let durationMinutes: Int
        public let afterFocusNumber: Int?
        public let otherOverrides: [RestDurationOverride]

        public init(
            startMinutes: Int, dayHours: Int, defaults: [WorkdayDefaults],
            durationMinutes: Int, otherOverrides: [RestDurationOverride] = [], afterFocusNumber: Int? = nil
        ) {
            self.startMinutes = startMinutes
            self.dayHours = dayHours
            self.defaults = defaults
            self.durationMinutes = durationMinutes
            self.otherOverrides = otherOverrides
            self.afterFocusNumber = afterFocusNumber
        }
    }

    package static func durationLimits(
        start: Int, dayHours: Int, focus: Int, rest: Int, others: [RestDurationOverride]
    ) -> ClosedRange<Int>? {
        let bounds = DailyProgramRules.durationBounds
        let midnight = bounds.upperBound
        guard DailyProgramRules.startBounds.contains(start),
            DailyProgramRules.standard.allowedDayHours.contains(dayHours),
            bounds.contains(focus), bounds.contains(rest),
            others.count < DailyProgramRules.standard.maximumRestOverrides,
            others.allSatisfy({ bounds.contains($0.durationMinutes) }),
            start + focus + rest <= midnight
        else { return nil }
        let earliest =
            start + focus
            + (others.first { $0.afterFocusNumber == 1 }.map {
                $0.durationMinutes + focus
            } ?? 0)
        let endWithoutDuration = DailyProgram.planningEnd(
            start: start, dayHours: dayHours, rest: rest, overrideDurations: [0] + others.map(\.durationMinutes))
        guard earliest + focus <= endWithoutDuration else { return nil }
        let minimum = max(bounds.lowerBound, start + focus + rest - endWithoutDuration)
        let maximum = midnight - earliest - focus
        guard minimum <= maximum else { return nil }
        return minimum...maximum
    }

    public struct Option: Equatable {
        public let afterFocusNumber: Int
        public let startMinutes: Int
        public let isAvailable: Bool
    }

    public enum ValidationError: Error {
        case invalidParameters
    }

    public static func options(
        for input: Input, rules configuredRules: DailyProgramRules? = nil,
        preserving original: DailyProgram? = nil, originalRules: DailyProgramRules = .standard
    ) throws -> [Option] {
        let rules = configuredRules ?? .standard
        func accepts(
            _ value: Int, in scale: DailyProgramRules.SteppedRange,
            previous: Int?, oldScale: DailyProgramRules.SteppedRange
        ) -> Bool {
            rules.acceptsDuration(
                value, in: scale, originalValue: previous, originalScale: oldScale,
                permitsLegacyValues: configuredRules == nil)
        }
        func acceptsOverride(_ value: Int, after number: Int?) -> Bool {
            accepts(
                value, in: rules.restOverrideScale,
                previous: original?.restDurationOverrides.first { $0.afterFocusNumber == number }?.durationMinutes,
                oldScale: originalRules.restOverrideScale)
        }
        guard rules.hasValidScales, rules.startMinutes.contains(input.startMinutes),
            rules.allowedDayHours.contains(input.dayHours),
            acceptsOverride(input.durationMinutes, after: input.afterFocusNumber),
            input.otherOverrides.count < rules.maximumRestOverrides,
            input.defaults.count == WorkdayIntervalKind.allCases.count
        else { throw ValidationError.invalidParameters }
        var durations: [WorkdayIntervalKind: Int] = [:]
        for setting in input.defaults {
            guard durations.updateValue(setting.durationMinutes, forKey: setting.kind) == nil else {
                throw ValidationError.invalidParameters
            }
        }
        guard let focus = durations[.focus],
            accepts(
                focus, in: rules.focusScale, previous: original?.duration(for: .focus),
                oldScale: originalRules.focusScale),
            let rest = durations[.rest],
            accepts(
                rest, in: rules.restScale, previous: original?.duration(for: .rest), oldScale: originalRules.restScale)
        else { throw ValidationError.invalidParameters }
        for override in input.otherOverrides {
            guard override.afterFocusNumber > 0,
                acceptsOverride(override.durationMinutes, after: override.afterFocusNumber)
            else {
                throw ValidationError.invalidParameters
            }
        }
        let end = DailyProgram.planningEnd(
            start: input.startMinutes, dayHours: input.dayHours, rest: rest,
            overrideDurations: [input.durationMinutes] + input.otherOverrides.map(\.durationMinutes))
        let limit = min(end, DailyProgramRules.durationBounds.upperBound)
        guard limit > input.startMinutes, input.startMinutes + focus + rest <= limit else {
            throw ValidationError.invalidParameters
        }
        var time = input.startMinutes
        var number = 1
        var options: [Option] = []
        // Позиции за границей дня не входят в меню.
        while time + focus < limit {
            let breakStart = time + focus
            let assigned = input.otherOverrides.first { $0.afterFocusNumber == number }
            options.append(
                Option(
                    afterFocusNumber: number, startMinutes: breakStart,
                    isAvailable: assigned == nil && breakStart + input.durationMinutes + focus <= limit))
            time = breakStart + (assigned?.durationMinutes ?? rest)
            number += 1
        }
        return options
    }
}
