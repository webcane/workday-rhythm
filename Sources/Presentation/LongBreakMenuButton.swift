import AppKit
import SessionCoordinator
import SwiftUI

/// Кнопка «Начало перерыва»: фокус по Tab, открытие вариантов по Space или Return.
struct LongBreakMenuButton: View {
    let title: String
    let options: [LongBreakOptionsSnapshot.Option]
    let select: (Int) -> Void
    var onFocusChange: (Bool) -> Void = { _ in }

    @FocusState private var isFocused: Bool
    @State private var anchor = MenuAnchorBox()

    var body: some View {
        if #available(macOS 14.0, *) {
            control
                .onKeyPress(.space) {
                    presentMenu()
                    return .handled
                }
                .onKeyPress(.return) {
                    presentMenu()
                    return .handled
                }
        } else {
            control
        }
    }

    private var control: some View {
        Button(action: presentMenu) {
            Text(title)
        }
        .buttonStyle(.bordered)
        .fixedSize()
        .focusable()
        .focused($isFocused)
        .keyboardShortcut(isFocused ? KeyboardShortcut(.return, modifiers: []) : nil)
        .accessibilityLabel("Начало перерыва")
        .accessibilityValue(title)
        .help("Номинальное время от начала дня, без фактических пауз и ожиданий подтверждения.")
        .background(MenuAnchor(box: anchor))
        .onChange(of: isFocused) { onFocusChange($0) }
    }

    private func presentMenu() {
        guard let view = anchor.view else { return }
        LongBreakMenu(options: options, select: select)
            .popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: view)
    }
}

@MainActor
private final class MenuAnchorBox {
    weak var view: NSView?
}

/// Позиция показа меню: невидимая подложка кнопки, к которой привязывается NSMenu.
private struct MenuAnchor: NSViewRepresentable {
    let box: MenuAnchorBox

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        box.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        box.view = nsView
    }
}
