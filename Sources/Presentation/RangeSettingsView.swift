import AppKit
import SessionCoordinator
import SwiftUI

struct RangeSettingsDraft: Equatable {
    struct Row: Equatable {
        let title: String
        let isStart: Bool
        var minimum: Int
        var maximum: Int
        var minimumTime: String
        var maximumTime: String
        var step: Int
        private(set) var effectiveScale: DailyProgramRulesSnapshot.SteppedRange

        init(_ title: String, _ scale: DailyProgramRulesSnapshot.SteppedRange, isStart: Bool = false) {
            self.title = title
            self.isStart = isStart
            effectiveScale = scale
            minimum = scale.range.lowerBound
            maximum = scale.range.upperBound
            minimumTime = Self.clock(minimum)
            maximumTime = Self.clock(maximum)
            step = scale.step
        }

        private var validatedScale: DailyProgramRulesSnapshot.SteppedRange? {
            guard let lower = isStart ? Self.parseTime(minimumTime) : minimum,
                let upper = isStart ? Self.parseTime(maximumTime) : maximum
            else { return nil }
            return DailyProgramRulesSnapshot.validatedScale(
                minimum: lower, maximum: upper, step: step, isStart: isStart)
        }

        var hasError: Bool { validatedScale == nil }

        mutating func updateScale() {
            if let validatedScale { effectiveScale = validatedScale }
        }

        private static func parseTime(_ value: String) -> Int? {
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
                            time("Минимум", value: binding(index, \.minimumTime))
                            time("Максимум", value: binding(index, \.maximumTime))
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

    private func binding<Value>(_ index: Int, _ keyPath: WritableKeyPath<RangeSettingsDraft.Row, Value>) -> Binding<
        Value
    > {
        Binding(
            get: { draft.rows[index][keyPath: keyPath] },
            set: { value in
                draft.rows[index][keyPath: keyPath] = value
                draft.rows[index].updateScale()
            })
    }

    private func time(_ label: String, value: Binding<String>) -> some View {
        RangeTimeComboBox(label: "Начало дня, \(label.lowercased())", text: value)
            .frame(width: 112)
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

private struct RangeTimeComboBox: NSViewRepresentable {
    let label: String
    @Binding var text: String

    func makeNSView(context: Context) -> NSComboBox {
        let combo = NSComboBox()
        combo.setAccessibilityLabel(label)
        combo.addItems(
            withObjectValues: stride(from: 0, to: 1440, by: 30).map {
                String(format: "%02d:%02d", $0 / 60, $0 % 60)
            })
        combo.numberOfVisibleItems = 8
        combo.delegate = context.coordinator
        return combo
    }

    func updateNSView(_ combo: NSComboBox, context: Context) {
        context.coordinator.text = $text
        let displayed = combo.currentEditor()?.string ?? combo.stringValue
        if displayed != text {
            if let editor = combo.currentEditor() {
                editor.string = text
            } else {
                combo.stringValue = text
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    final class Coordinator: NSObject, NSComboBoxDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let combo = notification.object as? NSComboBox else { return }
            text.wrappedValue = combo.currentEditor()?.string ?? combo.stringValue
        }

        func comboBoxSelectionDidChange(_ notification: Notification) {
            guard let combo = notification.object as? NSComboBox,
                let selected = combo.objectValueOfSelectedItem as? String
            else { return }
            text.wrappedValue = selected
        }
    }
}
