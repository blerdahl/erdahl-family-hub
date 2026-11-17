import XCTest
@testable import ErdahlFamilyHub

final class ScheduleMergeTests: XCTestCase {
    func testMergesEventsFromEverySelectedCalendar() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let merged = ScheduleEventMerger.merge([
            record(title: "Soccer", start: start, end: start.addingTimeInterval(3600), calendarID: "alex", calendarTitle: "Alex"),
            record(title: "Work", start: start.addingTimeInterval(7200), end: start.addingTimeInterval(10800), calendarID: "sam", calendarTitle: "Sam"),
        ])

        XCTAssertEqual(merged.map(\.record.title), ["Soccer", "Work"])
        XCTAssertEqual(merged.map { $0.calendars.map(\.id) }, [["alex"], ["sam"]])
    }

    func testDedupesSameTitleStartAndEndAcrossCalendars() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = start.addingTimeInterval(3600)
        let merged = ScheduleEventMerger.merge([
            record(
                title: "Dentist",
                start: start,
                end: end,
                calendarID: "sam",
                calendarTitle: "Sam",
                allowsModifications: false,
                occurrenceID: "sam-row",
                calendarItemIdentifier: "sam-item",
                location: "",
                notes: "Bring the card"
            ),
            record(
                title: "  dentist ",
                start: start,
                end: end,
                calendarID: "alex",
                calendarTitle: "Alex",
                allowsModifications: true,
                occurrenceID: "alex-row",
                calendarItemIdentifier: "alex-item",
                location: "Clinic",
                notes: ""
            ),
        ])

        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].calendars.map(\.title), ["Alex", "Sam"])
        XCTAssertEqual(merged[0].record.calendarID, "alex")
        XCTAssertEqual(merged[0].record.occurrenceID, "alex-row")
        XCTAssertEqual(merged[0].record.calendarItemIdentifier, "alex-item")
        XCTAssertEqual(merged[0].record.title, "  dentist ")
        XCTAssertEqual(merged[0].record.location, "Clinic")
        XCTAssertEqual(merged[0].record.notes, "Bring the card")
    }

    func testDoesNotDedupeDifferentTitleStartOrEnd() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let hour = start.addingTimeInterval(3600)
        let events = ScheduleEventMerger.merge([
            record(title: "Soccer", start: start, end: hour, calendarID: "alex", calendarTitle: "Alex"),
            record(title: "Soccer practice", start: start, end: hour, calendarID: "sam", calendarTitle: "Sam"),
            record(title: "Soccer", start: hour, end: hour.addingTimeInterval(3600), calendarID: "sam", calendarTitle: "Sam"),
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
            snapshot("alex", "Alex", writable: true),
            snapshot("sam", "Sam", writable: true),
            snapshot("google", "Sam Gmail", writable: false),
            snapshot("trips", "Family Holidays", writable: true),
            snapshot("us", "US Holidays", writable: false),
            snapshot("birthdays", "Birthdays", birthday: true, writable: false),
            snapshot("named", "Birthdays", writable: true),
        ])

        XCTAssertTrue(choices.isReady)
        XCTAssertEqual(choices.enabledIDs, Set(["alex", "sam", "google", "trips"]))
    }

    func testNewCalendarIsIncludedUnlessItIsHolidayOrBirthday() {
        var choices = ScheduleCalendarPolicy.reconcile(.unset, calendars: [
            snapshot("alex", "Alex", writable: true),
        ])
        choices.enabledIDs.remove("alex")

        let updated = ScheduleCalendarPolicy.reconcile(choices, calendars: [
            snapshot("alex", "Alex", writable: true),
            snapshot("sam", "Sam", writable: false),
            snapshot("canada", "Canada Holidays", writable: false),
            snapshot("days", "Birthdays", birthday: true, writable: false),
        ])

        XCTAssertFalse(updated.enabledIDs.contains("alex"))
        XCTAssertTrue(updated.enabledIDs.contains("sam"))
        XCTAssertFalse(updated.enabledIDs.contains("canada"))
        XCTAssertFalse(updated.enabledIDs.contains("days"))
    }

    func testRemovedCalendarKeepsItsChoiceWhenItReturns() {
        var choices = ScheduleCalendarPolicy.reconcile(.unset, calendars: [
            snapshot("sam", "Sam", writable: true),
            snapshot("us", "US Holidays", writable: false),
        ])
        choices.enabledIDs.remove("sam")
        choices.enabledIDs.insert("us")

        let missing = ScheduleCalendarPolicy.reconcile(choices, calendars: [
            snapshot("alex", "Alex", writable: true),
        ])
        let returned = ScheduleCalendarPolicy.reconcile(missing, calendars: [
            snapshot("alex", "Alex", writable: true),
            snapshot("sam", "Sam", writable: true),
            snapshot("us", "US Holidays", writable: false),
        ])

        XCTAssertTrue(returned.enabledIDs.contains("alex"))
        XCTAssertFalse(returned.enabledIDs.contains("sam"))
        XCTAssertTrue(returned.enabledIDs.contains("us"))
    }

    func testShowAllAndHideHolidays() {
        let calendars = [
            snapshot("alex", "Alex", writable: true),
            snapshot("us", "US Holidays", writable: false),
            snapshot("birthdays", "Birthdays", birthday: true, writable: false),
        ]
        let shown = ScheduleCalendarPolicy.enablingAll(.unset, calendars: calendars)
        XCTAssertEqual(shown.enabledIDs, Set(["alex", "us", "birthdays"]))

        let hidden = ScheduleCalendarPolicy.hidingHolidaysAndBirthdays(shown, calendars: calendars)
        XCTAssertEqual(hidden.enabledIDs, Set(["alex"]))

        var withoutBen = shown
        withoutBen.enabledIDs.remove("alex")
        let stillHidden = ScheduleCalendarPolicy.hidingHolidaysAndBirthdays(withoutBen, calendars: calendars)
        XCTAssertTrue(stillHidden.enabledIDs.isEmpty)
    }

    func testReconcileIsIdempotent() {
        let calendars = [
            snapshot("alex", "Alex", writable: true),
            snapshot("us", "Holidays", writable: false),
        ]
        let once = ScheduleCalendarPolicy.reconcile(.unset, calendars: calendars)
        let twice = ScheduleCalendarPolicy.reconcile(once, calendars: calendars)
        XCTAssertEqual(once, twice)
    }

    func testTurningEveryCalendarOffStaysOff() {
        var choices = ScheduleCalendarPolicy.reconcile(.unset, calendars: [
            snapshot("alex", "Alex", writable: true),
            snapshot("sam", "Sam", writable: true),
        ])
        choices.enabledIDs = []
        let again = ScheduleCalendarPolicy.reconcile(choices, calendars: [
            snapshot("alex", "Alex", writable: true),
            snapshot("sam", "Sam", writable: true),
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
