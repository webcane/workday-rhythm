import Foundation
import XCTest

@testable import Program
@testable import SettingsStore

@MainActor
final class SettingsStoreTests: XCTestCase {
    func testUsesInitialProgramWhenValueIsMissingOrInvalid() {
        let defaults = makeDefaults()
        let store = SettingsStore(defaults: defaults)
        XCTAssertEqual(store.loadProgram(), .initial)

        defaults.set(Data("invalid".utf8), forKey: "dailyProgram")
        XCTAssertEqual(store.loadProgram(), .initial)
    }

    func testSavesAndLoadsProgramWithoutUsingStandardProfile() throws {
        let defaults = makeDefaults()
        let store = SettingsStore(defaults: defaults)
        let program = try DailyProgram(
            startMinutes: 600,
            dayHours: 6,
            defaults: [
                .init(kind: .focus, durationMinutes: 45),
                .init(kind: .rest, durationMinutes: 15),
            ],
            restDurationOverrides: [
                .init(afterFocusNumber: 3, durationMinutes: 60),
                .init(afterFocusNumber: 5, durationMinutes: 30),
            ]
        )

        try store.saveProgram(program)

        XCTAssertEqual(SettingsStore(defaults: defaults).loadProgram(), program)
    }

    func testRejectsStructurallyValidProgramWithInvalidModelValues() throws {
        let defaults = makeDefaults()
        let store = SettingsStore(defaults: defaults)
        let focus = ["kind": "focus", "durationMinutes": 45] as [String: Any]
        let rest = ["kind": "rest", "durationMinutes": 15] as [String: Any]
        let assignment = ["afterFocusNumber": 3, "durationMinutes": 60]
        let valid: [String: Any] = [
            "startMinutes": 600,
            "dayHours": 6,
            "defaults": [focus, rest],
            "restDurationOverrides": [assignment],
        ]
        defaults.set(try JSONSerialization.data(withJSONObject: valid), forKey: "dailyProgram")
        XCTAssertEqual(store.loadProgram().restDurationOverrides, [.init(afterFocusNumber: 3, durationMinutes: 60)])

        let invalidValues: [(String, Any)] = [
            ("startMinutes", 0),
            ("dayHours", 5),
            ("defaults", [rest]),
            ("defaults", [focus, rest, rest]),
            ("defaults", [["kind": "focus", "durationMinutes": 121], rest]),
            ("defaults", [focus, ["kind": "rest", "durationMinutes": 36]]),
            ("restDurationOverrides", [["afterFocusNumber": 3, "durationMinutes": 19]]),
            ("restDurationOverrides", [assignment, assignment]),
        ]
        for (key, value) in invalidValues {
            var payload = valid
            payload[key] = value
            defaults.set(try JSONSerialization.data(withJSONObject: payload), forKey: "dailyProgram")
            XCTAssertEqual(store.loadProgram(), .initial, "\(key): \(value)")
        }
    }

    func testSavesPromptDate() {
        let store = SettingsStore(defaults: makeDefaults())
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertNil(store.lastStartPromptDate())
        store.saveLastStartPromptDate(date)
        XCTAssertEqual(store.lastStartPromptDate(), date)
    }

    func testAlertSettingsAndStartedDayPersistIndependently() throws {
        let defaults = makeDefaults()
        let store = SettingsStore(defaults: defaults)
        XCTAssertEqual(store.loadAlertSettings(), .initial)
        XCTAssertNil(store.lastStartedDay())
        defaults.set(Data("{}".utf8), forKey: "alertSettings")
        XCTAssertEqual(store.loadAlertSettings(), .initial)

        let settings = AlertSettings(morningNotificationsEnabled: true)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        try store.saveAlertSettings(settings)
        store.saveLastStartedDay(date)
        let reloaded = SettingsStore(defaults: defaults)
        XCTAssertEqual(reloaded.loadAlertSettings(), settings)
        XCTAssertEqual(reloaded.lastStartedDay(), date)
        XCTAssertNil(reloaded.lastStartPromptDate())
        reloaded.saveLastStartPromptDate(date)
        reloaded.clearLastStartPromptDate()
        XCTAssertNil(reloaded.lastStartPromptDate())
        XCTAssertEqual(reloaded.lastStartedDay(), date)
    }

    func testConfiguredProgramReloadAndDamagedRecordFallsBackToLegacy() throws {
        let defaults = makeDefaults()
        let store = SettingsStore(defaults: defaults)
        let legacy = try DailyProgram(
            startMinutes: 540, dayHours: 8,
            defaults: [.init(kind: .focus, durationMinutes: 41), .init(kind: .rest, durationMinutes: 20)])
        try store.saveProgram(legacy)
        XCTAssertEqual(store.loadConfiguredProgram().rules, .standard)
        try store.saveConfiguredProgram(legacy, rules: .standard)
        XCTAssertEqual(SettingsStore(defaults: defaults).loadProgram(), legacy)

        let rules = DailyProgramRules(
            start: .init(range: 360...720, step: 15), focus: .init(range: 1...120, step: 1),
            rest: .init(range: 1...35, step: 1), restOverride: .init(range: 20...240, step: 5))
        let short = try DailyProgram(
            startMinutes: 360, dayHours: 4,
            defaults: [.init(kind: .focus, durationMinutes: 1), .init(kind: .rest, durationMinutes: 1)],
            rules: rules)
        try store.saveConfiguredProgram(short, rules: rules)
        let reloaded = SettingsStore(defaults: defaults).loadConfiguredProgram()
        XCTAssertEqual(reloaded.program, short)
        XCTAssertEqual(reloaded.rules, rules)

        defaults.set(Data("{}".utf8), forKey: "configuredDailyProgram")
        XCTAssertEqual(store.loadProgram(), legacy)
        XCTAssertEqual(store.loadConfiguredProgram().rules, .standard)
    }

    private func makeDefaults() -> UserDefaults {
        let name = "SettingsStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}
