import AppKit
import SwiftUI

/// Окно удерживает ограничения независимо от перерасчёта minimum size hosting-представлением.
@MainActor
final class SettingsWindow: NSWindow, NSWindowDelegate, NSToolbarDelegate {
    static let preferredContentWidth: CGFloat = 720

    private let programPanel = NSToolbarItem.Identifier("settings-program")
    private let signalsPanel = NSToolbarItem.Identifier("settings-signals")
    private let rangesPanel = NSToolbarItem.Identifier("settings-ranges")
    var onClose: (() -> Void)?
    let selection = SettingsPanelSelection()

    func installPanels() {
        let toolbar = NSToolbar(identifier: NSToolbar.Identifier(UUID().uuidString))
        toolbar.delegate = self
        self.toolbar = toolbar
        toolbar.selectedItemIdentifier = programPanel
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [programPanel, rangesPanel, signalsPanel]
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [programPanel, signalsPanel]
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        let label: String
        let symbol: String
        switch identifier {
        case programPanel: (label, symbol) = ("Расписание", "calendar")
        case rangesPanel: (label, symbol) = ("Диапазоны", "ruler")
        case signalsPanel: (label, symbol) = ("Сигналы", "bell")
        default: return nil
        }
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = label
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        item.target = self
        item.action = #selector(selectPanel(_:))
        return item
    }

    @objc private func selectPanel(_ item: NSToolbarItem) {
        selectPanel(item, event: NSApp.currentEvent)
    }

    func selectPanel(_ item: NSToolbarItem, event: NSEvent?) {
        if item.itemIdentifier == signalsPanel, let event,
            event.type == .leftMouseDown || event.type == .leftMouseUp,
            event.modifierFlags.intersection([.shift, .command, .control, .option]) == .option
        {
            selectPanel(identifier: signalsPanel)
            selection.showsReminderThresholds.toggle()
            return
        }
        if item.itemIdentifier == programPanel, let event,
            event.type == .leftMouseDown || event.type == .leftMouseUp,
            event.modifierFlags.intersection([.shift, .command, .control, .option]) == .option,
            let toolbar
        {
            if let index = toolbar.items.firstIndex(where: { $0.itemIdentifier == rangesPanel }) {
                selectPanel(identifier: programPanel)
                toolbar.removeItem(at: index)
            } else {
                toolbar.insertItem(withItemIdentifier: rangesPanel, at: 0)
                selectPanel(identifier: rangesPanel)
            }
            return
        }
        selectPanel(identifier: item.itemIdentifier)
    }

    private func selectPanel(identifier: NSToolbarItem.Identifier) {
        switch identifier {
        case rangesPanel: selection.panel = .ranges
        case signalsPanel: selection.panel = .signals
        default: selection.panel = .schedule
        }
        toolbar?.selectedItemIdentifier = identifier
    }

    private func selectAdjacentPanel(backward: Bool) {
        guard let toolbar, let current = toolbar.selectedItemIdentifier,
            let index = toolbar.items.firstIndex(where: { $0.itemIdentifier == current })
        else { return }
        let offset = backward ? toolbar.items.count - 1 : 1
        let next = toolbar.items[(index + offset) % toolbar.items.count]
        selectPanel(identifier: next.itemIdentifier)
    }

    private var minimumFrameSize: NSSize?
    private var maximumFrameHeight: CGFloat?

    func updateSizeLimits(screenFrame: NSRect) {
        let minimumWidth = frameRect(
            forContentRect: NSRect(x: 0, y: 0, width: Self.preferredContentWidth, height: 0)
        ).width
        let preferredHeight = frameRect(
            forContentRect: NSRect(
                x: 0,
                y: 0,
                width: Self.preferredContentWidth,
                height: contentView?.fittingSize.height ?? 0
            )
        ).height
        let minimum = NSSize(width: minimumWidth, height: ceil(preferredHeight))
        minimumFrameSize = minimum
        maximumFrameHeight = minimum.height
        maxSize = minimum
        minSize = minimum
        var target = frame
        let height = minimum.height
        target.origin.y += target.height - height
        target.size.height = height
        target.size.width = minimum.width
        if screenFrame.width >= minimum.width && screenFrame.height >= minimum.height {
            target.origin.x = min(max(target.minX, screenFrame.minX), screenFrame.maxX - minimum.width)
            target.origin.y = min(max(target.minY, screenFrame.minY), screenFrame.maxY - minimum.height)
        }
        setFrame(target, display: false)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 48, attachedSheet == nil {
            let modifiers = event.modifierFlags.intersection([.shift, .command, .control, .option])
            switch modifiers {
            case .control, [.control, .shift]:
                selectAdjacentPanel(backward: modifiers.contains(.shift))
                return
            case .shift:
                selectPreviousKeyView(nil)
                return
            default:
                break
            }
        }
        super.sendEvent(event)
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        constrainedSize(frameSize)
    }

    func windowDidChangeScreen(_ notification: Notification) {
        guard let screen else { return }
        updateSizeLimits(screenFrame: screen.visibleFrame)
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        var target = frameRect
        let size = constrainedSize(target.size)
        target.origin.y += target.height - size.height
        target.size = size
        super.setFrame(target, display: flag)
    }

    private func constrainedSize(_ proposed: NSSize) -> NSSize {
        guard let minimumFrameSize, let maximumFrameHeight else { return proposed }
        return NSSize(
            width: minimumFrameSize.width,
            height: min(max(proposed.height, minimumFrameSize.height), maximumFrameHeight))
    }
}

@MainActor
final class SettingsPanelSelection: ObservableObject {
    enum Panel {
        case schedule
        case ranges
        case signals
    }

    @Published var panel: Panel = .schedule
    @Published var showsReminderThresholds = false
}
