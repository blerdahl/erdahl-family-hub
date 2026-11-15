import XCTest
@testable import ErdahlFamilyHub

final class JackInsightsTests: XCTestCase {
    private var calendar: Calendar!
    private var now: Date!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US")
        now = chicago(2026, 10, 27, 15, 0)
    }

    func testTrendsExcludeTodayAndDaysWithNoLogs() {
        // 7 days ending today: today has a huge feed count that would skew
        // the "recent" average if it were included — it shouldn't be, since
        // it's still in progress. Two of the completed days have no feeds
        // logged at all and should be excluded from the average rather than
        // counted as a zero.
        let days: [JackChartDay] = [
            day(daysAgo: 6, feedCount: 8, diaperCount: 6, sleepMinutes: 600),
            day(daysAgo: 5, feedCount: 0, diaperCount: 0, sleepMinutes: 0),
            day(daysAgo: 4, feedCount: 8, diaperCount: 6, sleepMinutes: 600),
            day(daysAgo: 3, feedCount: 8, diaperCount: 6, sleepMinutes: 600),
            day(daysAgo: 2, feedCount: 0, diaperCount: 0, sleepMinutes: 0),
            day(daysAgo: 1, feedCount: 8, diaperCount: 6, sleepMinutes: 600),
            day(daysAgo: 0, feedCount: 99, diaperCount: 99, sleepMinutes: 9999)
        ]
        let dashboard = JackDashboardData(days: days, showsMilk: false, milkUnit: nil, averageFeedInterval: nil)
        let insights = JackInsightsData.make(birthdate: nil, dashboard: dashboard, feeds: [], now: now, calendar: calendar)

        let feedsTrend = insights.trends.first { $0.title == "Feeds/day" }
        XCTAssertEqual(feedsTrend?.direction, .flat)
        XCTAssertEqual(feedsTrend?.detailText, "8.0/day vs 8.0/day earlier")

        let diapersTrend = insights.trends.first { $0.title == "Diapers" }
        XCTAssertEqual(diapersTrend?.detailText, "6.0/day vs 6.0/day earlier")
    }

    func testMilkProjectionHiddenBeforeSixAM() {
        let early = chicago(2026, 10, 27, 5, 59)
        let dashboard = JackDashboardData(
            days: [
                day(daysAgo: 2, feedCount: 1, diaperCount: 0, sleepMinutes: 0, milk: 4),
                day(daysAgo: 1, feedCount: 1, diaperCount: 0, sleepMinutes: 0, milk: 4),
                day(daysAgo: 0, feedCount: 0, diaperCount: 0, sleepMinutes: 0, milk: 0)
            ],
            showsMilk: true,
            milkUnit: .oz,
            averageFeedInterval: nil
        )
        let insights = JackInsightsData.make(birthdate: nil, dashboard: dashboard, feeds: [], now: early, calendar: calendar)
        XCTAssertNil(insights.milkProjection)
    }

    func testMilkProjectionHiddenWithFewerThanTwoPriorDaysOfBottleHistory() {
        let afternoon = chicago(2026, 10, 27, 14, 0)
        let dashboard = JackDashboardData(
            days: [
                day(daysAgo: 2, feedCount: 0, diaperCount: 0, sleepMinutes: 0, milk: 0),
                day(daysAgo: 1, feedCount: 1, diaperCount: 0, sleepMinutes: 0, milk: 4),
                day(daysAgo: 0, feedCount: 0, diaperCount: 0, sleepMinutes: 0, milk: 0)
            ],
            showsMilk: true,
            milkUnit: .oz,
            averageFeedInterval: nil
        )
        let insights = JackInsightsData.make(birthdate: nil, dashboard: dashboard, feeds: [], now: afternoon, calendar: calendar)
        XCTAssertNil(insights.milkProjection)
    }

    func testMilkProjectionComparesTodaySoFarAgainstPriorDaysAtTheSameClockTime() {
        let twoPM = chicago(2026, 10, 27, 14, 0)
        let feeds: [JackFeedEvent] = [
            // Two days ago: 2oz before 2pm (counts), 5oz after 2pm (doesn't).
            bottle("a", at: chicago(2026, 10, 25, 8, 0), amount: 2),
            bottle("b", at: chicago(2026, 10, 25, 16, 0), amount: 5),
            // Yesterday: 3oz before 2pm.
            bottle("c", at: chicago(2026, 10, 26, 9, 0), amount: 3),
            // Today: 1oz so far, before the 2pm cutoff.
            bottle("d", at: chicago(2026, 10, 27, 8, 0), amount: 1)
        ]
        let dashboard = JackDashboardData.make(
            feeds: feeds,
            diapers: [],
            preferredUnits: "oz",
            now: twoPM,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        let insights = JackInsightsData.make(birthdate: nil, dashboard: dashboard, feeds: feeds, now: twoPM, calendar: calendar)

        XCTAssertEqual(insights.milkProjection?.projectedText, "1 oz")
        XCTAssertEqual(insights.milkProjection?.averageText, "2.5 oz")
    }

    private func day(daysAgo: Int, feedCount: Int, diaperCount: Int, sleepMinutes: Double, milk: Double = 0) -> JackChartDay {
        let base: Date = now
        let start: Date = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: base)) ?? base
        return JackChartDay(start: start, feedCount: feedCount, milk: milk, wet: diaperCount, dirty: 0, both: 0, dry: 0, sleepMinutes: sleepMinutes)
    }

    private func bottle(_ id: String, at date: Date, amount: Double) -> JackFeedEvent {
        JackFeedEvent(id: id, start: date, kind: .bottle, bottleAmount: amount, bottleUnit: .oz, bottleType: nil, leftSeconds: nil, rightSeconds: nil)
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
