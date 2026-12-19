import AppKit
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
            Row("Отдых", symbol: "cup.and.saucer", rules.restScale),
            Row("Длинный перерыв", symbol: "leaf", rules.restOverrideScale),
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
    var resetReminderThresholds: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.small) {
            HStack {
                Text("Диапазоны").font(DesignTokens.Typography.windowTitle)
                Spacer(minLength: 0)
                DesignButton(title: "Восстановить диапазоны по умолчанию") {
                    draft = RangeSettingsDraft(rules: SessionCoordinator.defaultDailyProgramRules)
                    resetReminderThresholds?()
                }
            }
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
                        RangeComboBox(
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
        RangeComboBox(
            label: "\(row.title), \(label)",
            options: row.isStart ? row.timeOptions(isEnd: isEnd) : Self.minuteOptions, text: value,
            parse: { row.isStart ? RangeSettingsDraft.Row.parseTime($0) : Int($0) }
        )
        .frame(width: 112)
    }
}

private struct RangeComboBox: NSViewRepresentable {
    let label: String
    let options: [String]
    @Binding var text: String
    let parse: (String) -> Int?

    func makeNSView(context: Context) -> ComboBox {
        let combo = ComboBox()
        combo.setAccessibilityLabel(label)
        combo.numberOfVisibleItems = 8
        combo.delegate = context.coordinator
        combo.changeValue = { [weak coordinator = context.coordinator] in coordinator?.move(by: $0) }
        return combo
    }

    func updateNSView(_ combo: ComboBox, context: Context) {
        let coordinator = context.coordinator
        coordinator.text = $text
        coordinator.parse = parse
        if coordinator.options != options {
            coordinator.options = options
            combo.removeAllItems()
            combo.addItems(withObjectValues: options)
        }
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

    final class ComboBox: NSComboBox {
        var changeValue: ((Int) -> Void)?

        private var scrollDelta: CGFloat = 0

        override func scrollWheel(with event: NSEvent) {
            guard currentEditor() != nil else {
                super.scrollWheel(with: event)
                return
            }
            guard event.momentumPhase.isEmpty else { return }
            if event.phase == .began || event.phase == .ended || event.phase == .cancelled {
                scrollDelta = 0
            }
            guard event.scrollingDeltaY != 0 else { return }
            if event.hasPreciseScrollingDeltas {
                scrollDelta += event.scrollingDeltaY
                guard abs(scrollDelta) >= 12 else { return }
                changeValue?(scrollDelta > 0 ? 1 : -1)
                scrollDelta = 0
            } else {
                changeValue?(event.scrollingDeltaY > 0 ? 1 : -1)
            }
        }

    }

    final class Coordinator: NSObject, NSComboBoxDelegate {
        var text: Binding<String>
        var options: [String] = []
        var parse: (String) -> Int? = { _ in nil }
        private var popupIsOpen = false

        init(text: Binding<String>) {
            self.text = text
        }

        func comboBoxWillPopUp(_ notification: Notification) {
            popupIsOpen = true
            guard let combo = notification.object as? NSComboBox, let value = parse(text.wrappedValue),
                let index = options.firstIndex(where: { (parse($0) ?? 0) >= value })
            else { return }
            combo.scrollItemAtIndexToTop(index)
        }
        func comboBoxWillDismiss(_ notification: Notification) { popupIsOpen = false }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard !popupIsOpen else { return false }
            switch commandSelector {
            case #selector(NSResponder.moveUp(_:)): move(by: 1)
            case #selector(NSResponder.moveDown(_:)): move(by: -1)
            default: return false
            }
            return true
        }

        func move(by direction: Int) {
            let selected = parse(text.wrappedValue)
            let candidates = direction > 0 ? options : Array(options.reversed())
            if let next = candidates.first(where: { option in
                guard let selected, let value = parse(option) else { return true }
                return direction > 0 ? value > selected : value < selected
            }) {
                text.wrappedValue = next
            }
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
