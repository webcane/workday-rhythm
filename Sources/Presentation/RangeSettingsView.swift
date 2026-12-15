import SessionCoordinator
import SwiftUI

struct RangeSettingsDraft: Equatable {
    struct Row: Equatable {
        let title: String
        let isStart: Bool
        var minimum: String
        var maximum: String
        var step: String
        private(set) var effectiveScale: DailyProgramRulesSnapshot.SteppedRange

        init(_ title: String, _ scale: DailyProgramRulesSnapshot.SteppedRange, isStart: Bool = false) {
            self.title = title
            self.isStart = isStart
            effectiveScale = scale
            minimum = isStart ? Self.clock(scale.range.lowerBound) : String(scale.range.lowerBound)
            maximum = isStart ? Self.clock(scale.range.upperBound) : String(scale.range.upperBound)
            step = String(scale.step)
        }

        private var validatedScale: DailyProgramRulesSnapshot.SteppedRange? {
            guard let minimum = parse(minimum), let maximum = parse(maximum), let step = Int(step) else {
                return nil
            }
            return DailyProgramRulesSnapshot.validatedScale(
                minimum: minimum, maximum: maximum, step: step, isStart: isStart)
        }

        var hasError: Bool { validatedScale == nil }

        mutating func updateScale() {
            if let validatedScale { effectiveScale = validatedScale }
        }

        private func parse(_ value: String) -> Int? {
            guard isStart else { return Int(value) }
            let parts = value.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
                (0...23).contains(hour), (0...59).contains(minute)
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
            Row("Начало дня", rules.startMinutes, isStart: true),
            Row("Фокусирование", rules.focusScale),
            Row("Обычный отдых", rules.restScale),
            Row("Длинный перерыв", rules.restOverrideScale),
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
            Text("Начало дня в формате ЧЧ:ММ. Длительности и шаги в минутах.")
                .font(DesignTokens.Typography.caption)
            Grid(alignment: .leading, horizontalSpacing: DesignTokens.Space.small) {
                GridRow {
                    Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
                    Text("Минимум")
                    Text("Максимум")
                    Text("Шаг")
                }
                ForEach(draft.rows.indices, id: \.self) { index in
                    let row = draft.rows[index]
                    GridRow {
                        Text(row.title)
                        field("Минимум", index: index, keyPath: \.minimum)
                        field("Максимум", index: index, keyPath: \.maximum)
                        field("Шаг", index: index, keyPath: \.step)
                    }
                    if row.hasError {
                        Text("\(row.title). Проверьте границы и шаг. Максимум должен совпадать с риской.")
                            .font(DesignTokens.Typography.caption)
                            .foregroundStyle(DesignTokens.Palette.danger)
                            .gridCellColumns(4)
                    }
                }
            }
            DesignButton(title: "Восстановить диапазоны по умолчанию") {
                draft = RangeSettingsDraft(rules: SessionCoordinator.defaultDailyProgramRules)
            }
        }
        .padding(DesignTokens.Space.small)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func field(_ label: String, index: Int, keyPath: WritableKeyPath<RangeSettingsDraft.Row, String>)
        -> some View
    {
        let name = "\(draft.rows[index].title), \(label.lowercased())"
        return TextField(
            name,
            text: Binding(
                get: { draft.rows[index][keyPath: keyPath] },
                set: { value in
                    draft.rows[index][keyPath: keyPath] = value
                    draft.rows[index].updateScale()
                })
        )
        .labelsHidden()
        .accessibilityLabel(name)
        .frame(width: 92)
    }
}
