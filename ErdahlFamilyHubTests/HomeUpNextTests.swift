import XCTest
@testable import ErdahlFamilyHub

final class HomeUpNextTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }()

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func timed(_ title: String, _ start: Date, _ end: Date) -> HomeUpNext.Event {
        HomeUpNext.Event(title: title, start: start, end: end, isAllDay: false)
    }

    private func allDay(_ title: String, _ day: Int) -> HomeUpNext.Event {
        HomeUpNext.Event(title: title, start: at(day, 0), end: at(day, 0), isAllDay: true)
    }

    private let locale = Locale(identifier: "en_US")

    /// Ben's Dec 19 case: an all-day workout sorts first (midnight) but a
    /// timed event later today must win.
    func testAllDayEventDoesNotBeatLaterTimedEventToday() {
        let events = [
            allDay("🏋️ Going Heavy • 40m - 50m", 19),
            timed("Park playdate", at(19, 14, 30), at(19, 15, 30))
        ]
        XCTAssertEqual(HomeUpNext.choose(events: events, hasTask: false, now: at(19, 13, 33), calendar: calendar), .timedEvent(1))
    }

    func testEarliestRemainingTimedEventWins() {
        let events = [
            timed("Morning", at(19, 9), at(19, 10)),
            allDay("All day thing", 19),
            timed("Afternoon", at(19, 14), at(19, 15)),
            timed("Evening", at(19, 18), at(19, 19))
        ]
        XCTAssertEqual(HomeUpNext.choose(events: events, hasTask: false, now: at(19, 13, 33), calendar: calendar), .timedEvent(2))
    }

    func testOngoingTimedEventCounts() {
        let events = [allDay("All day thing", 19), timed("Running", at(19, 13), at(19, 14))]
        XCTAssertEqual(HomeUpNext.choose(events: events, hasTask: false, now: at(19, 13, 33), calendar: calendar), .timedEvent(1))
    }

    func testDueTaskBeatsAllDayWhenNoTimedEventsRemain() {
        let events = [allDay("All day thing", 19), timed("Morning", at(19, 9), at(19, 10))]
        XCTAssertEqual(HomeUpNext.choose(events: events, hasTask: true, now: at(19, 13, 33), calendar: calendar), .task)
    }

    func testTomorrowTimedEventBeatsTodaysAllDay() {
        let events = [allDay("All day thing", 19), timed("Later tomorrow", at(20, 16), at(20, 17)), timed("Pediatrician", at(20, 10), at(20, 10, 30))]
        XCTAssertEqual(HomeUpNext.choose(events: events, hasTask: false, now: at(19, 20), calendar: calendar), .tomorrowEvent(2))
    }

    func testAllDayFallbackWhenNothingTimedTodayOrTomorrow() {
        let events = [timed("Done", at(19, 9), at(19, 10)), allDay("🏋️ Going Heavy • 40m - 50m", 19), timed("Day after", at(21, 10), at(21, 11))]
        XCTAssertEqual(HomeUpNext.choose(events: events, hasTask: false, now: at(19, 13, 33), calendar: calendar), .allDayEvent(1))
    }

    func testMultiDayAllDayEventCountsForToday() {
        let span = HomeUpNext.Event(title: "Trip", start: at(18, 0), end: at(20, 0), isAllDay: true)
        XCTAssertEqual(HomeUpNext.choose(events: [span], hasTask: false, now: at(19, 13), calendar: calendar), .allDayEvent(0))
    }

    func testPastAllDayEventIgnored() {
        XCTAssertNil(HomeUpNext.choose(events: [allDay("Yesterday", 18)], hasTask: false, now: at(19, 13), calendar: calendar))
        XCTAssertEqual(HomeUpNext.choose(events: [allDay("Yesterday", 18)], hasTask: true, now: at(19, 13), calendar: calendar), .task)
    }

    func testNothingToShow() {
        XCTAssertNil(HomeUpNext.choose(events: [], hasTask: false, now: at(19, 13), calendar: calendar))
    }

    func testTimedSubtitle() {
        func norm(_ t: String) -> String { t.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ") }
        let s = at(19, 14, 30), e = at(19, 15, 30)
        XCTAssertEqual(norm(HomeUpNext.timedSubtitle(start: s, end: e, now: at(19, 10), locale: locale)), "2:30 PM – 3:30 PM")
        XCTAssertEqual(norm(HomeUpNext.timedSubtitle(start: s, end: e, now: at(19, 14, 5), locale: locale)), "Starts in 25 min · 2:30 PM – 3:30 PM")
        XCTAssertEqual(norm(HomeUpNext.timedSubtitle(start: s, end: e, now: at(19, 14, 45), locale: locale)), "Now · 2:30 PM – 3:30 PM")
        XCTAssertEqual(norm(HomeUpNext.timedSubtitle(start: s, end: e, now: at(19, 20), tomorrow: true, locale: locale)), "Tomorrow · 2:30 PM – 3:30 PM")
        XCTAssertEqual(HomeUpNext.allDaySubtitle, "All day · Today")
    }

    func testStripLeadingEmoji() {
        XCTAssertEqual(HomeUpNext.stripLeadingEmoji("🏋️ Going Heavy • 40m - 50m"), "Going Heavy • 40m - 50m")
        XCTAssertEqual(HomeUpNext.stripLeadingEmoji("🏃‍♀️ Easy run"), "Easy run")
        XCTAssertEqual(HomeUpNext.stripLeadingEmoji("☀️👨‍👩‍👧 Family day"), "Family day")
        XCTAssertEqual(HomeUpNext.stripLeadingEmoji("Dentist"), "Dentist")
        XCTAssertEqual(HomeUpNext.stripLeadingEmoji("5k race"), "5k race")
        XCTAssertEqual(HomeUpNext.stripLeadingEmoji("Dinner 🍝"), "Dinner 🍝")
        XCTAssertEqual(HomeUpNext.stripLeadingEmoji("🎉"), "🎉")
    }
}
