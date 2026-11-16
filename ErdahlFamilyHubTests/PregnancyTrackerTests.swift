import XCTest
@testable import ErdahlFamilyHub

final class PregnancyTrackerTests: XCTestCase {
    private let calendar = Calendar(identifier: .gregorian)
    private let now = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 6, day: 15)) ?? Date()

    private func daysFromNow(_ days: Int) -> Date {
        calendar.date(byAdding: .day, value: days, to: now) ?? now
    }

    func testDueDate280DaysOutIsWeekZero() {
        let progress = PregnancyTracker.progress(dueDate: daysFromNow(280), now: now, calendar: calendar)
        XCTAssertEqual(progress.week, 0)
        XCTAssertEqual(progress.trimester, 1)
        XCTAssertEqual(progress.daysToGo, 280)
    }

    func testOneWeekElapsedIsWeekOne() {
        let progress = PregnancyTracker.progress(dueDate: daysFromNow(273), now: now, calendar: calendar)
        XCTAssertEqual(progress.week, 1)
    }

    func testDueDateTodayIsWeek40() {
        let progress = PregnancyTracker.progress(dueDate: daysFromNow(0), now: now, calendar: calendar)
        XCTAssertEqual(progress.week, 40)
        XCTAssertEqual(progress.trimester, 3)
        XCTAssertEqual(progress.daysToGo, 0)
    }

    func testOverdueClampsWeekAt40ButDaysToGoStaysNegative() {
        let progress = PregnancyTracker.progress(dueDate: daysFromNow(-30), now: now, calendar: calendar)
        XCTAssertEqual(progress.week, 40)
        XCTAssertEqual(progress.trimester, 3)
        XCTAssertEqual(progress.daysToGo, -30)
    }

    func testFarFutureDueDateClampsWeekAtZero() {
        let progress = PregnancyTracker.progress(dueDate: daysFromNow(400), now: now, calendar: calendar)
        XCTAssertEqual(progress.week, 0)
        XCTAssertEqual(progress.trimester, 1)
        XCTAssertEqual(progress.daysToGo, 400)
    }

    func testTrimesterBoundaries() {
        XCTAssertEqual(PregnancyTracker.trimester(forWeek: 13), 1)
        XCTAssertEqual(PregnancyTracker.trimester(forWeek: 14), 2)
        XCTAssertEqual(PregnancyTracker.trimester(forWeek: 27), 2)
        XCTAssertEqual(PregnancyTracker.trimester(forWeek: 28), 3)
        XCTAssertEqual(PregnancyTracker.trimester(forWeek: 40), 3)
    }

    func testWeeklyNoteClampsOutOfRangeWeeks() {
        XCTAssertEqual(PregnancyTracker.weeklyNote(forWeek: 0), PregnancyTracker.weeklyNote(forWeek: -5))
        XCTAssertEqual(PregnancyTracker.weeklyNote(forWeek: 40), PregnancyTracker.weeklyNote(forWeek: 52))
        XCTAssertFalse(PregnancyTracker.weeklyNote(forWeek: 20).isEmpty)
    }
}
