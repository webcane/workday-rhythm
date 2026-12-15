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
        let oldCovers = covers
        covers = newCovers
        for cover in oldCovers { cover.close() }
    }

    func end() {
        guard let previousOptions else { return }
        // AppKit может сообщить об изменении экранов во время восстановления.
        self.previousOptions = nil
        let oldCovers = covers
        covers.removeAll()
        for cover in oldCovers { cover.close() }
        NSApplication.shared.presentationOptions = previousOptions
    }
}
