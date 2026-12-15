import Foundation

/// Проверенные настройки одного рабочего дня.
public struct DailyProgram: Codable, Equatable, Sendable {
    public enum ValidationError: Error, Equatable {
        case invalidScales
        case invalidEnd
        case focusDoesNotFit
        case restDoesNotFit
        case unavailableRestOverride(Int)
        case invalidStartMinutes
        case invalidDayHours
        case missingDefault(WorkdayIntervalKind)
        case duplicateDefault(WorkdayIntervalKind)
        case invalidDuration(WorkdayIntervalKind)
        case tooManyRestOverrides
        case invalidRestOverride
        case duplicateRestOverride(Int)
    }

    public static let initial = DailyProgram(
        validatedStartMinutes: DailyProgramRules.standard.initialStartMinutes,
        dayHours: DailyProgramRules.standard.initialDayHours,
        defaults: [
            WorkdayDefaults(kind: .focus, durationMinutes: DailyProgramRules.standard.initialFocusDurationMinutes),
            WorkdayDefaults(kind: .rest, durationMinutes: DailyProgramRules.standard.initialRestDurationMinutes),
        ],
        restDurationOverrides: []
    )

    public let startMinutes: Int
    public let dayHours: Int
    public let defaults: [WorkdayDefaults]
    public let restDurationOverrides: [RestDurationOverride]

    public init(
        startMinutes: Int,
        dayHours: Int,
        defaults: [WorkdayDefaults],
        restDurationOverrides: [RestDurationOverride] = [],
        rules configuredRules: DailyProgramRules? = nil,
        preserving original: DailyProgram? = nil,
        originalRules: DailyProgramRules = .standard
    ) throws {
        let rules = configuredRules ?? .standard
        guard rules.hasValidScales else { throw ValidationError.invalidScales }

        guard rules.startMinutes.contains(startMinutes) else {
            throw ValidationError.invalidStartMinutes
        }
        guard rules.allowedDayHours.contains(dayHours) else {
            throw ValidationError.invalidDayHours
        }
        guard restDurationOverrides.count <= rules.maximumRestOverrides else {
            throw ValidationError.tooManyRestOverrides
        }

        var durations: [WorkdayIntervalKind: Int] = [:]
        for setting in defaults {
            guard durations.updateValue(setting.durationMinutes, forKey: setting.kind) == nil else {
                throw ValidationError.duplicateDefault(setting.kind)
            }
        }
        for kind in WorkdayIntervalKind.allCases where durations[kind] == nil {
            throw ValidationError.missingDefault(kind)
        }
        guard let focusDuration = durations[.focus],
            rules.acceptsDuration(
                focusDuration, in: rules.focusScale, originalValue: original?.duration(for: .focus),
                originalScale: originalRules.focusScale, permitsLegacyValues: configuredRules == nil)
        else {
            throw ValidationError.invalidDuration(.focus)
        }
        guard let restDuration = durations[.rest],
            rules.acceptsDuration(
                restDuration, in: rules.restScale, originalValue: original?.duration(for: .rest),
                originalScale: originalRules.restScale, permitsLegacyValues: configuredRules == nil)
        else {
            throw ValidationError.invalidDuration(.rest)
        }

        var assignedFocusNumbers = Set<Int>()
        for restOverride in restDurationOverrides {
            guard restOverride.afterFocusNumber > 0,
                rules.acceptsDuration(
                    restOverride.durationMinutes, in: rules.restOverrideScale,
                    originalValue: original?.restDurationOverrides.first {
                        $0.afterFocusNumber == restOverride.afterFocusNumber
                    }?.durationMinutes, originalScale: originalRules.restOverrideScale,
                    permitsLegacyValues: configuredRules == nil)
            else {
                throw ValidationError.invalidRestOverride
            }
            guard assignedFocusNumbers.insert(restOverride.afterFocusNumber).inserted else {
                throw ValidationError.duplicateRestOverride(restOverride.afterFocusNumber)
            }
        }

        self.init(
            validatedStartMinutes: startMinutes,
            dayHours: dayHours,
            defaults: defaults,
            restDurationOverrides: restDurationOverrides
        )
        if configuredRules != nil {
            let limit = min(endMinutes, DailyProgramRules.durationBounds.upperBound)
            guard limit > startMinutes else { throw ValidationError.invalidEnd }
            guard startMinutes + focusDuration <= limit else { throw ValidationError.focusDoesNotFit }
            guard startMinutes + focusDuration + restDuration <= limit else {
                throw ValidationError.restDoesNotFit
            }
            for assigned in restDurationOverrides {
                let options = try LongBreakProjection.options(
                    for: .init(
                        startMinutes: startMinutes, dayHours: dayHours, defaults: defaults,
                        durationMinutes: assigned.durationMinutes,
                        otherOverrides: restDurationOverrides.filter { $0 != assigned },
                        afterFocusNumber: assigned.afterFocusNumber),
                    rules: rules, preserving: original, originalRules: originalRules)
                guard options.contains(where: { $0.afterFocusNumber == assigned.afterFocusNumber && $0.isAvailable })
                else { throw ValidationError.unavailableRestOverride(assigned.afterFocusNumber) }
            }
        }
    }

    public func duration(for kind: WorkdayIntervalKind) -> Int {
        defaults.first { $0.kind == kind }?.durationMinutes ?? 0
    }

    public func restDuration(afterFocusNumber number: Int) -> Int {
        restDurationOverrides.first { $0.afterFocusNumber == number }?.durationMinutes
            ?? duration(for: .rest)
    }

    public var endMinutes: Int {
        Self.planningEnd(
            start: startMinutes, dayHours: dayHours, rest: duration(for: .rest),
            overrideDurations: restDurationOverrides.map(\.durationMinutes))
    }

    package static func planningEnd(start: Int, dayHours: Int, rest: Int, overrideDurations: [Int]) -> Int {
        start + dayHours * 60 + overrideDurations.reduce(0) { $0 + $1 - rest }
    }

    package static func availableRestMinutes(
        start: Int, dayHours: Int, focus: Int, overrideDurations: [Int]
    ) -> Int {
        let adjustedMinutes = dayHours * 60 + overrideDurations.reduce(0, +) - focus
        return min(adjustedMinutes / (overrideDurations.count + 1), 1440 - start - focus)
    }

    private init(
        validatedStartMinutes startMinutes: Int,
        dayHours: Int,
        defaults: [WorkdayDefaults],
        restDurationOverrides: [RestDurationOverride]
    ) {
        self.startMinutes = startMinutes
        self.dayHours = dayHours
        self.defaults = defaults
        self.restDurationOverrides = restDurationOverrides
    }

    private enum CodingKeys: String, CodingKey {
        case startMinutes
        case dayHours
        case defaults
        case restDurationOverrides
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            startMinutes: container.decode(Int.self, forKey: .startMinutes),
            dayHours: container.decode(Int.self, forKey: .dayHours),
            defaults: container.decode([WorkdayDefaults].self, forKey: .defaults),
            restDurationOverrides: container.decode([RestDurationOverride].self, forKey: .restDurationOverrides)
        )
    }
}
