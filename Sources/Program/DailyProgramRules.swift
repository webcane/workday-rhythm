/// Доменные ограничения и начальные значения программы рабочего дня.
public struct DailyProgramRules: Equatable, Sendable {
    public struct SteppedRange: Equatable, Sendable {
        public let range: ClosedRange<Int>
        public let step: Int

        public init(range: ClosedRange<Int>, step: Int) {
            self.range = range
            self.step = step
        }

        public init?(minimum: Int, maximum: Int, step: Int, within bounds: ClosedRange<Int>) {
            guard minimum <= maximum else { return nil }
            self.init(range: minimum...maximum, step: step)
            guard isValid(within: bounds) else { return nil }
        }

        public func isValid(within bounds: ClosedRange<Int>) -> Bool {
            step > 0 && bounds.contains(range.lowerBound) && bounds.contains(range.upperBound)
                && (range.upperBound - range.lowerBound).isMultiple(of: step)
        }

        public func contains(_ value: Int) -> Bool {
            guard step > 0, range.contains(value) else { return false }
            let (distance, overflow) = value.subtractingReportingOverflow(range.lowerBound)
            return !overflow && distance.isMultiple(of: step)
        }
    }

    public static let startBounds = 0...1439
    public static let durationBounds = 1...1440

    public static let standard = DailyProgramRules(
        start: .init(range: 480...780, step: 30),
        focus: .init(range: 10...120, step: 5),
        rest: .init(range: 5...35, step: 5),
        restOverride: .init(range: 20...240, step: 5)
    )

    public let startMinutes: SteppedRange
    public let focusScale: SteppedRange
    public let restScale: SteppedRange
    public let restOverrideScale: SteppedRange
    public let allowedDayHours = [4, 6, 8, 10]
    public let maximumRestOverrides = 2
    public let initialStartMinutes = 540
    public let initialDayHours = 8
    public let initialFocusDurationMinutes = 40
    public let initialRestDurationMinutes = 20

    public var focusDurationMinutes: ClosedRange<Int> { focusScale.range }
    public var restDurationMinutes: ClosedRange<Int> { restScale.range }
    public var restOverrideDurationMinutes: ClosedRange<Int> { restOverrideScale.range }

    public init(start: SteppedRange, focus: SteppedRange, rest: SteppedRange, restOverride: SteppedRange) {
        startMinutes = start
        focusScale = focus
        restScale = rest
        restOverrideScale = restOverride
    }

    public var hasValidScales: Bool {
        startMinutes.isValid(within: Self.startBounds)
            && focusScale.isValid(within: Self.durationBounds)
            && restScale.isValid(within: Self.durationBounds)
            && restOverrideScale.isValid(within: Self.durationBounds)
    }

    public func scale(for kind: WorkdayIntervalKind) -> SteppedRange {
        switch kind {
        case .focus: focusScale
        case .rest: restScale
        }
    }

    func acceptsDuration(
        _ value: Int, in scale: SteppedRange, originalValue: Int?, originalScale: SteppedRange,
        permitsLegacyValues: Bool
    ) -> Bool {
        scale.contains(value)
            || (scale.range.contains(value)
                && (permitsLegacyValues || (value == originalValue && scale == originalScale)))
    }
}
