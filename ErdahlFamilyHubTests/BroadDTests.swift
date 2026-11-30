import XCTest
@testable import ErdahlFamilyHub

/// Broad pre-launch pass (Nov 30, 2026): Calendar / Schedule.
final class BroadDTests: XCTestCase {
    private func chicago() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }

    private func date(_ calendar: Calendar, _ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func snapshot(_ title: String, writable: Bool = false, birthday: Bool = false) -> ScheduleCalendarSnapshot {
        ScheduleCalendarSnapshot(id: title, title: title, isBirthdayCalendar: birthday, allowsModifications: writable)
    }

    // MARK: - Month arrows never skip a month

    func testNextMonthFromJan31LandsInFebruaryClampedToItsLastDay() {
        let calendar = chicago()
        let next = ScheduleNavigation.shifted(date(calendar, 2027, 1, 31), by: 1, month: true, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day], from: next), DateComponents(year: 2027, month: 2, day: 28))
        let leap = ScheduleNavigation.shifted(date(calendar, 2028, 1, 31), by: 1, month: true, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.month, .day], from: leap), DateComponents(month: 2, day: 29))
    }

    func testPreviousMonthFromMar31AndAcrossTheYear() {
        let calendar = chicago()
        let back = ScheduleNavigation.shifted(date(calendar, 2027, 3, 31), by: -1, month: true, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.month, .day], from: back), DateComponents(month: 2, day: 28))
        let newYear = ScheduleNavigation.shifted(date(calendar, 2027, 1, 15), by: -1, month: true, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day], from: newYear), DateComponents(year: 2026, month: 12, day: 15))
        let forward = ScheduleNavigation.shifted(date(calendar, 2026, 12, 31), by: 1, month: true, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day], from: forward), DateComponents(year: 2027, month: 1, day: 31))
    }

    func testTwelveMonthStepsFromThe31stStayInEveryMonth() {
        let calendar = chicago()
        var day = date(calendar, 2026, 1, 31)
        var months: [Int] = []
        for _ in 0..<12 {
            day = ScheduleNavigation.shifted(day, by: 1, month: true, calendar: calendar)
            months.append(calendar.component(.month, from: day))
        }
        XCTAssertEqual(months, [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 1])
    }

    func testWeekArrowMovesSevenDaysAcrossDST() {
        let calendar = chicago()
        let next = ScheduleNavigation.shifted(date(calendar, 2026, 3, 5), by: 1, month: false, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.month, .day, .hour], from: next), DateComponents(month: 3, day: 12, hour: 0))
    }

    // MARK: - Holiday calendars stay off by default in other languages

    func testLocalizedReadOnlyHolidayCalendarsAreOffByDefault() {
        for title in ["US Holidays", "Holidays in United States", "Feiertage in Deutschland", "Fêtes et jours fériés", "Feriados en México", "Festività in Italia", "Nederlandse feestdagen", "Svenska helgdagar", "日本の祝日", "中国节假日", "대한민국의 공휴일", "Праздники России"] {
            XCTAssertTrue(ScheduleCalendarPolicy.isReadOnlyHoliday(snapshot(title)), title)
            XCTAssertFalse(ScheduleCalendarPolicy.includeByDefault(snapshot(title)), title)
        }
    }

    func testEditableHolidayCalendarAndOrdinaryCalendarsStayOn() {
        XCTAssertTrue(ScheduleCalendarPolicy.includeByDefault(snapshot("Holiday plans", writable: true)))
        XCTAssertTrue(ScheduleCalendarPolicy.includeByDefault(snapshot("Family")))
        XCTAssertTrue(ScheduleCalendarPolicy.includeByDefault(snapshot("Soccer schedule")))
        XCTAssertFalse(ScheduleCalendarPolicy.includeByDefault(snapshot("Birthdays", birthday: true)))
    }
}
