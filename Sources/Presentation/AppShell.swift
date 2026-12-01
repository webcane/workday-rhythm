import AppKit
import SessionCoordinator
import SwiftUI

/// Оболочка приложения; правила сессии остаются за границей координатора.
@MainActor
public final class AppShell: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let coordinator: SessionCoordinator
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var menu: NSMenu?
    private let timerArtwork = MenuBarTimerArtwork()
    private lazy var timerRefresh = MenuBarTimerRefresh { [weak self] in
        guard let self else { return }
        self.updateStatusItem(with: self.coordinator.status)
    }
    private lazy var menuCommands = MenuCommands(
        showSettings: { [weak self] in self?.showSettings() },
        quit: { NSApplication.shared.terminate(nil) },
        startDay: { [weak self] in self?.startDay() },
        pause: { [weak self] in self?.coordinator.pause() },
        resume: { [weak self] in self?.coordinator.resume() },
        continueAfterRest: { [weak self] in self?.coordinator.continueAfterRest() }
    )

    public init(coordinator: SessionCoordinator) {
        self.coordinator = coordinator
        super.init()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        statusItem = item
        self.menu = menu
        coordinator.onStatusChange = { [weak self] status in
            self?.updateStatusItem(with: status)
        }
        updateStatusItem(with: coordinator.status)
        rebuildMenu()
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    public func applicationWillTerminate(_ notification: Notification) {
        timerRefresh.stop()
        coordinator.onStatusChange = nil
        coordinator.stopSession()
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        statusItem = nil
    }

    public func menuWillOpen(_ menu: NSMenu) {
        rebuildMenu()
    }

    private func showSettings() {
        if settingsWindow == nil {
            settingsWindow = Self.makeSettingsWindow(coordinator: coordinator)
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private func startDay() {
        guard let message = coordinator.startDay() else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.icon = NSImage(systemSymbolName: "hourglass.bottomhalf.filled", accessibilityDescription: "Время истекло")
        alert.messageText = "Не удалось начать день"
        alert.informativeText = message
        alert.addButton(withTitle: "Открыть настройки")
        alert.addButton(withTitle: "Закрыть")
        NSApplication.shared.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            showSettings()
        }
    }

    private func rebuildMenu() {
        guard let menu else { return }
        let status = coordinator.status
        menu.removeAllItems()
        let description = MenuBarTimerDisplay(status: status).tooltip
        menu.addItem(withTitle: description, action: nil, keyEquivalent: "").isEnabled = false

        if let command = command(for: status) {
            menu.addItem(.separator())
            let item = menu.addItem(withTitle: command.title, action: command.action, keyEquivalent: "")
            item.target = menuCommands
            if status.stage == .finished, let dayEnd = status.dayEnd,
                Calendar.autoupdatingCurrent.isDate(dayEnd, inSameDayAs: Date())
            {
                item.isEnabled = false
            }
        }

        menu.addItem(.separator())
        let settings = menu.addItem(
            withTitle: "Настройки", action: #selector(MenuCommands.showSettings), keyEquivalent: ",")
        settings.target = menuCommands
        let quit = menu.addItem(withTitle: "Выход", action: #selector(MenuCommands.quit), keyEquivalent: "q")
        quit.target = menuCommands
    }

    private func updateStatusItem(with status: SessionStatus) {
        guard let button = statusItem?.button else { return }
        let display = MenuBarTimerDisplay(status: status)
        let image = timerArtwork.image(for: display)
        button.image = image
        button.title = image == nil ? ["WR", display.countdown].compactMap { $0 }.joined(separator: " ") : ""
        button.toolTip = display.tooltip
        button.setAccessibilityLabel(display.accessibilityLabel)
        timerRefresh.update(for: status.stage)
    }

    private func command(for status: SessionStatus) -> (title: String, action: Selector)? {
        switch status.stage {
        case .ready, .finished:
            ("Начать день", #selector(MenuCommands.startDay))
        case .focus:
            ("Пауза", #selector(MenuCommands.pause))
        case .paused:
            ("Продолжить работу", #selector(MenuCommands.resume))
        case .awaitingConfirmation:
            ("Продолжить", #selector(MenuCommands.continueAfterRest))
        case .rest:
            nil
        }
    }

    static func makeSettingsWindow(coordinator: SessionCoordinator) -> SettingsWindow {
        let window = SettingsWindow(
            contentRect: NSRect(x: 0, y: 0, width: SettingsWindow.preferredContentWidth, height: 0),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Настройки — Workday Rhythm"
        window.isReleasedWhenClosed = false
        window.delegate = window
        let content = NSHostingView(
            rootView: SettingsPreviewView(coordinator: coordinator, close: { [weak window] in window?.close() }))
        // Высота окна выводится из полного предпочтительного размера SwiftUI-содержимого.
        content.sizingOptions = [.intrinsicContentSize]
        window.contentView = content
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        window.updateSizeLimits(screenFrame: screenFrame)
        window.center()
        return window
    }

}
