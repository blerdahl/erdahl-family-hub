import XCTest
@testable import ErdahlFamilyHub

final class EngagementStreaksTests: XCTestCase {
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.firstWeekday = 1 // Sunday
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9, _ minute: Int = 0) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        return calendar.date(from: components)!
    }

    func testEmptyActivityYieldsNoStreaksOrWins() {
        let data = EngagementStreaks.make(
            feedDates: [],
            diaperDates: [],
            sleepDates: [],
            completedTodoDates: [],
            now: date(2026, 11, 21),
            calendar: calendar
        )

        XCTAssertEqual(data.currentStreak, 0)
        XCTAssertEqual(data.bestStreak, 0)
        XCTAssertEqual(data.daysActiveThisWeek, 0)
        XCTAssertEqual(data.todosDoneThisWeek, 0)
        XCTAssertEqual(data.logsThisWeek, 0)
        XCTAssertFalse(data.hasAnyWins)
        XCTAssertNil(data.streakChipText)
    }

    func testConsecutiveDaysEndingTodayProduceAStreak() {
        let now = date(2026, 11, 21, 20, 0) // Saturday
        let days = [date(2026, 11, 19), date(2026, 11, 20), date(2026, 11, 21, 7, 0)]
        let active = EngagementStreaks.activeDays(logDates: days, completionDates: [], calendar: calendar)

        XCTAssertEqual(EngagementStreaks.currentStreak(activeDays: active, now: now, calendar: calendar), 3)
    }

    func testGapResetsTheCurrentStreakButBestStreakRemembersTheLongerRun() {
        let now = date(2026, 11, 21, 20, 0)
        let days = [
            date(2026, 11, 15), date(2026, 11, 16), date(2026, 11, 17), // 3-day run, now stale
            date(2026, 11, 20), date(2026, 11, 21) // 2-day run, ending today
        ]
        let active = EngagementStreaks.activeDays(logDates: days, completionDates: [], calendar: calendar)

        XCTAssertEqual(EngagementStreaks.currentStreak(activeDays: active, now: now, calendar: calendar), 2)
        XCTAssertEqual(EngagementStreaks.bestStreak(activeDays: active, calendar: calendar), 3)
    }

    func testTodayNotYetActiveKeepsYesterdaysStreakAlive() {
        let now = date(2026, 11, 21, 6, 0) // today has no activity yet
        let days = [date(2026, 11, 19), date(2026, 11, 20)]
        let active = EngagementStreaks.activeDays(logDates: days, completionDates: [], calendar: calendar)

        // Never framed as broken just because today isn't over yet.
        XCTAssertEqual(EngagementStreaks.currentStreak(activeDays: active, now: now, calendar: calendar), 2)
    }

    func testStreakIsZeroWhenNeitherTodayNorYesterdayIsActive() {
        let now = date(2026, 11, 21)
        let days = [date(2026, 11, 10)]
        let active = EngagementStreaks.activeDays(logDates: days, completionDates: [], calendar: calendar)

        XCTAssertEqual(EngagementStreaks.currentStreak(activeDays: active, now: now, calendar: calendar), 0)
    }

    func testMultipleLogsOnTheSameDayCountAsOneActiveDay() {
        let now = date(2026, 11, 21, 21, 0)
        let sameDayFeeds = [
            date(2026, 11, 21, 6, 0),
            date(2026, 11, 21, 9, 0),
            date(2026, 11, 21, 12, 0),
            date(2026, 11, 21, 15, 0),
            date(2026, 11, 21, 18, 0)
        ]

        let data = EngagementStreaks.make(
            feedDates: sameDayFeeds,
            diaperDates: [],
            sleepDates: [],
            completedTodoDates: [],
            now: now,
            calendar: calendar
        )

        XCTAssertEqual(data.currentStreak, 1)
        XCTAssertEqual(data.daysActiveThisWeek, 1)
        XCTAssertEqual(data.logsThisWeek, 5)
    }

    func testWeekBoundaryRespectsCalendarFirstWeekday() {
        calendar.firstWeekday = 2 // Monday
        let now = date(2026, 11, 18) // a Wednesday
        let week = EngagementStreaks.currentWeek(containing: now, calendar: calendar)

        let mondayStart = date(2026, 11, 16, 0)
        let previousSunday = date(2026, 11, 15)
        XCTAssertEqual(week.start, mondayStart)
        XCTAssertTrue(week.containsHalfOpen(mondayStart))
        XCTAssertFalse(week.containsHalfOpen(previousSunday))

        let data = EngagementStreaks.make(
            feedDates: [previousSunday, mondayStart],
            diaperDates: [],
            sleepDates: [],
            completedTodoDates: [],
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(data.daysActiveThisWeek, 1)
        XCTAssertEqual(data.logsThisWeek, 1)
    }

    func testTodosDoneAndLogsThisWeekOnlyCountWithinTheCurrentWeek() {
        calendar.firstWeekday = 1 // Sunday
        let now = date(2026, 11, 18) // Wednesday; week starts Sunday Nov 15
        let data = EngagementStreaks.make(
            feedDates: [date(2026, 11, 16)],
            diaperDates: [date(2026, 11, 8)], // last week, excluded
            sleepDates: [],
            completedTodoDates: [date(2026, 11, 17), date(2026, 11, 9)], // one this week, one last week
            now: now,
            calendar: calendar
        )

        XCTAssertEqual(data.logsThisWeek, 1)
        XCTAssertEqual(data.todosDoneThisWeek, 1)
    }

    func testBestStreakIsIndependentOfNow() {
        let historicalRun = [
            date(2026, 1, 1), date(2026, 1, 2), date(2026, 1, 3), date(2026, 1, 4)
        ]
        let active = EngagementStreaks.activeDays(logDates: historicalRun + [date(2026, 1, 10)], completionDates: [], calendar: calendar)

        XCTAssertEqual(EngagementStreaks.bestStreak(activeDays: active, calendar: calendar), 4)
    }

    /// Spans the US spring-forward transition (2026-03-08) so day-boundary
    /// math must go through `calendar.startOfDay`/`date(byAdding:)` rather
    /// than flat 86,400-second arithmetic, or the shortened day would drop
    /// out of the streak.
    func testStreakMathIsSafeAcrossADaylightSavingTransition() {
        let now = date(2026, 3, 9, 20, 0)
        let days = [
            date(2026, 3, 7, 1, 30),
            date(2026, 3, 8, 10, 0), // the 23-hour DST day
            date(2026, 3, 9, 15, 0)
        ]
        let active = EngagementStreaks.activeDays(logDates: days, completionDates: [], calendar: calendar)

        XCTAssertEqual(EngagementStreaks.currentStreak(activeDays: active, now: now, calendar: calendar), 3)
        XCTAssertEqual(EngagementStreaks.bestStreak(activeDays: active, calendar: calendar), 3)
    }

    func testStreakChipOnlyShowsAtTwoDaysOrMore() {
        let oneDay = EngagementStreaksData(currentStreak: 1, bestStreak: 1, daysActiveThisWeek: 1, todosDoneThisWeek: 0, logsThisWeek: 1)
        XCTAssertNil(oneDay.streakChipText)

        let twoDays = EngagementStreaksData(currentStreak: 2, bestStreak: 2, daysActiveThisWeek: 2, todosDoneThisWeek: 0, logsThisWeek: 2)
        XCTAssertEqual(twoDays.streakChipText, "2-day logging streak")
    }
}
