import Program

/// Редактируемые параметры формы, не связанные с хранением или активной сессией.
public struct LongBreakOptionsRequest: Equatable {
    public struct AssignedRest: Equatable, Sendable {
        public let afterFocusNumber: Int
        public let durationMinutes: Int

        public init(afterFocusNumber: Int, durationMinutes: Int) {
            self.afterFocusNumber = afterFocusNumber
            self.durationMinutes = durationMinutes
        }
    }

    public let afterFocusNumber: Int?
    public let otherOverrides: [AssignedRest]
    public let startMinutes: Int
    public let dayHours: Int
    public let focusMinutes: Int
    public let restMinutes: Int
    public let durationMinutes: Int

    public var durationLimits: ClosedRange<Int>? {
        LongBreakProjection.durationLimits(
            start: startMinutes, dayHours: dayHours, focus: focusMinutes, rest: restMinutes,
            others: otherOverrides.map {
                .init(afterFocusNumber: $0.afterFocusNumber, durationMinutes: $0.durationMinutes)
            })
    }

    public init(
        startMinutes: Int, dayHours: Int, focusMinutes: Int, restMinutes: Int, durationMinutes: Int,
        otherOverrides: [AssignedRest] = [], afterFocusNumber: Int? = nil
    ) {
        self.startMinutes = startMinutes
        self.dayHours = dayHours
        self.focusMinutes = focusMinutes
        self.restMinutes = restMinutes
        self.durationMinutes = durationMinutes
        self.otherOverrides = otherOverrides
        self.afterFocusNumber = afterFocusNumber
    }
}
