import XCTest
@testable import ErdahlFamilyHub

final class ScheduleWeekSummaryTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private var today: Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12, minute: 0))!
    }

    func testEmptyToday() {
        XCTAssertEqual(ScheduleWeekSummary.nextUpText(eventsToday: [], now: today), "Nothing today")
    }

    func testNothingElseWhenOnlyPastTimedEventsRemain() {
        let past = event(title: "Morning walk", start: today.addingTimeInterval(-3 * 3600), end: today.addingTimeInterval(-2 * 3600), isAllDay: false)
        XCTAssertEqual(ScheduleWeekSummary.nextUpText(eventsToday: [past], now: today), "Nothing else today")
    }

    func testPrefersNextTimedEventOverAllDay() {
        let allDay = event(title: "Birthday", start: calendar.startOfDay(for: today), end: calendar.startOfDay(for: today).addingTimeInterval(24 * 3600), isAllDay: true)
        let later = event(title: "Soccer", start: today.addingTimeInterval(3 * 3600), end: today.addingTimeInterval(4 * 3600), isAllDay: false)
        let text = ScheduleWeekSummary.nextUpText(eventsToday: [allDay, later], now: today)
        XCTAssertTrue(text.hasPrefix("Next up: Soccer at "), text)
        XCTAssertTrue(text.contains("Soccer"), text)
    }

    func testInProgressTimedEventStillCountsAsNextUp() {
        let current = event(title: "Lunch", start: today.addingTimeInterval(-1800), end: today.addingTimeInterval(1800), isAllDay: false)
        let text = ScheduleWeekSummary.nextUpText(eventsToday: [current], now: today)
        XCTAssertTrue(text.hasPrefix("Next up: Lunch at "), text)
    }

    func testAllDayFallbackAndBlankTitle() {
        let allDay = event(title: "   ", start: calendar.startOfDay(for: today), end: calendar.startOfDay(for: today).addingTimeInterval(24 * 3600), isAllDay: true)
        XCTAssertEqual(
            ScheduleWeekSummary.nextUpText(eventsToday: [allDay], now: today),
            "Next up: Untitled, all day"
        )
    }

    private func event(title: String, start: Date, end: Date, isAllDay: Bool) -> ScheduleWeekSummary.UpcomingEvent {
        ScheduleWeekSummary.UpcomingEvent(title: title, start: start, end: end, isAllDay: isAllDay)
    }
}
