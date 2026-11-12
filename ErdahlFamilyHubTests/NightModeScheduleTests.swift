import XCTest
@testable import ErdahlFamilyHub

final class NightModeScheduleTests: XCTestCase {
    func testOnAndOffIgnoreTheClock() {
        XCTAssertTrue(NightModeSchedule.isActive(setting: .on, startHour: 22, endHour: 7))
        XCTAssertFalse(NightModeSchedule.isActive(setting: .off, startHour: 22, endHour: 7))
    }

    func testOvernightWindowWraps() {
        // 10 PM to 7 AM: active at 11 PM and 3 AM, not at noon or at 7 AM sharp.
        XCTAssertTrue(NightModeSchedule.isWithinWindow(hour: 23, startHour: 22, endHour: 7))
        XCTAssertTrue(NightModeSchedule.isWithinWindow(hour: 3, startHour: 22, endHour: 7))
        XCTAssertTrue(NightModeSchedule.isWithinWindow(hour: 22, startHour: 22, endHour: 7))
        XCTAssertFalse(NightModeSchedule.isWithinWindow(hour: 7, startHour: 22, endHour: 7))
        XCTAssertFalse(NightModeSchedule.isWithinWindow(hour: 12, startHour: 22, endHour: 7))
    }

    func testSameDayWindowDoesNotWrap() {
        // 9 AM to 5 PM: active mid-afternoon, not in the evening or at the boundary.
        XCTAssertTrue(NightModeSchedule.isWithinWindow(hour: 13, startHour: 9, endHour: 17))
        XCTAssertFalse(NightModeSchedule.isWithinWindow(hour: 17, startHour: 9, endHour: 17))
        XCTAssertFalse(NightModeSchedule.isWithinWindow(hour: 20, startHour: 9, endHour: 17))
    }

    func testEqualStartAndEndIsNeverAutoActive() {
        XCTAssertFalse(NightModeSchedule.isWithinWindow(hour: 22, startHour: 22, endHour: 22))
    }

    func testAutoFollowsTheConfiguredWindow() {
        let calendar = Calendar(identifier: .gregorian)
        let threeAM = calendar.date(bySettingHour: 3, minute: 0, second: 0, of: Date())!
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        XCTAssertTrue(NightModeSchedule.isActive(setting: .auto, now: threeAM, startHour: 22, endHour: 7, calendar: calendar))
        XCTAssertFalse(NightModeSchedule.isActive(setting: .auto, now: noon, startHour: 22, endHour: 7, calendar: calendar))
    }
}

final class HubSettingsNightModeTests: XCTestCase {
    func testNightModeSettingsSurviveANewSettingsObject() async {
        let suite = "HubSettingsNightModeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)
        XCTAssertNotNil(defaults)
        defaults?.removePersistentDomain(forName: suite)
        defer { defaults?.removePersistentDomain(forName: suite) }
        guard let defaults else { return }

        await MainActor.run {
            let settings = HubSettings(defaults: defaults)
            // Fresh-install default is Off (not Auto) — "3 AM mode" is
            // opt-in; a 22->6 Auto window is what Off switches to if later
            // turned on, but the dim palette itself starts out disabled.
            XCTAssertEqual(settings.nightModeSetting, .off)
            XCTAssertEqual(settings.nightModeStartHour, 22)
            XCTAssertEqual(settings.nightModeEndHour, 6)

            settings.setNightModeSetting(.on)
            settings.setNightModeHours(start: 21, end: 6)

            let reloaded = HubSettings(defaults: defaults)
            XCTAssertEqual(reloaded.nightModeSetting, .on)
            XCTAssertEqual(reloaded.nightModeStartHour, 21)
            XCTAssertEqual(reloaded.nightModeEndHour, 6)
        }
    }

    func testExistingAutoChoiceSurvivesTheNewOffDefault() async {
        // A user who already picked Auto before "3 AM mode" started
        // defaulting to Off should keep seeing Auto, not get silently
        // switched to Off — only a fresh install (nothing stored yet) gets
        // the new default.
        let suite = "HubSettingsNightModeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)
        defaults?.removePersistentDomain(forName: suite)
        defer { defaults?.removePersistentDomain(forName: suite) }
        guard let defaults else { return }

        await MainActor.run {
            let settings = HubSettings(defaults: defaults)
            settings.setNightModeSetting(.auto)

            let reloaded = HubSettings(defaults: defaults)
            XCTAssertEqual(reloaded.nightModeSetting, .auto)
        }
    }

    func testNightModeHoursAreClamped() async {
        let suite = "HubSettingsNightModeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)
        defaults?.removePersistentDomain(forName: suite)
        defer { defaults?.removePersistentDomain(forName: suite) }
        guard let defaults else { return }

        await MainActor.run {
            let settings = HubSettings(defaults: defaults)
            settings.setNightModeHours(start: -5, end: 99)
            XCTAssertEqual(settings.nightModeStartHour, 0)
            XCTAssertEqual(settings.nightModeEndHour, 23)
        }
    }
}
