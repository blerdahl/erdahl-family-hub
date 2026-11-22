import XCTest
@testable import ErdahlFamilyHub

final class MorningBriefTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago") ?? .current
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func date(hour: Int, minute: Int) -> Date {
        var parts = DateComponents()
        parts.year = 2026
        parts.month = 11
        parts.day = 23
        parts.hour = hour
        parts.minute = minute
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 0)
    }

    func testEmptyDaySaysNoEvents() {
        let body = MorningBrief.body(MorningBriefInput(), calendar: calendar)
        XCTAssertEqual(body, "No events")
    }

    func testFullDayListsEventsTodosAndGroceries() {
        let input = MorningBriefInput(
            eventCount: 2,
            firstEventTitle: "Swim lesson",
            firstEventStart: date(hour: 9, minute: 30),
            todosDue: 3,
            groceryCount: 5
        )
        let body = MorningBrief.body(input, calendar: calendar)
        XCTAssertTrue(body.hasPrefix("2 events, first Swim lesson at "), body)
        XCTAssertTrue(body.contains("3 to-dos due"), body)
        XCTAssertTrue(body.contains("5 groceries"), body)
        XCTAssertFalse(body.contains("Yesterday"), body)
    }

    func testSingularWording() {
        let input = MorningBriefInput(eventCount: 1, todosDue: 1, groceryCount: 1)
        let body = MorningBrief.body(input, calendar: calendar)
        XCTAssertEqual(body, "1 event · 1 to-do due · 1 grocery")
    }

    func testBlankEventTitleSkipsFirstEventDetail() {
        let input = MorningBriefInput(eventCount: 1, firstEventTitle: "   ", firstEventStart: date(hour: 8, minute: 0))
        XCTAssertEqual(MorningBrief.body(input, calendar: calendar), "1 event")
    }

    func testBabyLineOnlyWhenSomethingWasLogged() {
        var input = MorningBriefInput(feedsYesterday: 0, diapersYesterday: 0)
        XCTAssertFalse(MorningBrief.body(input, calendar: calendar).contains("Yesterday"))
        input.feedsYesterday = 7
        input.diapersYesterday = 1
        let body = MorningBrief.body(input, calendar: calendar)
        XCTAssertTrue(body.hasSuffix("\nYesterday: 7 feeds, 1 diaper."), body)
    }

    func testIdentifiersShareThePrefix() {
        XCTAssertTrue(MorningBrief.identifier(dayOffset: 0).hasPrefix(MorningBrief.identifierPrefix))
        XCTAssertNotEqual(MorningBrief.identifier(dayOffset: 0), MorningBrief.identifier(dayOffset: 1))
    }
}
