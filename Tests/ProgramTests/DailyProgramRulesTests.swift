import XCTest

@testable import Program

final class DailyProgramRulesTests: XCTestCase {
    func testStandardRulesDescribeProgramBoundariesAndDefaults() {
        let rules = DailyProgramRules.standard

        XCTAssertTrue(rules.startMinutes.contains(480))
        XCTAssertTrue(rules.startMinutes.contains(780))
        XCTAssertFalse(rules.startMinutes.contains(495))
        XCTAssertEqual(rules.allowedDayHours, [4, 6, 8, 10])
        XCTAssertEqual(rules.focusDurationMinutes, 10...120)
        XCTAssertEqual(rules.restDurationMinutes, 5...35)
        XCTAssertEqual(rules.restOverrideDurationMinutes, 20...240)
        XCTAssertEqual(rules.maximumRestOverrides, 2)
        XCTAssertEqual(rules.initialFocusDurationMinutes, 40)
        XCTAssertEqual(rules.initialRestDurationMinutes, 20)
    }

    func testDailyProgramUsesStandardRulesForValidation() {
        let rules = DailyProgramRules.standard

        XCTAssertNoThrow(
            try DailyProgram(
                startMinutes: rules.startMinutes.range.lowerBound,
                dayHours: rules.allowedDayHours[0],
                defaults: [
                    .init(kind: .focus, durationMinutes: rules.focusDurationMinutes.lowerBound),
                    .init(kind: .rest, durationMinutes: rules.restDurationMinutes.lowerBound),
                ],
                restDurationOverrides: [
                    .init(afterFocusNumber: 1, durationMinutes: rules.restOverrideDurationMinutes.lowerBound),
                    .init(afterFocusNumber: 2, durationMinutes: rules.restOverrideDurationMinutes.upperBound),
                ]
            ))
    }

    func testConfigurableScaleBoundaries() {
        typealias Scale = DailyProgramRules.SteppedRange
        XCTAssertTrue(Scale(range: 0...1439, step: 1).isValid(within: DailyProgramRules.startBounds))
        XCTAssertFalse(Scale(range: 0...1440, step: 1).isValid(within: DailyProgramRules.startBounds))
        for range in [1...1440, 7...7] {
            XCTAssertTrue(Scale(range: range, step: 1).isValid(within: DailyProgramRules.durationBounds))
        }
        for range in [0...1, 1...1441] {
            XCTAssertFalse(Scale(range: range, step: 1).isValid(within: DailyProgramRules.durationBounds))
        }
        for step in [0, -1, 4] {
            XCTAssertFalse(Scale(range: 365...395, step: step).isValid(within: DailyProgramRules.startBounds))
        }
        XCTAssertNil(Scale(minimum: 395, maximum: 365, step: 15, within: DailyProgramRules.startBounds))
        let scale = Scale(range: 365...395, step: 15)
        XCTAssertEqual((360...400).filter(scale.contains), [365, 380, 395])
    }

    func testConfiguredWindowAndAssignments() throws {
        let duration = DailyProgramRules.SteppedRange(range: 1...1440, step: 1)
        let rules = DailyProgramRules(
            start: .init(range: 0...1439, step: 1), focus: duration, rest: duration, restOverride: duration)

        func program(
            start: Int = 360, focus: Int = 120, rest: Int,
            overrides: [RestDurationOverride] = []
        ) throws -> DailyProgram {
            try DailyProgram(
                startMinutes: start, dayHours: 4,
                defaults: [.init(kind: .focus, durationMinutes: focus), .init(kind: .rest, durationMinutes: rest)],
                restDurationOverrides: overrides, rules: rules)
        }
        XCTAssertEqual(try program(rest: 120).endMinutes, 600)
        XCTAssertThrowsError(try program(rest: 121)) {
            XCTAssertEqual($0 as? DailyProgram.ValidationError, .restDoesNotFit)
        }
        for rest in [241, 242] {
            XCTAssertThrowsError(
                try program(rest: rest, overrides: [.init(afterFocusNumber: 1, durationMinutes: 1)])
            ) {
                XCTAssertEqual($0 as? DailyProgram.ValidationError, .invalidEnd)
            }
        }
        XCTAssertNoThrow(try program(start: 1438, focus: 1, rest: 1))
        XCTAssertThrowsError(try program(start: 1439, focus: 1, rest: 1))
        XCTAssertThrowsError(
            try program(
                focus: 40, rest: 20,
                overrides: [
                    .init(afterFocusNumber: 1, durationMinutes: 20),
                    .init(afterFocusNumber: 4, durationMinutes: 20),
                ])
        ) {
            XCTAssertEqual($0 as? DailyProgram.ValidationError, .unavailableRestOverride(4))
        }
        let options = try LongBreakProjection.options(
            for: .init(
                startMinutes: 1436, dayHours: 4,
                defaults: [.init(kind: .focus, durationMinutes: 1), .init(kind: .rest, durationMinutes: 1)],
                durationMinutes: 1), rules: rules)
        XCTAssertEqual(options.map(\.startMinutes), [1437, 1439])
        XCTAssertEqual(options.map(\.isAvailable), [true, false])
    }
}
