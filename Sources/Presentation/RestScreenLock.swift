import AppKit

/// Закрывает рабочие области мониторов на время активного отдыха.
@MainActor
final class RestScreenLock {
    private var previousOptions: NSApplication.PresentationOptions?
    private var covers: [NSWindow] = []

    static let panelLevel = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)

    func begin() {
        guard previousOptions == nil else { return }
        let app = NSApplication.shared
        previousOptions = app.presentationOptions
        app.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching, .disableHideApplication]
        updateScreens()
    }

    func updateScreens() {
        guard previousOptions != nil else { return }
        let newCovers = NSScreen.screens.map { screen in
            let cover = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            cover.isReleasedWhenClosed = false
            cover.isOpaque = false
            cover.backgroundColor = NSColor.black.withAlphaComponent(0.55)
            cover.ignoresMouseEvents = false
            cover.level = .screenSaver
            cover.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            cover.setFrame(screen.frame, display: false)
            cover.orderFrontRegardless()
            return cover
        }
        for cover in covers { cover.orderOut(nil) }
        covers = newCovers
    }

    func end() {
        guard let previousOptions else { return }
        for cover in covers { cover.orderOut(nil) }
        covers.removeAll()
        NSApplication.shared.presentationOptions = previousOptions
        self.previousOptions = nil
    }
}
