import XCTest
@testable import ErdahlFamilyHub

final class OnThisDayTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago") ?? .current
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 10) -> Date {
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 0)
    }

    func testSameDayEarlierMonthMatches() {
        XCTAssertEqual(OnThisDay.monthsAgo(from: date(2026, 8, 21), to: date(2026, 11, 21), calendar: calendar), 3)
    }

    func testSameMonthOrFutureNeverMatches() {
        XCTAssertNil(OnThisDay.monthsAgo(from: date(2026, 11, 21, 6), to: date(2026, 11, 21, 20), calendar: calendar))
        XCTAssertNil(OnThisDay.monthsAgo(from: date(2026, 12, 21), to: date(2026, 11, 21), calendar: calendar))
    }

    func testDifferentDayDoesNotMatch() {
        XCTAssertNil(OnThisDay.monthsAgo(from: date(2026, 8, 20), to: date(2026, 11, 21), calendar: calendar))
    }

    func testMonthEndMatchesLastDayOfShorterMonth() {
        // Jan 31 -> Feb 28 in a non-leap year, Feb 29 in a leap year.
        XCTAssertEqual(OnThisDay.monthsAgo(from: date(2026, 1, 31), to: date(2026, 2, 28), calendar: calendar), 1)
        XCTAssertEqual(OnThisDay.monthsAgo(from: date(2028, 1, 31), to: date(2028, 2, 29), calendar: calendar), 1)
        XCTAssertNil(OnThisDay.monthsAgo(from: date(2028, 1, 31), to: date(2028, 2, 28), calendar: calendar))
        // Mar 31 -> Apr 30.
        XCTAssertEqual(OnThisDay.monthsAgo(from: date(2026, 3, 31), to: date(2026, 4, 30), calendar: calendar), 1)
    }

    func testLabels() {
        XCTAssertEqual(OnThisDay.label(monthsAgo: 1), "1 month ago today")
        XCTAssertEqual(OnThisDay.label(monthsAgo: 5), "5 months ago today")
        XCTAssertEqual(OnThisDay.label(monthsAgo: 12), "1 year ago today")
        XCTAssertEqual(OnThisDay.label(monthsAgo: 24), "2 years ago today")
    }

    func testMatchesSortsNewestFirst() {
        let items: [(id: String, date: Date)] = [
            (id: "year", date: date(2025, 11, 21)),
            (id: "miss", date: date(2026, 10, 3)),
            (id: "month", date: date(2026, 10, 21))
        ]
        let matches = OnThisDay.matches(items, today: date(2026, 11, 21), calendar: calendar)
        XCTAssertEqual(matches.map(\.id), ["month", "year"])
        XCTAssertEqual(matches.map(\.monthsAgo), [1, 12])
    }

    func testMonthlyBirthdayPromptRules() {
        XCTAssertFalse(MonthlyBirthday.shouldPrompt(months: 0))
        XCTAssertTrue(MonthlyBirthday.shouldPrompt(months: 4))
        XCTAssertTrue(MonthlyBirthday.shouldPrompt(months: 24))
        XCTAssertFalse(MonthlyBirthday.shouldPrompt(months: 25))
        XCTAssertTrue(MonthlyBirthday.shouldPrompt(months: 36))
        XCTAssertEqual(MonthlyBirthday.ageLabel(months: 1), "1 month")
        XCTAssertEqual(MonthlyBirthday.ageLabel(months: 12), "1 year")
        XCTAssertEqual(MonthlyBirthday.ageLabel(months: 18), "18 months")
    }

    func testMonthsOldToday() {
        let birth = date(2026, 7, 21, 3)
        XCTAssertEqual(MonthlyBirthday.monthsOldToday(birthDate: birth, today: date(2026, 11, 21), calendar: calendar), 4)
        XCTAssertNil(MonthlyBirthday.monthsOldToday(birthDate: birth, today: date(2026, 11, 22), calendar: calendar))
    }

    func testNextMonthlyBirthday() {
        let birth = date(2026, 7, 21, 3)
        // Before 9 AM on a monthly birthday, that morning is next.
        guard let sameDay = MonthlyBirthday.next(birthDate: birth, after: date(2026, 11, 21, 7), calendar: calendar) else {
            return XCTFail("expected a next date")
        }
        XCTAssertEqual(sameDay.months, 4)
        XCTAssertEqual(calendar.component(.day, from: sameDay.date), 21)
        XCTAssertEqual(calendar.component(.hour, from: sameDay.date), 9)
        // After it, the following month.
        guard let later = MonthlyBirthday.next(birthDate: birth, after: date(2026, 11, 21, 12), calendar: calendar) else {
            return XCTFail("expected a next date")
        }
        XCTAssertEqual(later.months, 5)
        XCTAssertEqual(calendar.component(.month, from: later.date), 12)
    }

    func testNextSkipsUnpromptedMonthsAfterTwoYears() {
        let birth = date(2024, 1, 15)
        guard let next = MonthlyBirthday.next(birthDate: birth, after: date(2026, 2, 1), calendar: calendar) else {
            return XCTFail("expected a next date")
        }
        XCTAssertEqual(next.months, 36)
    }

    func testMemoryIDIsStable() {
        XCTAssertEqual(MonthlyBirthday.memoryID(kidID: "k1", months: 4), MonthlyBirthday.memoryID(kidID: "k1", months: 4))
    }
}
