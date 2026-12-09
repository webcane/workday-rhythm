import Foundation
import Program
import XCTest

final class AlertSettingsTests: XCTestCase {
    func testDefaultsAndCodableRoundTrip() throws {
        XCTAssertFalse(AlertSettings.initial.morningNotificationsEnabled)
        let enabled = AlertSettings(morningNotificationsEnabled: true)
        let data = try JSONEncoder().encode(enabled)
        XCTAssertEqual(try JSONDecoder().decode(AlertSettings.self, from: data), enabled)
        XCTAssertThrowsError(try JSONDecoder().decode(AlertSettings.self, from: Data("{}".utf8)))
    }
}
