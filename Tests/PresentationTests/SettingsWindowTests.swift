import AppKit
import MacIntegration
import SessionCoordinator
import SettingsStore
import SwiftUI
import XCTest

@testable import Presentation

final class SettingsWindowTests: XCTestCase {
    @MainActor
    func testToolbarSwitchesPanelsInSameWindow() throws {
        let application = NSApplication.shared
        let window = makeSettingsWindow()
        let initialHeight = window.frame.height
        XCTAssertEqual(window.toolbar?.items.map(\.label), ["Расписание", "Сигналы"])
        try toggleRanges(in: window)
        XCTAssertEqual(window.selection.panel, .ranges)
        let items = try XCTUnwrap(window.toolbar?.items)
        let signals = try XCTUnwrap(items.first { $0.label == "Сигналы" })
        let ranges = try XCTUnwrap(items.first { $0.label == "Диапазоны" })
        let program = try XCTUnwrap(items.first { $0.label == "Расписание" })
        XCTAssertEqual(window.toolbar?.selectedItemIdentifier, ranges.itemIdentifier)
        XCTAssertTrue(application.sendAction(try XCTUnwrap(signals.action), to: signals.target, from: signals))
        XCTAssertEqual(window.selection.panel, .signals)
        XCTAssertEqual(window.toolbar?.selectedItemIdentifier, signals.itemIdentifier)
        XCTAssertEqual(window.frame.height, initialHeight)
        XCTAssertTrue(application.sendAction(try XCTUnwrap(ranges.action), to: ranges.target, from: ranges))
        XCTAssertEqual(window.selection.panel, .ranges)
        XCTAssertEqual(window.toolbar?.selectedItemIdentifier, ranges.itemIdentifier)
        XCTAssertEqual(window.frame.height, initialHeight)
        XCTAssertTrue(application.sendAction(try XCTUnwrap(program.action), to: program.target, from: program))
        XCTAssertEqual(window.toolbar?.selectedItemIdentifier, program.itemIdentifier)
        XCTAssertTrue(window.contentView is NSHostingView<SettingsPreviewView>)
        try toggleRanges(in: window)
        XCTAssertEqual(window.toolbar?.items.map(\.label), ["Расписание", "Сигналы"])
        try toggleRanges(in: window)
        XCTAssertEqual(window.selection.panel, .ranges)
        XCTAssertTrue(application.sendAction(try XCTUnwrap(program.action), to: program.target, from: program))
        XCTAssertEqual(window.selection.panel, .schedule)
        XCTAssertEqual(window.toolbar?.items.map(\.label), ["Диапазоны", "Расписание", "Сигналы"])
        try toggleRanges(in: window)
        XCTAssertEqual(window.selection.panel, .schedule)
        XCTAssertEqual(window.toolbar?.selectedItemIdentifier, program.itemIdentifier)
        try toggleRanges(in: window)
        window.close()
        let reopenedWindow = makeSettingsWindow()
        XCTAssertEqual(reopenedWindow.toolbar?.items.map(\.label), ["Расписание", "Сигналы"])
        XCTAssertEqual(reopenedWindow.selection.panel, .schedule)
    }

    @MainActor
    func testKeyboardSwitchesOnlyVisibleTabs() throws {
        _ = NSApplication.shared
        let window = makeSettingsWindow()

        func pressTab(_ modifiers: NSEvent.ModifierFlags) throws {
            let event = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: modifiers,
                    timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
            window.sendEvent(event)
        }

        try pressTab(.control)
        XCTAssertEqual(window.selection.panel, .signals)
        try pressTab([.control, .shift])
        XCTAssertEqual(window.selection.panel, .schedule)
        try toggleRanges(in: window)
        try pressTab([.control, .shift])
        XCTAssertEqual(window.selection.panel, .signals)
        try pressTab(.control)
        XCTAssertEqual(window.selection.panel, .ranges)
        XCTAssertEqual(window.toolbar?.selectedItemIdentifier, window.toolbar?.items.first?.itemIdentifier)
    }

    @MainActor
    func testOptionClickSignalsTogglesHiddenReminderThresholds() throws {
        let application = NSApplication.shared
        let window = makeSettingsWindow()
        XCTAssertFalse(window.selection.showsReminderThresholds)
        let signals = try XCTUnwrap(window.toolbar?.items.first { $0.label == "Сигналы" })

        window.selectPanel(signals, event: clickEvent(in: window, modifiers: .option))
        XCTAssertEqual(window.selection.panel, .signals)
        XCTAssertTrue(window.selection.showsReminderThresholds)

        window.selectPanel(signals, event: clickEvent(in: window, modifiers: []))
        XCTAssertEqual(window.selection.panel, .signals)
        XCTAssertTrue(window.selection.showsReminderThresholds)

        window.selectPanel(signals, event: clickEvent(in: window, modifiers: .option))
        XCTAssertEqual(window.selection.panel, .signals)
        XCTAssertFalse(window.selection.showsReminderThresholds)

        XCTAssertTrue(application.sendAction(try XCTUnwrap(signals.action), to: signals.target, from: signals))
        XCTAssertEqual(window.selection.panel, .signals)
        XCTAssertFalse(window.selection.showsReminderThresholds)

        window.selectPanel(signals, event: clickEvent(in: window, modifiers: .option))
        XCTAssertTrue(window.selection.showsReminderThresholds)
        let reopened = makeSettingsWindow()
        XCTAssertFalse(reopened.selection.showsReminderThresholds)
        XCTAssertEqual(reopened.selection.panel, .schedule)
    }

    @MainActor
    func testHiddenReminderThresholdsReserveLayoutSpace() {
        func height(showsReminderThresholds: Bool, thresholds: PausedTimerReminderDraft) -> CGFloat {
            let view = SignalSettingsView(
                enabled: .constant(false), loginItem: LoginItemSettings(),
                reminderEnabled: .constant(true), reminderThresholds: .constant(thresholds),
                showsReminderThresholds: showsReminderThresholds)
            return NSHostingView(
                rootView: view.frame(width: SettingsWindow.preferredContentWidth)
            ).fittingSize.height
        }

        let valid = PausedTimerReminderDraft(idleMinutes: "3", afterReturnMinutes: "5")
        let invalid = PausedTimerReminderDraft(idleMinutes: "", afterReturnMinutes: "11")
        let hiddenHeight = height(showsReminderThresholds: false, thresholds: valid)
        XCTAssertEqual(
            height(showsReminderThresholds: true, thresholds: valid), hiddenHeight, accuracy: 0.5)
        XCTAssertEqual(
            height(showsReminderThresholds: true, thresholds: invalid), hiddenHeight, accuracy: 0.5)
        XCTAssertEqual(
            height(showsReminderThresholds: false, thresholds: invalid), hiddenHeight, accuracy: 0.5)
    }

    @MainActor
    private func clickEvent(in window: SettingsWindow, modifiers: NSEvent.ModifierFlags) -> NSEvent? {
        NSEvent.mouseEvent(
            with: .leftMouseUp, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
    }

    @MainActor
    func testSettingsWindowHostsInteractiveFormAndUsesContentHeight() {
        _ = NSApplication.shared
        let window = makeSettingsWindow()

        XCTAssertTrue(window.contentView is NSHostingView<SettingsPreviewView>)
        XCTAssertFalse(window.styleMask.contains(.resizable))
        XCTAssertEqual(window.contentMinSize.width, 720)
        XCTAssertGreaterThan(window.frame.height, 0)
        XCTAssertFalse(window.isReleasedWhenClosed)
        XCTAssertEqual(
            (window.contentView as? NSHostingView<SettingsPreviewView>)?.sizingOptions,
            [.intrinsicContentSize]
        )
    }
    @MainActor
    func testWindowFitsSupportedAvailableScreenAreas() {
        _ = NSApplication.shared
        let window = makeSettingsWindow()
        // 3456 × 2234 физических пикселей при Retina 2x — 1728 × 1117 pt.
        for screenHeight: CGFloat in [1117, 900, 600] {
            window.updateSizeLimits(screenFrame: NSRect(x: 0, y: 0, width: 1728, height: screenHeight))
            XCTAssertLessThanOrEqual(window.frame.height, screenHeight)
            XCTAssertEqual(window.maxSize, window.minSize)
            XCTAssertLessThanOrEqual(window.minSize.height, window.maxSize.height)
        }
        let minimumArea = NSRect(x: 100, y: 50, width: 800, height: 600)
        window.updateSizeLimits(screenFrame: minimumArea)
        XCTAssertTrue(minimumArea.contains(window.frame))
        print("Settings window required available area: \(window.frame.size) pt")
    }

    @MainActor
    func testCurrentFormUsesFullPreferredHeightWithoutReachingScreenLimit() throws {
        _ = NSApplication.shared
        let window = makeSettingsWindow()
        let screenHeight: CGFloat = 1117

        window.updateSizeLimits(screenFrame: NSRect(x: 0, y: 0, width: 1728, height: screenHeight))

        let content = try XCTUnwrap(window.contentView)
        let preferredFrameHeight = window.frameRect(
            forContentRect: NSRect(
                x: 0,
                y: 0,
                width: SettingsWindow.preferredContentWidth,
                height: content.fittingSize.height
            )
        ).height
        XCTAssertEqual(window.frame.height, preferredFrameHeight, accuracy: 0.5)
        XCTAssertLessThan(window.frame.height, floor(screenHeight / 2))
    }

    @MainActor
    func testSmallResizeIsRejectedEvenIfHostingResetsWindowMinimum() throws {
        _ = NSApplication.shared
        let window = makeSettingsWindow()
        window.updateSizeLimits(screenFrame: NSRect(x: 0, y: 0, width: 1728, height: 1050))
        let originalSize = window.frame.size
        window.contentView?.layoutSubtreeIfNeeded()

        // Auto Layout/hosting могут пересчитать свойства NSWindow после показа.
        window.contentMinSize = .zero
        window.minSize = .zero
        let delegateSize = try XCTUnwrap(window.delegate?.windowWillResize?(window, to: NSSize(width: 100, height: 60)))
        XCTAssertEqual(delegateSize.width, originalSize.width, accuracy: 0.5)
        XCTAssertEqual(delegateSize.height, originalSize.height, accuracy: 0.5)

        window.setFrame(NSRect(x: 0, y: 0, width: 100, height: 60), display: false)
        XCTAssertEqual(window.frame.width, originalSize.width, accuracy: 0.5)
        XCTAssertEqual(window.frame.height, originalSize.height, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(window.frame.width, 720)
    }

    @MainActor
    func testAllPanelsAndActionsFitAtMinimumAreaWithTwoAssignments() throws {
        let application = NSApplication.shared
        let suite = "SettingsWindowTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let coordinator = SessionCoordinator(
            settings: SettingsStore(defaults: defaults), integration: TestMacIntegration())
        try coordinator.saveSettings(
            .init(
                startMinutes: 540, dayHours: 8, focusMinutes: 40, restMinutes: 20,
                longBreakMinutes: 60, longBreakAfter: 2,
                otherOverrides: [.init(afterFocusNumber: 4, durationMinutes: 40)]),
            rules: coordinator.dailyProgramRules, morningNotifications: false)
        let window = AppShell.makeSettingsWindow(coordinator: coordinator)
        try toggleRanges(in: window)
        let visibleFrame = NSRect(x: 0, y: 0, width: 800, height: 600)
        window.updateSizeLimits(screenFrame: visibleFrame)
        let content = try XCTUnwrap(window.contentView)
        let toolbar = try XCTUnwrap(window.toolbar)
        XCTAssertEqual(toolbar.items.map(\.label), ["Диапазоны", "Расписание", "Сигналы"])
        for tab in toolbar.items {
            XCTAssertTrue(application.sendAction(try XCTUnwrap(tab.action), to: tab.target, from: tab))
            content.layoutSubtreeIfNeeded()
            XCTAssertEqual(toolbar.selectedItemIdentifier, tab.itemIdentifier)
            XCTAssertLessThanOrEqual(content.fittingSize.height, content.bounds.height + 0.5, tab.label)
            XCTAssertLessThanOrEqual(content.fittingSize.width, content.bounds.width + 0.5, tab.label)
            XCTAssertTrue(visibleFrame.contains(window.frame))
        }
    }

    @MainActor
    func testSettingsHeightReservesSpaceForRangeAndScheduleErrors() {
        let rules = SessionCoordinator.defaultDailyProgramRules
        let ranges = RangeSettingsDraft(rules: rules)
        let valid = DailyProgramDraft(rules: rules)
        var invalid = valid
        invalid.startMinutes = 360
        invalid.focusMinutes = 1
        invalid.restMinutes = 1
        invalid.longBreakMinutes = 1
        invalid.longBreakAfter = nil
        invalid.requiresBreakPosition = true
        var invalidRanges = ranges
        for index in invalidRanges.rows.indices {
            invalidRanges.rows[index].step = "0"
            invalidRanges.rows[index].updateScale()
        }

        func height(
            _ draft: DailyProgramDraft, ranges: RangeSettingsDraft, showsRanges: Bool,
            scheduleError: String? = nil, saveError: String? = nil
        ) -> CGFloat {
            NSHostingView(
                rootView: DailyProgramView(
                    draft: .constant(draft), endTime: "17:00",
                    breakOptions: SessionCoordinator.longBreakOptions(for: draft.optionsRequest),
                    ranges: .constant(ranges), showsRanges: showsRanges, scheduleError: scheduleError,
                    validatesScheduleExternally: true, saveError: saveError, save: {}, cancel: {}
                ).frame(width: SettingsWindow.preferredContentWidth)
            ).fittingSize.height
        }

        let initialHeight = height(valid, ranges: ranges, showsRanges: false)
        for showsRanges in [true, false] {
            XCTAssertEqual(
                height(
                    invalid, ranges: ranges, showsRanges: showsRanges, scheduleError: "Выберите начало дня по шкале."),
                initialHeight, accuracy: 0.5)
        }
        XCTAssertEqual(
            height(valid, ranges: invalidRanges, showsRanges: true, saveError: "Не удалось сохранить программу."),
            initialHeight, accuracy: 0.5)
        XCTAssertLessThan(initialHeight, 540)
    }

    @MainActor
    private func toggleRanges(in window: SettingsWindow) throws {
        let program = try XCTUnwrap(window.toolbar?.items.first { $0.label == "Расписание" })
        let event = try XCTUnwrap(
            NSEvent.mouseEvent(
                with: .leftMouseUp, location: .zero, modifierFlags: .option, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
        window.selectPanel(program, event: event)
    }

    @MainActor
    private func makeSettingsWindow() -> SettingsWindow {
        AppShell.makeSettingsWindow(
            coordinator: SessionCoordinator(settings: SettingsStore(), integration: TestMacIntegration()))
    }

}

@MainActor
private final class TestMacIntegration: MacIntegrating {
    func startObserving(_ handler: @escaping (MacSystemEvent) -> Void) {}
    func stopObserving() {}
    func scheduleBoundary(after seconds: TimeInterval, handler: @escaping () -> Void) {}
    func cancelScheduledBoundary() {}
}
