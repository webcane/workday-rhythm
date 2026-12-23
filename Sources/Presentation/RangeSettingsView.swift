import SessionCoordinator
import SwiftUI

struct RangeSettingsDraft: Equatable {
    struct Row: Equatable {
        let title: String
        let symbol: String
        let isStart: Bool
        var minimum: String
        var maximum: String
        var step: String
        private(set) var effectiveScale: DailyProgramRulesSnapshot.SteppedRange

        init(_ title: String, symbol: String, _ scale: DailyProgramRulesSnapshot.SteppedRange, isStart: Bool = false) {
            self.title = title
            self.symbol = symbol
            self.isStart = isStart
            effectiveScale = scale
            minimum = isStart ? Self.clock(scale.range.lowerBound) : String(scale.range.lowerBound)
            maximum = isStart ? Self.clock(scale.range.upperBound) : String(scale.range.upperBound)
            step = String(scale.step)
        }

        private var validatedScale: DailyProgramRulesSnapshot.SteppedRange? {
            guard let lower = isStart ? Self.parseTime(minimum) : Int(minimum),
                let upper = isStart ? Self.parseTime(maximum) : Int(maximum),
                let step = Int(step)
            else { return nil }
            return DailyProgramRulesSnapshot.validatedScale(
                minimum: lower, maximum: upper, step: step, isStart: isStart)
        }

        func timeOptions(isEnd: Bool) -> [String] {
            let increment = Int(step).flatMap { $0 > 0 ? $0 : nil } ?? effectiveScale.step
            let start = isEnd ? (Self.parseTime(minimum) ?? effectiveScale.range.lowerBound) : 0
            // При шаге больше суток из указанной точки доступна одна риска.
            return stride(from: start, to: 1440, by: min(increment, 1440)).map(Self.clock)
        }

        var hasError: Bool { validatedScale == nil }

        mutating func updateScale() {
            if let validatedScale { effectiveScale = validatedScale }
        }

        static func parseTime(_ value: String) -> Int? {
            let parts = value.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2, (1...2).contains(parts[0].count), parts[1].count == 2,
                parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
                let hour = Int(parts[0]), let minute = Int(parts[1]), hour < 24, minute < 60
            else { return nil }
            return hour * 60 + minute
        }

        private static func clock(_ value: Int) -> String {
            String(format: "%02d:%02d", value / 60, value % 60)
        }

    }

    var rows: [Row]

    init(rules: DailyProgramRulesSnapshot) {
        rows = [
            Row("Рабочий день", symbol: "sun.max", rules.startMinutes, isStart: true),
            Row("Фокусирование", symbol: "scope", rules.focusScale),
            Row("Перерыв", symbol: "figure.flexibility", rules.restScale),
            Row("Отдых", symbol: "cup.and.saucer", rules.restOverrideScale),
        ]
    }

    var hasErrors: Bool { rows.contains(where: \.hasError) }

    var rules: DailyProgramRulesSnapshot {
        .init(
            start: rows[0].effectiveScale, focus: rows[1].effectiveScale,
            rest: rows[2].effectiveScale, restOverride: rows[3].effectiveScale)
    }
}

struct RangeSettingsView: View {
    @Binding var draft: RangeSettingsDraft

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.small) {
            Text("Диапазоны").font(DesignTokens.Typography.windowTitle)
            Grid(alignment: .leading, horizontalSpacing: DesignTokens.Space.small) {
                ForEach(draft.rows.indices, id: \.self) { index in
                    let row = draft.rows[index]
                    if index < 2 {
                        GridRow {
                            Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
                            Text(row.isStart ? "Начало" : "Начало, мин")
                            Text(row.isStart ? "Конец" : "Конец, мин")
                            Text("Шаг, мин")
                        }
                    }
                    GridRow(alignment: .top) {
                        Label(row.title, systemImage: row.symbol)
                            .font(DesignTokens.Typography.sectionTitle)
                            .accessibilityAddTraits(.isHeader)
                        boundary("начало", row: row, value: binding(index, \.minimum), isEnd: false)
                        boundary("конец", row: row, value: binding(index, \.maximum), isEnd: true)
                        SelectionComboBox(
                            label: "\(row.title), шаг, минуты", options: Self.minuteOptions,
                            text: binding(index, \.step), parse: { Int($0) }
                        )
                        .frame(width: 112)
                    }
                    Text("\(row.title). Проверьте границы и шаг. Конец должен совпадать с риской.")
                        .font(DesignTokens.Typography.caption)
                        .foregroundStyle(DesignTokens.Palette.danger)
                        .lineLimit(1, reservesSpace: true)
                        .opacity(row.hasError ? 1 : 0)
                        .accessibilityHidden(!row.hasError)
                        .gridCellColumns(4)
                    if index < draft.rows.count - 1 {
                        SettingsSectionDivider()
                            .gridCellColumns(4)
                            .gridCellUnsizedAxes(.horizontal)
                    }
                }
            }
        }
        .padding(DesignTokens.Space.small)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static let minuteOptions = (1...1440).map(String.init)

    private func binding(_ index: Int, _ keyPath: WritableKeyPath<RangeSettingsDraft.Row, String>) -> Binding<String> {
        Binding(
            get: { draft.rows[index][keyPath: keyPath] },
            set: { value in
                draft.rows[index][keyPath: keyPath] = value
                draft.rows[index].updateScale()
            })
    }

    private func boundary(_ label: String, row: RangeSettingsDraft.Row, value: Binding<String>, isEnd: Bool)
        -> some View
    {
        SelectionComboBox(
            label: "\(row.title), \(label)",
            options: row.isStart ? row.timeOptions(isEnd: isEnd) : Self.minuteOptions, text: value,
            parse: { row.isStart ? RangeSettingsDraft.Row.parseTime($0) : Int($0) }
        )
        .frame(width: 112)
    }
}
