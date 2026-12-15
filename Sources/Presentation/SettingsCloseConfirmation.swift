import AppKit
import SwiftUI

struct SettingsCloseConfirmation: View {
    let canSave: Bool
    let keepEditing: () -> Void
    let save: () -> Void

    @State private var saveSelected = false

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.small) {
            Text("Сохранить изменения?")
                .font(DesignTokens.Typography.windowTitle)
            HStack {
                DesignButton(title: "Отмена", action: keepEditing)
                    .overlay { selectionRing(!saveSelected) }
                DesignButton(title: "Сохранить", role: .primary, action: save)
                    .disabled(!canSave)
                    .overlay { selectionRing(saveSelected) }
            }
        }
        .padding(24)
        .background(
            ConfirmationKeyboardHandler { key in
                switch key {
                case .tab: saveSelected = canSave && !saveSelected
                case .escape: keepEditing()
                case .enter:
                    if saveSelected && canSave { save() } else { keepEditing() }
                }
            })
    }

    private func selectionRing(_ selected: Bool) -> some View {
        RoundedRectangle(cornerRadius: 6)
            .strokeBorder(Color.accentColor, lineWidth: 2)
            .padding(-3)
            .opacity(selected ? 1 : 0)
            .allowsHitTesting(false)
    }
}

private struct ConfirmationKeyboardHandler: NSViewRepresentable {
    enum Key {
        case tab, escape, enter
    }

    let handle: (Key) -> Void

    func makeNSView(context: Context) -> MonitorView { MonitorView() }

    func updateNSView(_ view: MonitorView, context: Context) {
        view.handle = handle
    }

    static func dismantleNSView(_ view: MonitorView, coordinator: Void) {
        view.removeMonitor()
    }

    final class MonitorView: NSView {
        var handle: ((Key) -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window, let keyWindow = NSApplication.shared.keyWindow,
                    keyWindow === window || keyWindow === window.attachedSheet,
                    event.modifierFlags.intersection([.command, .control, .option]).isEmpty
                else { return event }
                switch event.keyCode {
                case 48: handle?(.tab)
                case 53: handle?(.escape)
                case 36, 76: handle?(.enter)
                default: return event
                }
                return nil
            }
        }

        func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }
    }
}
