import AppKit
import SessionCoordinator
import SwiftUI

/// Оболочка приложения; правила сессии остаются за границей координатора.
@MainActor
public final class AppShell: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let makeRestWindow: (() -> NSPanel)?
    private var restWindow: NSPanel?
    private let restScreenLock = RestScreenLock()
    private var restWasShown = false
    private var dismissedRestConfirmation = false
    private var wasShowingActiveRest = false
    private let coordinator: SessionCoordinator
    private var statusItem: NSStatusItem?
    private var settingsWindow: SettingsWindow?
    private var settingsPresentationPending = false
    private var menu: NSMenu?
    private let timerArtwork = MenuBarTimerArtwork()
    private lazy var timerRefresh = MenuBarTimerRefresh { [weak self] in
        guard let self else { return }
        self.refresh(with: self.coordinator.status)
    }
    private lazy var menuCommands = MenuCommands(
        showSettings: { [weak self] in self?.showSettings() },
        quit: { NSApplication.shared.terminate(nil) },
        startDay: { [weak self] in self?.startDay() },
        pause: { [weak self] in self?.coordinator.pause() },
        resume: { [weak self] in self?.coordinator.resume() },
        continueAfterRest: { [weak self] in self?.coordinator.continueAfterRest() }
    )

    public init(coordinator: SessionCoordinator, makeRestWindow: (() -> NSPanel)? = nil) {
        self.makeRestWindow = makeRestWindow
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
            self?.refresh(with: status)
        }
        updateStatusItem(with: coordinator.status)
        rebuildMenu()
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    public func applicationDidChangeScreenParameters(_ notification: Notification) {
        restScreenLock.updateScreens()
        if restWindow?.level == RestScreenLock.panelLevel {
            restWindow?.center()
        }
    }

    public func applicationWillTerminate(_ notification: Notification) {
        restScreenLock.end()
        restWindow?.orderOut(nil)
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
        guard restWindow?.level != RestScreenLock.panelLevel else { return }
        if settingsWindow == nil {
            let window = Self.makeSettingsWindow(coordinator: coordinator)
            window.onClose = { [weak self] in
                self?.settingsPresentationPending = false
                self?.settingsWindow = nil
                self?.updateActivationPolicy()
            }
            settingsWindow = window
        }
        settingsPresentationPending = true
        // Выводим окно после завершения обработки команды меню строки состояния.
        DispatchQueue.main.async { [weak self] in
            guard let self, settingsPresentationPending, let settingsWindow else { return }
            updateActivationPolicy()
            let application = NSApplication.shared
            application.unhide(nil)
            if settingsWindow.isMiniaturized { settingsWindow.deminiaturize(nil) }
            settingsWindow.orderFrontRegardless()
            application.activate()
            if application.isActive { presentPendingSettings() }
        }
    }

    public func applicationDidBecomeActive(_ notification: Notification) {
        presentPendingSettings()
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard settingsWindow != nil, !restWasShown else { return true }
        showSettings()
        return false
    }

    private func presentPendingSettings() {
        guard settingsPresentationPending, let settingsWindow else { return }
        settingsPresentationPending = false
        settingsWindow.deminiaturize(nil)
        settingsWindow.makeKeyAndOrderFront(nil)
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
        NSApplication.shared.activate()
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

    private func refresh(with status: SessionStatus) {
        if status.stage == .rest, status.remainingSeconds == 0, coordinator.reconcileExpiredRest() {
            return
        }
        updateStatusItem(with: status)
        guard let makeRestWindow else { return }
        let activeRest = status.stage == .rest && (status.remainingSeconds ?? 0) > 0
        let waiting = status.stage == .awaitingConfirmation
        if !waiting { dismissedRestConfirmation = false }
        let showedActiveRest = wasShowingActiveRest
        wasShowingActiveRest = activeRest
        if !activeRest {
            restScreenLock.end()
            restWindow?.level = .normal
        }
        guard activeRest || (waiting && coordinator.completedRest && !dismissedRestConfirmation) else {
            restWindow?.orderOut(nil)
            if restWasShown {
                restWasShown = false
                updateActivationPolicy()
            }
            return
        }
        let panel = restWindow ?? makeRestWindow()
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if activeRest {
            panel.level = RestScreenLock.panelLevel
        }
        restWindow = panel
        let isBreak =
            status.restNumber == coordinator.programSettings.longBreakAfter
            && status.restNumber != nil
        let seconds = Int(ceil(status.remainingSeconds ?? 0))
        let title = waiting ? "Отдых завершён" : (isBreak ? "Перерыв" : "Отдых")
        panel.contentView = NSHostingView(
            rootView:
                VStack(spacing: 16) {
                    Text(title).font(.title)
                    Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
                        .font(.largeTitle.monospacedDigit())
                    if !waiting {
                        Text("Время передохнуть. Встаньте, потянитесь или посмотрите вдаль.")
                        if isBreak {
                            Text("Это хорошее время для обеденного перерыва")
                        }
                    }
                    Button("Продолжить") { [weak self] in
                        self?.coordinator.continueAfterRest()
                    }
                    .disabled(!waiting)
                }
                .onExitCommand { [weak self] in self?.dismissRestConfirmation() }
                .multilineTextAlignment(.center)
                .padding(24)
                .frame(width: 420, height: 240)
        )
        if !restWasShown || (waiting && showedActiveRest) {
            restWasShown = true
            updateActivationPolicy()
            NSApplication.shared.activate()
            panel.makeKeyAndOrderFront(nil)
        }
        if activeRest { restScreenLock.begin() }
    }

    private func dismissRestConfirmation() {
        let status = coordinator.status
        guard status.stage == .awaitingConfirmation else { return }
        dismissedRestConfirmation = true
        refresh(with: status)
    }

    private func updateActivationPolicy() {
        let application = NSApplication.shared
        let policy: NSApplication.ActivationPolicy = restWasShown || settingsWindow != nil ? .regular : .accessory
        guard application.activationPolicy() != policy, application.setActivationPolicy(policy) else { return }
        if policy == .regular,
            let iconFile = Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String,
            let iconURL = Bundle.main.url(forResource: iconFile, withExtension: nil),
            let icon = NSImage(contentsOf: iconURL)
        {
            application.applicationIconImage = icon
        }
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
        window.title = "Workday Rhythm"
        window.isReleasedWhenClosed = false
        window.delegate = window
        let content = NSHostingView(
            rootView: SettingsPreviewView(
                coordinator: coordinator, selection: window.selection, close: { [weak window] in window?.close() }
            ))
        // Высота окна выводится из полного предпочтительного размера SwiftUI-содержимого.
        content.sizingOptions = [.intrinsicContentSize]
        window.contentView = content
        window.installPanels()
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        window.updateSizeLimits(screenFrame: screenFrame)
        window.center()
        return window
    }

}
