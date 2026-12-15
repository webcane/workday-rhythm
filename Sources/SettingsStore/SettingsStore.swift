import Foundation
import Program

/// Единственная граница доступа к сохранённым настройкам приложения.
@MainActor
public final class SettingsStore {
    public enum StorageError: Error {
        case encodingFailed
    }

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private enum Key {
        static let program = "dailyProgram"
        static let configuredProgram = "configuredDailyProgram"
        static let alerts = "alertSettings"
        static let lastStartPromptDate = "lastStartPromptDate"
        static let lastStartedDay = "lastStartedDay"
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func loadProgram() -> DailyProgram {
        loadConfiguredProgram().program
    }

    public func loadConfiguredProgram() -> (
        program: DailyProgram, rules: DailyProgramRules, unassignedBreakMinutes: Int?
    ) {
        let legacy = loadLegacyProgram()
        guard let data = defaults.data(forKey: Key.configuredProgram),
            let record = try? decoder.decode(ConfiguredProgram.self, from: data),
            let rules = record.rules,
            let program = try? record.makeProgram(rules: rules, preserving: legacy)
        else { return (legacy, .standard, nil) }
        return (program, rules, record.unassignedBreakMinutes)
    }

    public func saveConfiguredProgram(
        _ program: DailyProgram, rules: DailyProgramRules, alerts: AlertSettings? = nil,
        unassignedBreakMinutes: Int? = nil
    ) throws {
        let record = ConfiguredProgram(program: program, rules: rules, unassignedBreakMinutes: unassignedBreakMinutes)
        _ = try record.makeProgram(rules: rules, preserving: loadLegacyProgram())
        let data = try encoder.encode(record)
        let alertData = try alerts.map { try encoder.encode($0) }
        defaults.set(data, forKey: Key.configuredProgram)
        if let alertData { defaults.set(alertData, forKey: Key.alerts) }
    }

    private func loadLegacyProgram() -> DailyProgram {
        guard let data = defaults.data(forKey: Key.program),
            let program = try? decoder.decode(DailyProgram.self, from: data)
        else {
            return .initial
        }
        return program
    }

    public func saveProgram(_ program: DailyProgram) throws {
        guard let data = try? encoder.encode(program) else {
            throw StorageError.encodingFailed
        }
        defaults.set(data, forKey: Key.program)
        defaults.removeObject(forKey: Key.configuredProgram)
    }

    public func loadAlertSettings() -> AlertSettings {
        guard let data = defaults.data(forKey: Key.alerts),
            let settings = try? decoder.decode(AlertSettings.self, from: data)
        else {
            return .initial
        }
        return settings
    }

    public func saveAlertSettings(_ settings: AlertSettings) throws {
        guard let data = try? encoder.encode(settings) else {
            throw StorageError.encodingFailed
        }
        defaults.set(data, forKey: Key.alerts)
    }

    public func lastStartedDay() -> Date? {
        defaults.object(forKey: Key.lastStartedDay) as? Date
    }

    public func saveLastStartedDay(_ date: Date) {
        defaults.set(date, forKey: Key.lastStartedDay)
    }

    public func clearLastStartPromptDate() {
        defaults.removeObject(forKey: Key.lastStartPromptDate)
    }

    public func lastStartPromptDate() -> Date? {
        defaults.object(forKey: Key.lastStartPromptDate) as? Date
    }

    public func saveLastStartPromptDate(_ date: Date) {
        defaults.set(date, forKey: Key.lastStartPromptDate)
    }

    private struct ConfiguredProgram: Codable {
        struct Scale: Codable {
            let minimum: Int
            let maximum: Int
            let step: Int

            init(_ scale: DailyProgramRules.SteppedRange) {
                minimum = scale.range.lowerBound
                maximum = scale.range.upperBound
                step = scale.step
            }

            func validated(within bounds: ClosedRange<Int>) -> DailyProgramRules.SteppedRange? {
                .init(minimum: minimum, maximum: maximum, step: step, within: bounds)
            }
        }

        let start: Scale
        let focus: Scale
        let rest: Scale
        let restOverride: Scale
        let startMinutes: Int
        let dayHours: Int
        let durations: [WorkdayDefaults]
        let overrides: [RestDurationOverride]
        let unassignedBreakMinutes: Int?

        init(program: DailyProgram, rules: DailyProgramRules, unassignedBreakMinutes: Int?) {
            start = Scale(rules.startMinutes)
            focus = Scale(rules.focusScale)
            rest = Scale(rules.restScale)
            restOverride = Scale(rules.restOverrideScale)
            startMinutes = program.startMinutes
            dayHours = program.dayHours
            durations = program.defaults
            overrides = program.restDurationOverrides
            self.unassignedBreakMinutes = unassignedBreakMinutes
        }

        var rules: DailyProgramRules? {
            let bounds = DailyProgramRules.durationBounds
            guard let start = start.validated(within: DailyProgramRules.startBounds),
                let focus = focus.validated(within: bounds),
                let rest = rest.validated(within: bounds),
                let restOverride = restOverride.validated(within: bounds)
            else { return nil }
            return .init(start: start, focus: focus, rest: rest, restOverride: restOverride)
        }

        func makeProgram(rules: DailyProgramRules, preserving legacy: DailyProgram) throws -> DailyProgram {
            try DailyProgram(
                startMinutes: startMinutes, dayHours: dayHours, defaults: durations,
                restDurationOverrides: overrides, rules: rules, preserving: legacy)
        }
    }
}
