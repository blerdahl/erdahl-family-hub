import XCTest
@testable import ErdahlFamilyHub

final class ScheduleCalendarSettingsTests: XCTestCase {
    func testChoicesSurviveANewSettingsObject() async {
        let suite = "ScheduleCalendarSettingsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)
        XCTAssertNotNil(defaults)
        defaults?.removePersistentDomain(forName: suite)
        defer { defaults?.removePersistentDomain(forName: suite) }
        guard let defaults else { return }

        await MainActor.run {
            let settings = HubSettings(defaults: defaults)
            XCTAssertEqual(settings.scheduleCalendarChoices, .unset)

            let saved = ScheduleCalendarPolicy.reconcile(.unset, calendars: [
                ScheduleCalendarSnapshot(id: "home", title: "Home", isBirthdayCalendar: false, allowsModifications: true),
                ScheduleCalendarSnapshot(id: "us", title: "US Holidays", isBirthdayCalendar: false, allowsModifications: false),
            ])
            settings.setScheduleCalendarChoices(saved)

            let reloaded = HubSettings(defaults: defaults)
            XCTAssertEqual(reloaded.scheduleCalendarChoices, saved)
            XCTAssertTrue(reloaded.isScheduleCalendarEnabled("home"))
            XCTAssertFalse(reloaded.isScheduleCalendarEnabled("us"))
        }
    }
}
