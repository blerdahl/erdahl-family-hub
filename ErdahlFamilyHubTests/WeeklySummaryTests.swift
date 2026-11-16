import XCTest
@testable import ErdahlFamilyHub

final class WeeklySummaryTests: XCTestCase {
    private var calendar: Calendar!
    private var now: Date!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        now = chicago(2026, 11, 1, 18, 0) // a Sunday
    }

    func testCompletedTodosAreTalliedByAssigneeWithinThePastWeek() {
        let pastWeek = WeeklySummaryPeriod.pastWeek(endingAt: now, calendar: calendar)
        let nextWeek = WeeklySummaryPeriod.nextWeek(after: now, calendar: calendar)

        let todos = [
            todo(id: "1", assignee: .seededBen, isCompleted: true, completionDate: chicago(2026, 10, 28, 9, 0)),
            todo(id: "2", assignee: .seededJordyn, isCompleted: true, completionDate: chicago(2026, 10, 29, 9, 0)),
            todo(id: "3", assignee: .seededBen, isCompleted: true, completionDate: chicago(2026, 10, 20, 9, 0)), // too old
            todo(id: "4", assignee: .seededBen, isCompleted: false, completionDate: nil), // not done
            todo(id: "5", assignee: nil, isCompleted: true, completionDate: chicago(2026, 10, 30, 9, 0)) // unassigned
        ]

        let summary = WeeklySummary.make(
            todos: todos,
            pastWeek: pastWeek,
            nextWeek: nextWeek,
            nextWeekEventCount: 0,
            currentLog: emptyLog,
            priorLog: emptyLog,
            calendar: calendar,
            adults: FamilyProfile.seededForExistingInstall.adults
        )

        XCTAssertEqual(summary.completedByAdult.first { $0.id == FamilyProfile.seededBenAdultID }?.count, 1)
        XCTAssertEqual(summary.completedByAdult.first { $0.id == FamilyProfile.seededJordynAdultID }?.count, 1)
    }

    func testDueNextWeekCombinesIncompleteTodosAndEvents() {
        let pastWeek = WeeklySummaryPeriod.pastWeek(endingAt: now, calendar: calendar)
        let nextWeek = WeeklySummaryPeriod.nextWeek(after: now, calendar: calendar)

        let todos = [
            todo(id: "due-next-week", assignee: .seededBen, isCompleted: false, completionDate: nil, dueDate: chicago(2026, 11, 4, 9, 0)),
            todo(id: "due-today", assignee: .seededBen, isCompleted: false, completionDate: nil, dueDate: chicago(2026, 11, 1, 9, 0)),
            todo(id: "already-done", assignee: .seededBen, isCompleted: true, completionDate: chicago(2026, 10, 29, 9, 0), dueDate: chicago(2026, 11, 5, 9, 0))
        ]

        let summary = WeeklySummary.make(
            todos: todos,
            pastWeek: pastWeek,
            nextWeek: nextWeek,
            nextWeekEventCount: 3,
            currentLog: emptyLog,
            priorLog: emptyLog,
            calendar: calendar,
            adults: []
        )

        XCTAssertEqual(summary.dueNextWeekCount, 4) // 1 todo + 3 events
    }

    func testFeedingAverageConvertsToOuncesAndComparesToLastWeek() {
        let pastWeek = WeeklySummaryPeriod.pastWeek(endingAt: now, calendar: calendar)
        let nextWeek = WeeklySummaryPeriod.nextWeek(after: now, calendar: calendar)

        let current = JackPeriodLog(
            feeds: [
                feed("1", at: chicago(2026, 10, 27, 8, 0), amount: 4, units: "oz"),
                feed("2", at: chicago(2026, 10, 28, 8, 0), amount: 60, units: "ml")
            ],
            diapers: [],
            pumps: [],
            sleeps: [],
            skippedRecords: 0
        )
        let prior = JackPeriodLog(
            feeds: [feed("p1", at: chicago(2026, 10, 20, 8, 0), amount: 2, units: "oz")],
            diapers: [],
            pumps: [],
            sleeps: [],
            skippedRecords: 0
        )

        let summary = WeeklySummary.make(
            todos: [],
            pastWeek: pastWeek,
            nextWeek: nextWeek,
            nextWeekEventCount: 0,
            currentLog: current,
            priorLog: prior,
            calendar: calendar,
            adults: [],
            milkUnit: .oz
        )

        XCTAssertNotNil(summary.feedingAverageText)
        XCTAssertTrue(summary.feedingAverageText?.contains("oz/day") ?? false)
        XCTAssertNotNil(summary.feedingTrendText)
        XCTAssertEqual(summary.feedingTrendDirection, .up)
    }

    func testFeedingAverageRespectsTheDashboardsMLUnitWhenGiven() {
        let pastWeek = WeeklySummaryPeriod.pastWeek(endingAt: now, calendar: calendar)
        let nextWeek = WeeklySummaryPeriod.nextWeek(after: now, calendar: calendar)

        let current = JackPeriodLog(
            feeds: [feed("1", at: chicago(2026, 10, 27, 8, 0), amount: 4, units: "oz")],
            diapers: [],
            pumps: [],
            sleeps: [],
            skippedRecords: 0
        )

        let summary = WeeklySummary.make(
            todos: [],
            pastWeek: pastWeek,
            nextWeek: nextWeek,
            nextWeekEventCount: 0,
            currentLog: current,
            priorLog: emptyLog,
            calendar: calendar,
            adults: [],
            milkUnit: .ml
        )

        // The caller's mL preference wins even though the only logged
        // bottle was entered in oz — same conversion rule as the dashboard.
        XCTAssertTrue(summary.feedingAverageText?.contains("mL/day") ?? false, summary.feedingAverageText ?? "nil")
    }

    func testFeedingAverageFallsBackToTheLatestBottleUnitWhenNoMilkUnitIsGiven() {
        let pastWeek = WeeklySummaryPeriod.pastWeek(endingAt: now, calendar: calendar)
        let nextWeek = WeeklySummaryPeriod.nextWeek(after: now, calendar: calendar)

        let current = JackPeriodLog(
            feeds: [
                feed("1", at: chicago(2026, 10, 27, 8, 0), amount: 4, units: "oz"),
                feed("2", at: chicago(2026, 10, 28, 8, 0), amount: 60, units: "ml")
            ],
            diapers: [],
            pumps: [],
            sleeps: [],
            skippedRecords: 0
        )

        let summary = WeeklySummary.make(
            todos: [],
            pastWeek: pastWeek,
            nextWeek: nextWeek,
            nextWeekEventCount: 0,
            currentLog: current,
            priorLog: emptyLog,
            calendar: calendar,
            adults: []
        )

        // No explicit milkUnit: falls back to the most recently logged
        // bottle's unit (ml here), not a hardcoded oz.
        XCTAssertTrue(summary.feedingAverageText?.contains("mL/day") ?? false, summary.feedingAverageText ?? "nil")
    }

    func testEmptyLogLeavesFeedingAndSleepEmpty() {
        let pastWeek = WeeklySummaryPeriod.pastWeek(endingAt: now, calendar: calendar)
        let nextWeek = WeeklySummaryPeriod.nextWeek(after: now, calendar: calendar)

        let summary = WeeklySummary.make(
            todos: [],
            pastWeek: pastWeek,
            nextWeek: nextWeek,
            nextWeekEventCount: 0,
            currentLog: emptyLog,
            priorLog: emptyLog,
            calendar: calendar,
            adults: []
        )

        XCTAssertNil(summary.feedingAverageText)
        XCTAssertNil(summary.sleepTotalText)
        XCTAssertFalse(summary.hasJackData)
    }

    func testNextWeeklyDateLandsOnTheComingSundayAtSixPM() {
        let beforeSix = TaskNotificationPlan.nextWeeklyDate(
            after: chicago(2026, 11, 1, 17, 0),
            weekday: 1,
            hour: 18,
            minute: 0,
            timeZone: TimeZone(identifier: "America/Chicago")!
        )
        XCTAssertEqual(beforeSix, chicago(2026, 11, 1, 18, 0))

        let afterSix = TaskNotificationPlan.nextWeeklyDate(
            after: chicago(2026, 11, 1, 19, 0),
            weekday: 1,
            hour: 18,
            minute: 0,
            timeZone: TimeZone(identifier: "America/Chicago")!
        )
        XCTAssertEqual(afterSix, chicago(2026, 11, 8, 18, 0))

        let midWeek = TaskNotificationPlan.nextWeeklyDate(
            after: chicago(2026, 10, 29, 12, 0),
            weekday: 1,
            hour: 18,
            minute: 0,
            timeZone: TimeZone(identifier: "America/Chicago")!
        )
        XCTAssertEqual(midWeek, chicago(2026, 11, 1, 18, 0))
    }

    func testWeeklySummaryPlanSchedulesARepeatingSundayAlert() {
        let summary = WeeklySummaryData(
            weekRangeText: "Oct 26 – Nov 1",
            completedByAdult: [
                AdultCompletionCount(id: FamilyProfile.seededBenAdultID, name: "Ben", count: 2),
                AdultCompletionCount(id: FamilyProfile.seededJordynAdultID, name: "Jordyn", count: 1)
            ],
            feedingAverageText: "20.0 oz/day",
            feedingTrendText: "vs 18.0 oz/day last week",
            feedingTrendDirection: .up,
            sleepTotalText: "70h 0m this week",
            sleepTrendText: "vs 65h 0m last week",
            sleepTrendDirection: .up,
            dueNextWeekCount: 5
        )
        let timeZone = TimeZone(identifier: "America/Chicago")!
        let alert = WeeklySummaryPlan.make(summary: summary, now: chicago(2026, 11, 1, 12, 0), timeZone: timeZone)

        XCTAssertEqual(alert?.id, TaskNotificationPlan.weeklySummaryID)
        XCTAssertEqual(alert?.weekday, 1)
        XCTAssertEqual(alert?.hour, 18)
        XCTAssertEqual(alert?.minute, 0)
        XCTAssertTrue(alert?.repeatsDaily == true)
        XCTAssertTrue(alert?.body.contains("Ben: 2 done") ?? false)
        XCTAssertTrue(alert?.body.contains("5 due next week") ?? false)
    }

    func testGroceriesCompletedCountOnlyCountsItemsCompletedWithinThePastWeek() {
        let pastWeek = WeeklySummaryPeriod.pastWeek(endingAt: now, calendar: calendar)
        let nextWeek = WeeklySummaryPeriod.nextWeek(after: now, calendar: calendar)

        let groceries = [
            todo(id: "g1", assignee: nil, isCompleted: true, completionDate: chicago(2026, 10, 29, 9, 0)),
            todo(id: "g2", assignee: nil, isCompleted: true, completionDate: chicago(2026, 10, 20, 9, 0)), // too old
            todo(id: "g3", assignee: nil, isCompleted: false, completionDate: nil) // not done
        ]

        let summary = WeeklySummary.make(
            todos: [],
            groceryItems: groceries,
            pastWeek: pastWeek,
            nextWeek: nextWeek,
            nextWeekEventCount: 0,
            currentLog: emptyLog,
            priorLog: emptyLog,
            calendar: calendar,
            adults: []
        )

        XCTAssertEqual(summary.groceriesCompletedCount, 1)
    }

    func testFeedAndDiaperCountTextsReflectTheCurrentWeekLog() {
        let pastWeek = WeeklySummaryPeriod.pastWeek(endingAt: now, calendar: calendar)
        let nextWeek = WeeklySummaryPeriod.nextWeek(after: now, calendar: calendar)

        let current = JackPeriodLog(
            feeds: [
                feed("1", at: chicago(2026, 10, 27, 8, 0), amount: 4, units: "oz"),
                feed("2", at: chicago(2026, 10, 28, 8, 0), amount: 4, units: "oz")
            ],
            diapers: [JackDiaperEvent(id: "d1", start: chicago(2026, 10, 28, 9, 0), kind: .pee)],
            pumps: [],
            sleeps: [],
            skippedRecords: 0
        )

        let summary = WeeklySummary.make(
            todos: [],
            pastWeek: pastWeek,
            nextWeek: nextWeek,
            nextWeekEventCount: 0,
            currentLog: current,
            priorLog: emptyLog,
            calendar: calendar,
            adults: []
        )

        XCTAssertEqual(summary.feedCountText, "2 feeds this week")
        XCTAssertEqual(summary.diaperCountText, "1 diaper this week")
    }

    func testDiaperCountTextExcludesDryChecks() {
        let pastWeek = WeeklySummaryPeriod.pastWeek(endingAt: now, calendar: calendar)
        let nextWeek = WeeklySummaryPeriod.nextWeek(after: now, calendar: calendar)

        let current = JackPeriodLog(
            feeds: [],
            diapers: [
                JackDiaperEvent(id: "d1", start: chicago(2026, 10, 28, 9, 0), kind: .pee),
                JackDiaperEvent(id: "d2", start: chicago(2026, 10, 28, 10, 0), kind: .dry)
            ],
            pumps: [],
            sleeps: [],
            skippedRecords: 0
        )

        let summary = WeeklySummary.make(
            todos: [],
            pastWeek: pastWeek,
            nextWeek: nextWeek,
            nextWeekEventCount: 0,
            currentLog: current,
            priorLog: emptyLog,
            calendar: calendar,
            adults: []
        )

        XCTAssertEqual(summary.diaperCountText, "1 diaper this week")
    }

    func testFeedCountTextExcludesSolidsAndShortNursingSessions() {
        let pastWeek = WeeklySummaryPeriod.pastWeek(endingAt: now, calendar: calendar)
        let nextWeek = WeeklySummaryPeriod.nextWeek(after: now, calendar: calendar)

        let current = JackPeriodLog(
            feeds: [
                feed("1", at: chicago(2026, 10, 27, 8, 0), amount: 4, units: "oz"),
                JackFeedEvent(id: "solids", start: chicago(2026, 10, 27, 12, 0), kind: .solids, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: nil, rightSeconds: nil),
                JackFeedEvent(id: "short", start: chicago(2026, 10, 27, 13, 0), kind: .breast, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: 20, rightSeconds: 15)
            ],
            diapers: [],
            pumps: [],
            sleeps: [],
            skippedRecords: 0
        )

        let summary = WeeklySummary.make(
            todos: [],
            pastWeek: pastWeek,
            nextWeek: nextWeek,
            nextWeekEventCount: 0,
            currentLog: current,
            priorLog: emptyLog,
            calendar: calendar,
            adults: []
        )

        XCTAssertEqual(summary.feedCountText, "1 feed this week")
    }

    func testFeedingAverageExcludesTodayAndOnlyAveragesLoggedDays() {
        let pastWeek = WeeklySummaryPeriod.pastWeek(endingAt: now, calendar: calendar)
        let nextWeek = WeeklySummaryPeriod.nextWeek(after: now, calendar: calendar)

        // `now` is Sunday Nov 1 at 6pm. Two completed days (Oct 27, Oct 28)
        // logged a 4oz bottle each; today (Nov 1) logs a huge bottle that
        // must not pull the average up since it's still in progress.
        let current = JackPeriodLog(
            feeds: [
                feed("1", at: chicago(2026, 10, 27, 8, 0), amount: 4, units: "oz"),
                feed("2", at: chicago(2026, 10, 28, 8, 0), amount: 4, units: "oz"),
                feed("today", at: chicago(2026, 11, 1, 8, 0), amount: 40, units: "oz")
            ],
            diapers: [],
            pumps: [],
            sleeps: [],
            skippedRecords: 0
        )

        let summary = WeeklySummary.make(
            todos: [],
            pastWeek: pastWeek,
            nextWeek: nextWeek,
            nextWeekEventCount: 0,
            currentLog: current,
            priorLog: emptyLog,
            calendar: calendar,
            adults: []
        )

        // Average over the 2 logged completed days (4oz each), not diluted
        // by the 5 other completed days with no feeds, and not inflated by
        // today's partial 40oz. `VolumeText.string` trims a whole-number
        // average to no decimal place (`minimumFractionDigits = 0`), the
        // same convention `JackInsightsTests` relies on for "1 oz" rather
        // than "1.0 oz" — a non-whole average elsewhere in this file still
        // shows one decimal (e.g. "18.0 oz/day" style values stay as-is).
        XCTAssertEqual(summary.feedingAverageText, "4 oz/day")
    }

    func testSleepAverageExcludesTodayAndOnlyAveragesLoggedNights() {
        let pastWeek = WeeklySummaryPeriod.pastWeek(endingAt: now, calendar: calendar)
        let nextWeek = WeeklySummaryPeriod.nextWeek(after: now, calendar: calendar)

        let current = JackPeriodLog(
            feeds: [],
            diapers: [],
            pumps: [],
            sleeps: [
                JackSleepEvent(id: "s1", start: chicago(2026, 10, 27, 20, 0), end: chicago(2026, 10, 28, 6, 0)),
                JackSleepEvent(id: "s2", start: chicago(2026, 10, 28, 20, 0), end: chicago(2026, 10, 29, 6, 0)),
                // Today's nap so far — shouldn't count toward the per-day average.
                JackSleepEvent(id: "today", start: chicago(2026, 11, 1, 13, 0), end: chicago(2026, 11, 1, 20, 0))
            ],
            skippedRecords: 0
        )

        let summary = WeeklySummary.make(
            todos: [],
            pastWeek: pastWeek,
            nextWeek: nextWeek,
            nextWeekEventCount: 0,
            currentLog: current,
            priorLog: emptyLog,
            calendar: calendar,
            adults: []
        )

        // 10 hours each on the 2 logged completed nights = 600 min/day average.
        XCTAssertEqual(summary.sleepAverageText, "10h per day")
    }

    private func todo(
        id: String,
        assignee: HouseholdPerson?,
        isCompleted: Bool,
        completionDate: Date?,
        dueDate: Date? = nil
    ) -> ReminderItem {
        ReminderItem(
            id: id,
            title: "Task \(id)",
            notes: assignee.map { "Assigned: \($0.rawValue)" } ?? "",
            isCompleted: isCompleted,
            dueDate: dueDate,
            dueHasTime: true,
            completionDate: completionDate,
            createdAt: .distantPast,
            listID: "house",
            listName: "Erdahl House To Do’s",
            bucket: .house,
            hasAlarm: false,
            choreFrequency: nil,
            assignee: assignee
        )
    }

    private var emptyLog: JackPeriodLog {
        JackPeriodLog(feeds: [], diapers: [], pumps: [], sleeps: [], skippedRecords: 0)
    }

    private func feed(_ id: String, at date: Date, amount: Double, units: String) -> JackFeedEvent {
        JackFeedEvent(
            id: id,
            start: date,
            kind: .bottle,
            bottleAmount: amount,
            bottleUnit: VolumeUnit.parse(units),
            bottleType: nil,
            leftSeconds: nil,
            rightSeconds: nil
        )
    }

    private func chicago(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var parts = DateComponents()
        parts.calendar = calendar
        parts.timeZone = calendar.timeZone
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        parts.minute = minute
        return parts.date!
    }
}
