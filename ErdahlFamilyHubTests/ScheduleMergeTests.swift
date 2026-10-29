import XCTest
@testable import ErdahlFamilyHub

final class ScheduleMergeTests: XCTestCase {
    func testMergesEventsFromEverySelectedCalendar() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let merged = ScheduleEventMerger.merge([
            record(title: "Soccer", start: start, end: start.addingTimeInterval(3600), calendarID: "ben", calendarTitle: "Ben"),
            record(title: "Work", start: start.addingTimeInterval(7200), end: start.addingTimeInterval(10800), calendarID: "jordyn", calendarTitle: "Jordyn"),
        ])

        XCTAssertEqual(merged.map(\.record.title), ["Soccer", "Work"])
        XCTAssertEqual(merged.map { $0.calendars.map(\.id) }, [["ben"], ["jordyn"]])
    }

    func testDedupesSameTitleStartAndEndAcrossCalendars() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = start.addingTimeInterval(3600)
        let merged = ScheduleEventMerger.merge([
            record(
                title: "Dentist",
                start: start,
                end: end,
                calendarID: "jordyn",
                calendarTitle: "Jordyn",
                allowsModifications: false,
                occurrenceID: "jordyn-row",
                calendarItemIdentifier: "jordyn-item",
                location: "",
                notes: "Bring the card"
            ),
            record(
                title: "  dentist ",
                start: start,
                end: end,
                calendarID: "ben",
                calendarTitle: "Ben",
                allowsModifications: true,
                occurrenceID: "ben-row",
                calendarItemIdentifier: "ben-item",
                location: "Clinic",
                notes: ""
            ),
        ])

        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].calendars.map(\.title), ["Ben", "Jordyn"])
        XCTAssertEqual(merged[0].record.calendarID, "ben")
        XCTAssertEqual(merged[0].record.occurrenceID, "ben-row")
        XCTAssertEqual(merged[0].record.calendarItemIdentifier, "ben-item")
        XCTAssertEqual(merged[0].record.title, "  dentist ")
        XCTAssertEqual(merged[0].record.location, "Clinic")
        XCTAssertEqual(merged[0].record.notes, "Bring the card")
    }

    func testDoesNotDedupeDifferentTitleStartOrEnd() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let hour = start.addingTimeInterval(3600)
        let events = ScheduleEventMerger.merge([
            record(title: "Soccer", start: start, end: hour, calendarID: "ben", calendarTitle: "Ben"),
            record(title: "Soccer practice", start: start, end: hour, calendarID: "jordyn", calendarTitle: "Jordyn"),
            record(title: "Soccer", start: hour, end: hour.addingTimeInterval(3600), calendarID: "jordyn", calendarTitle: "Jordyn"),
            record(title: "Soccer", start: start, end: hour.addingTimeInterval(60), calendarID: "home", calendarTitle: "Home"),
        ])

        XCTAssertEqual(events.count, 4)
    }

    func testSameCalendarIsListedOnce() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let merged = ScheduleEventMerger.merge([
            record(title: "Nap", start: start, end: start.addingTimeInterval(600), calendarID: "home", calendarTitle: "Home"),
            record(title: "Nap", start: start, end: start.addingTimeInterval(600), calendarID: "home", calendarTitle: "Home"),
        ])

        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].calendars.map(\.id), ["home"])
    }

    func testKeepsFirstSeenOrderForDistinctEvents() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let titles = ScheduleEventMerger.merge([
            record(title: "Later", start: start.addingTimeInterval(10), end: start.addingTimeInterval(20), calendarID: "a", calendarTitle: "A"),
            record(title: "Earlier", start: start, end: start.addingTimeInterval(5), calendarID: "b", calendarTitle: "B"),
        ]).map(\.record.title)

        XCTAssertEqual(titles, ["Later", "Earlier"])
    }

    func testFirstRunSkipsBirthdaysAndReadOnlyHolidays() {
        let choices = ScheduleCalendarPolicy.reconcile(.unset, calendars: [
            snapshot("ben", "Ben", writable: true),
            snapshot("jordyn", "Jordyn", writable: true),
            snapshot("google", "Jordyn Gmail", writable: false),
            snapshot("trips", "Family Holidays", writable: true),
            snapshot("us", "US Holidays", writable: false),
            snapshot("birthdays", "Birthdays", birthday: true, writable: false),
            snapshot("named", "Birthdays", writable: true),
        ])

        XCTAssertTrue(choices.isReady)
        XCTAssertEqual(choices.enabledIDs, Set(["ben", "jordyn", "google", "trips"]))
    }

    func testNewCalendarIsIncludedUnlessItIsHolidayOrBirthday() {
        var choices = ScheduleCalendarPolicy.reconcile(.unset, calendars: [
            snapshot("ben", "Ben", writable: true),
        ])
        choices.enabledIDs.remove("ben")

        let updated = ScheduleCalendarPolicy.reconcile(choices, calendars: [
            snapshot("ben", "Ben", writable: true),
            snapshot("jordyn", "Jordyn", writable: false),
            snapshot("canada", "Canada Holidays", writable: false),
            snapshot("days", "Birthdays", birthday: true, writable: false),
        ])

        XCTAssertFalse(updated.enabledIDs.contains("ben"))
        XCTAssertTrue(updated.enabledIDs.contains("jordyn"))
        XCTAssertFalse(updated.enabledIDs.contains("canada"))
        XCTAssertFalse(updated.enabledIDs.contains("days"))
    }

    func testRemovedCalendarKeepsItsChoiceWhenItReturns() {
        var choices = ScheduleCalendarPolicy.reconcile(.unset, calendars: [
            snapshot("jordyn", "Jordyn", writable: true),
            snapshot("us", "US Holidays", writable: false),
        ])
        choices.enabledIDs.remove("jordyn")
        choices.enabledIDs.insert("us")

        let missing = ScheduleCalendarPolicy.reconcile(choices, calendars: [
            snapshot("ben", "Ben", writable: true),
        ])
        let returned = ScheduleCalendarPolicy.reconcile(missing, calendars: [
            snapshot("ben", "Ben", writable: true),
            snapshot("jordyn", "Jordyn", writable: true),
            snapshot("us", "US Holidays", writable: false),
        ])

        XCTAssertTrue(returned.enabledIDs.contains("ben"))
        XCTAssertFalse(returned.enabledIDs.contains("jordyn"))
        XCTAssertTrue(returned.enabledIDs.contains("us"))
    }

    func testShowAllAndHideHolidays() {
        let calendars = [
            snapshot("ben", "Ben", writable: true),
            snapshot("us", "US Holidays", writable: false),
            snapshot("birthdays", "Birthdays", birthday: true, writable: false),
        ]
        let shown = ScheduleCalendarPolicy.enablingAll(.unset, calendars: calendars)
        XCTAssertEqual(shown.enabledIDs, Set(["ben", "us", "birthdays"]))

        let hidden = ScheduleCalendarPolicy.hidingHolidaysAndBirthdays(shown, calendars: calendars)
        XCTAssertEqual(hidden.enabledIDs, Set(["ben"]))

        var withoutBen = shown
        withoutBen.enabledIDs.remove("ben")
        let stillHidden = ScheduleCalendarPolicy.hidingHolidaysAndBirthdays(withoutBen, calendars: calendars)
        XCTAssertTrue(stillHidden.enabledIDs.isEmpty)
    }

    func testReconcileIsIdempotent() {
        let calendars = [
            snapshot("ben", "Ben", writable: true),
            snapshot("us", "Holidays", writable: false),
        ]
        let once = ScheduleCalendarPolicy.reconcile(.unset, calendars: calendars)
        let twice = ScheduleCalendarPolicy.reconcile(once, calendars: calendars)
        XCTAssertEqual(once, twice)
    }

    func testTurningEveryCalendarOffStaysOff() {
        var choices = ScheduleCalendarPolicy.reconcile(.unset, calendars: [
            snapshot("ben", "Ben", writable: true),
            snapshot("jordyn", "Jordyn", writable: true),
        ])
        choices.enabledIDs = []
        let again = ScheduleCalendarPolicy.reconcile(choices, calendars: [
            snapshot("ben", "Ben", writable: true),
            snapshot("jordyn", "Jordyn", writable: true),
        ])
        XCTAssertTrue(again.enabledIDs.isEmpty)
        XCTAssertTrue(again.isReady)
    }

    private func snapshot(
        _ id: String,
        _ title: String,
        birthday: Bool = false,
        writable: Bool
    ) -> ScheduleCalendarSnapshot {
        ScheduleCalendarSnapshot(
            id: id,
            title: title,
            isBirthdayCalendar: birthday,
            allowsModifications: writable
        )
    }

    private func record(
        title: String,
        start: Date,
        end: Date,
        calendarID: String,
        calendarTitle: String,
        allowsModifications: Bool = true,
        occurrenceID: String? = nil,
        calendarItemIdentifier: String? = nil,
        location: String = "",
        notes: String = ""
    ) -> ScheduleEventRecord {
        ScheduleEventRecord(
            occurrenceID: occurrenceID ?? "\(calendarID)-row",
            calendarItemIdentifier: calendarItemIdentifier ?? "\(calendarID)-item",
            title: title,
            location: location,
            notes: notes,
            start: start,
            end: end,
            isAllDay: false,
            calendarID: calendarID,
            calendarTitle: calendarTitle,
            isRecurring: false,
            allowsModifications: allowsModifications
        )
    }
}
