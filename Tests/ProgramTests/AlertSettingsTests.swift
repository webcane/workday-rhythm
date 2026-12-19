import Foundation
import Program
import XCTest

final class AlertSettingsTests: XCTestCase {
    func testDefaultsAndCodableRoundTrip() throws {
        XCTAssertFalse(AlertSettings.initial.morningNotificationsEnabled)
        XCTAssertTrue(AlertSettings.initial.pausedTimerReminderEnabled)
        XCTAssertEqual(AlertSettings.initial.pausedTimerReminderIdleMinutes, 1)
        XCTAssertEqual(AlertSettings.initial.pausedTimerReminderAfterReturnMinutes, 1)
        let enabled = AlertSettings(
            morningNotificationsEnabled: true, pausedTimerReminderEnabled: false,
            pausedTimerReminderIdleMinutes: 3, pausedTimerReminderAfterReturnMinutes: 7)
        let data = try JSONEncoder().encode(enabled)
        XCTAssertEqual(try JSONDecoder().decode(AlertSettings.self, from: data), enabled)
        XCTAssertThrowsError(try JSONDecoder().decode(AlertSettings.self, from: Data("{}".utf8)))
    }

    func testLegacySettingsKeepMorningPreferenceAndEnableReminder() throws {
        let legacy = Data(#"{"morningNotificationsEnabled":false}"#.utf8)
        let settings = try JSONDecoder().decode(AlertSettings.self, from: legacy)
        XCTAssertEqual(settings, AlertSettings(morningNotificationsEnabled: false))
        XCTAssertTrue(settings.pausedTimerReminderEnabled)
        XCTAssertEqual(settings.pausedTimerReminderIdleMinutes, 1)
        XCTAssertEqual(settings.pausedTimerReminderAfterReturnMinutes, 1)
    }

    func testInvalidReminderMinutesFallBackToOneMinute() throws {
        let payload = Data(
            #"{"morningNotificationsEnabled":true,"pausedTimerReminderEnabled":false,"pausedTimerReminderIdleMinutes":0,"pausedTimerReminderAfterReturnMinutes":11}"#
                .utf8)
        let settings = try JSONDecoder().decode(AlertSettings.self, from: payload)
        XCTAssertTrue(settings.morningNotificationsEnabled)
        XCTAssertFalse(settings.pausedTimerReminderEnabled)
        XCTAssertEqual(settings.pausedTimerReminderIdleMinutes, 1)
        XCTAssertEqual(settings.pausedTimerReminderAfterReturnMinutes, 1)
    }

    func testMalformedReminderMinutesRejectWholePayload() throws {
        let payload = Data(
            #"{"morningNotificationsEnabled":true,"pausedTimerReminderIdleMinutes":"минута"}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(AlertSettings.self, from: payload))
    }
}
