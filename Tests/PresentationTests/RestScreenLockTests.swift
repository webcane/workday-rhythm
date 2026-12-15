import AppKit
import XCTest

@testable import Presentation

final class RestScreenLockTests: XCTestCase {
    @MainActor
    func testEndingLockClosesCoversAndScreenChangesDoNotBringThemBack() throws {
        guard !NSScreen.screens.isEmpty else { throw XCTSkip("Для проверки нужен экран AppKit.") }
        let application = NSApplication.shared
        let previousOptions = application.presentationOptions
        let existingWindows = Set(application.windows.map(ObjectIdentifier.init))
        let lock = RestScreenLock()
        defer { lock.end() }

        lock.begin()
        let covers = application.windows.filter { !existingWindows.contains(ObjectIdentifier($0)) }
        XCTAssertEqual(covers.count, NSScreen.screens.count)
        XCTAssertTrue(covers.allSatisfy(\.isVisible))

        lock.end()
        lock.updateScreens()
        lock.end()

        XCTAssertEqual(application.presentationOptions, previousOptions)
        XCTAssertFalse(covers.contains(where: \.isVisible))
        XCTAssertFalse(
            application.windows.contains {
                !existingWindows.contains(ObjectIdentifier($0)) && $0.isVisible
            })
    }
}
