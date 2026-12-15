import SessionCoordinator
import SwiftUI

struct RangeSettingsDraft: Equatable {
    struct Row: Equatable {
        let title: String
        let isStart: Bool
        var minimum: Int
        var maximum: Int
        var step: Int
        private(set) var effectiveScale: DailyProgramRulesSnapshot.SteppedRange

        init(_ title: String, _ scale: DailyProgramRulesSnapshot.SteppedRange, isStart: Bool = false) {
            self.title = title
            self.isStart = isStart
            effectiveScale = scale
            minimum = scale.range.lowerBound
            maximum = scale.range.upperBound
            step = scale.step
        }

        private var validatedScale: DailyProgramRulesSnapshot.SteppedRange? {
            DailyProgramRulesSnapshot.validatedScale(
                minimum: minimum, maximum: maximum, step: step, isStart: isStart)
        }

        var hasError: Bool { validatedScale == nil }

        mutating func updateScale() {
            if let validatedScale { effectiveScale = validatedScale }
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
            Grid(alignment: .leading, horizontalSpacing: DesignTokens.Space.small) {
                ForEach(draft.rows.indices, id: \.self) { index in
                    let row = draft.rows[index]
                    if index < 2 {
                        GridRow {
                            Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
                            Text(row.isStart ? "Минимум, время" : "Минимум, мин")
                            Text(row.isStart ? "Максимум, время" : "Максимум, мин")
                            Text("Шаг, мин")
                        }
                    }
                    GridRow {
                        Text(row.title)
                        if row.isStart {
                            time("Минимум", value: binding(index, \.minimum))
                            time("Максимум", value: binding(index, \.maximum))
                        } else {
                            number("\(row.title), минимум", value: binding(index, \.minimum))
                            number("\(row.title), максимум", value: binding(index, \.maximum))
                        }
                        number("\(row.title), шаг", value: binding(index, \.step), maximum: .max)
                    }
                    Text("\(row.title). Проверьте границы и шаг. Максимум должен совпадать с риской.")
                        .font(DesignTokens.Typography.caption)
                        .foregroundStyle(DesignTokens.Palette.danger)
                        .lineLimit(1, reservesSpace: true)
                        .opacity(row.hasError ? 1 : 0)
                        .accessibilityHidden(!row.hasError)
                        .gridCellColumns(4)
                }
            }
            DesignButton(title: "Восстановить диапазоны по умолчанию") {
                draft = RangeSettingsDraft(rules: SessionCoordinator.defaultDailyProgramRules)
            }
        }
        .padding(DesignTokens.Space.small)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func binding(_ index: Int, _ keyPath: WritableKeyPath<RangeSettingsDraft.Row, Int>) -> Binding<Int> {
        Binding(
            get: { draft.rows[index][keyPath: keyPath] },
            set: { value in
                draft.rows[index][keyPath: keyPath] = value
                draft.rows[index].updateScale()
            })
    }

    private func time(_ label: String, value: Binding<Int>) -> some View {
        HStack(spacing: DesignTokens.Space.tiny) {
            timePart(
                "Начало дня, \(label.lowercased()), часы", range: 0...23,
                selection: Binding(
                    get: { value.wrappedValue / 60 },
                    set: { value.wrappedValue = $0 * 60 + value.wrappedValue % 60 }))
            Text(":").accessibilityHidden(true)
            timePart(
                "Начало дня, \(label.lowercased()), минуты", range: 0...59,
                selection: Binding(
                    get: { value.wrappedValue % 60 },
                    set: { value.wrappedValue = value.wrappedValue / 60 * 60 + $0 }))
        }
    }

    private func timePart(_ label: String, range: ClosedRange<Int>, selection: Binding<Int>) -> some View {
        Picker(label, selection: selection) {
            ForEach(range, id: \.self) { value in
                Text(String(format: "%02d", value)).tag(value)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
    }

    private func number(_ label: String, value: Binding<Int>, maximum: Int = 1440) -> some View {
        let limits = 1...maximum
        return Stepper(value: value, in: limits) {
            TextField(
                label,
                value: Binding(
                    get: { value.wrappedValue },
                    set: { value.wrappedValue = min(max($0, limits.lowerBound), limits.upperBound) }
                ), format: .number.grouping(.never)
            )
            .labelsHidden()
            .frame(width: 54)
        }
        .accessibilityLabel(label)
    }
}
