import AppKit
import SessionCoordinator

/// Нативное меню вариантов: заголовки времени, отключённые пункты и выбор по номеру работы.
final class LongBreakMenu: NSMenu {
    private let handler = ItemHandler()

    init(title: String = "Начало отдыха", options: [LongBreakOptionsSnapshot.Option], select: @escaping (Int) -> Void) {
        super.init(title: title)
        autoenablesItems = false
        handler.onSelect = select
        for option in options {
            let item = NSMenuItem(
                title: option.timeLabel,
                action: #selector(ItemHandler.select(_:)),
                keyEquivalent: ""
            )
            item.target = handler
            item.representedObject = option.afterFocusNumber
            item.isEnabled = option.isAvailable
            item.setAccessibilityLabel(option.accessibilityDescription)
            addItem(item)
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("Меню создаётся только из вариантов начала отдыха.")
    }

    private final class ItemHandler: NSObject {
        var onSelect: ((Int) -> Void)?

        @objc func select(_ item: NSMenuItem) {
            guard let number = item.representedObject as? Int else { return }
            onSelect?(number)
        }
    }
}
