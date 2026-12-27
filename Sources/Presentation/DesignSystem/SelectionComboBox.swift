import AppKit
import SwiftUI

struct SelectionComboBox: NSViewRepresentable {
    let label: String
    let options: [String]
    @Binding var text: String
    let parse: (String) -> Int?
    var isEditable = true

    func makeNSView(context: Context) -> ComboBox {
        let combo = ComboBox()
        combo.setAccessibilityLabel(label)
        combo.isEditable = isEditable
        combo.isEnabled = context.environment.isEnabled
        combo.numberOfVisibleItems = 8
        combo.delegate = context.coordinator
        combo.changeValue = { [weak coordinator = context.coordinator] in coordinator?.move(by: $0) }
        return combo
    }

    func updateNSView(_ combo: ComboBox, context: Context) {
        combo.isEnabled = context.environment.isEnabled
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
