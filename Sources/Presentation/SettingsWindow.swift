import AppKit
import SwiftUI

/// Окно удерживает ограничения независимо от перерасчёта minimum size hosting-представлением.
@MainActor
final class SettingsWindow: NSWindow, NSWindowDelegate, NSToolbarDelegate {
    static let preferredContentWidth: CGFloat = 720

    private let programPanel = NSToolbarItem.Identifier("settings-program")
    private let signalsPanel = NSToolbarItem.Identifier("settings-signals")
    var onClose: (() -> Void)?
    let selection = SettingsPanelSelection()

    func installPanels() {
        let toolbar = NSToolbar(identifier: "settings")
        toolbar.delegate = self
        self.toolbar = toolbar
        toolbar.selectedItemIdentifier = programPanel
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [programPanel, signalsPanel]
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [programPanel, signalsPanel]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [programPanel, signalsPanel]
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard identifier == programPanel || identifier == signalsPanel else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        let isProgram = identifier == programPanel
        item.label = isProgram ? "Расписание" : "Сигналы"
        item.image = NSImage(systemSymbolName: isProgram ? "calendar" : "bell", accessibilityDescription: item.label)
        item.target = self
        item.action = #selector(selectPanel(_:))
        return item
    }

    @objc private func selectPanel(_ item: NSToolbarItem) {
        selection.showsSignals = item.itemIdentifier == signalsPanel
        toolbar?.selectedItemIdentifier = item.itemIdentifier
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
        if event.type == .keyDown, event.keyCode == 48,
            event.modifierFlags.intersection([.shift, .command, .control, .option]) == .shift,
            attachedSheet == nil
        {
            selectPreviousKeyView(nil)
            return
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
    @Published var showsSignals = false
}
