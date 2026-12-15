import Program

/// Независимый от доменного target снимок ограничений для формы программы.
public struct DailyProgramRulesSnapshot: Equatable, Sendable {
    public struct SteppedRange: Equatable, Sendable {
        public let range: ClosedRange<Int>
        public let step: Int

        public init(range: ClosedRange<Int>, step: Int) {
            self.range = range
            self.step = step
        }
    }

    public let focusScale: SteppedRange
    public let restScale: SteppedRange
    public let restOverrideScale: SteppedRange

    public static func validatedScale(minimum: Int, maximum: Int, step: Int, isStart: Bool) -> SteppedRange? {
        guard
            let scale = DailyProgramRules.SteppedRange(
                minimum: minimum, maximum: maximum, step: step,
                within: isStart ? DailyProgramRules.startBounds : DailyProgramRules.durationBounds)
        else { return nil }
        return .init(range: scale.range, step: scale.step)
    }

    public init(start: SteppedRange, focus: SteppedRange, rest: SteppedRange, restOverride: SteppedRange) {
        self.init(
            DailyProgramRules(
                start: .init(range: start.range, step: start.step),
                focus: .init(range: focus.range, step: focus.step),
                rest: .init(range: rest.range, step: rest.step),
                restOverride: .init(range: restOverride.range, step: restOverride.step)))
    }

    var programRules: DailyProgramRules {
        .init(
            start: .init(range: startMinutes.range, step: startMinutes.step),
            focus: .init(range: focusScale.range, step: focusScale.step),
            rest: .init(range: restScale.range, step: restScale.step),
            restOverride: .init(range: restOverrideScale.range, step: restOverrideScale.step))
    }

    public let startMinutes: SteppedRange
    public let allowedDayHours: [Int]
    public let focusDurationMinutes: ClosedRange<Int>
    public let restDurationMinutes: ClosedRange<Int>
    public let restOverrideDurationMinutes: ClosedRange<Int>
    public let maximumRestOverrides: Int
    public let initialStartMinutes: Int
    public let initialDayHours: Int
    public let initialFocusDurationMinutes: Int
    public let initialRestDurationMinutes: Int

    public init(_ rules: DailyProgramRules) {
        focusScale = .init(range: rules.focusScale.range, step: rules.focusScale.step)
        restScale = .init(range: rules.restScale.range, step: rules.restScale.step)
        restOverrideScale = .init(range: rules.restOverrideScale.range, step: rules.restOverrideScale.step)
        startMinutes = .init(range: rules.startMinutes.range, step: rules.startMinutes.step)
        allowedDayHours = rules.allowedDayHours
        focusDurationMinutes = rules.focusDurationMinutes
        restDurationMinutes = rules.restDurationMinutes
        restOverrideDurationMinutes = rules.restOverrideDurationMinutes
        maximumRestOverrides = rules.maximumRestOverrides
        initialStartMinutes = rules.initialStartMinutes
        initialDayHours = rules.initialDayHours
        initialFocusDurationMinutes = rules.initialFocusDurationMinutes
        initialRestDurationMinutes = rules.initialRestDurationMinutes
    }
}
