import XCTest
@testable import ErdahlFamilyHub

final class TodaySummaryTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago") ?? .current
        return calendar
    }

    private func date(day: Int, hour: Int, minute: Int = 0) -> Date {
        var parts = DateComponents()
        parts.year = 2026
        parts.month = 11
        parts.day = day
        parts.hour = hour
        parts.minute = minute
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 0)
    }

    private func summary(groceries: Int = 3) -> BrightDoorTodaySummary {
        BrightDoorTodaySummary(
            day: calendar.startOfDay(for: date(day: 23, hour: 8)),
            timedEvents: [
                BrightDoorTodaySummary.Event(title: "Daycare drop-off", start: date(day: 23, hour: 8)),
                BrightDoorTodaySummary.Event(title: "Pediatrician", start: date(day: 23, hour: 14))
            ],
            allDayEventCount: 1,
            todosDue: 2,
            groceryCount: groceries,
            updatedAt: date(day: 23, hour: 7)
        )
    }

    func testRemainingEventsDropsStartedOnes() {
        let remaining = summary().remainingEvents(at: date(day: 23, hour: 9), calendar: calendar)
        XCTAssertEqual(remaining.map(\.title), ["Pediatrician"])
    }

    func testRemainingEventsEmptyOnALaterDay() {
        let remaining = summary().remainingEvents(at: date(day: 24, hour: 6), calendar: calendar)
        XCTAssertTrue(remaining.isEmpty)
        XCTAssertFalse(summary().isCurrent(at: date(day: 24, hour: 6), calendar: calendar))
    }

    func testSameContentIgnoresUpdatedAt() {
        var later = summary()
        later.updatedAt = date(day: 23, hour: 12)
        XCTAssertTrue(summary().hasSameContent(as: later))
        XCTAssertFalse(summary().hasSameContent(as: summary(groceries: 4)))
    }
}
