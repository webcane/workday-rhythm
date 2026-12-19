import ServiceManagement
import XCTest

@testable import Presentation

@MainActor
private final class TestLoginItemRegistration: LoginItemRegistering {
    var status: SMAppService.Status = .notRegistered
    var failure: Error?
    var needsApproval = false
    var openedSettings = false

    func register() throws {
        if let failure { throw failure }
        status = needsApproval ? .requiresApproval : .enabled
    }

    func unregister() throws {
        if let failure { throw failure }
        status = .notRegistered
    }

    func openSystemSettings() {
        openedSettings = true
    }
}

@MainActor
final class LoginItemSettingsTests: XCTestCase {
    func testChangesApplyImmediatelyAndRefreshReadsSystemState() {
        let registration = TestLoginItemRegistration()
        let settings = LoginItemSettings(registration: registration)

        settings.setEnabled(true)
        XCTAssertTrue(settings.isEnabled)
        XCTAssertEqual(registration.status, .enabled)

        registration.status = .notRegistered
        settings.refresh()
        XCTAssertFalse(settings.isEnabled)

        settings.setEnabled(true)
        settings.setEnabled(false)
        XCTAssertEqual(registration.status, .notRegistered)
        XCTAssertFalse(settings.isEnabled)
    }

    func testApprovalOffersSystemSettingsAndDoesNotShowEnabled() {
        let registration = TestLoginItemRegistration()
        registration.needsApproval = true
        let settings = LoginItemSettings(registration: registration)

        settings.setEnabled(true)
        XCTAssertTrue(settings.requiresApproval)
        XCTAssertFalse(settings.isEnabled)
        settings.openSystemSettings()
        XCTAssertTrue(registration.openedSettings)

        registration.status = .enabled
        settings.refresh()
        XCTAssertTrue(settings.isEnabled)
        XCTAssertFalse(settings.requiresApproval)
    }

    func testFailureShowsReasonAndPreservesActualState() {
        let registration = TestLoginItemRegistration()
        registration.status = .enabled
        registration.failure = NSError(domain: "Test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Отказ"])
        let settings = LoginItemSettings(registration: registration)

        settings.setEnabled(false)
        XCTAssertTrue(settings.isEnabled)
        XCTAssertTrue(settings.errorMessage?.contains("Отказ") == true)

        registration.failure = nil
        settings.setEnabled(false)
        XCTAssertFalse(settings.isEnabled)
        XCTAssertNil(settings.errorMessage)
    }
}
