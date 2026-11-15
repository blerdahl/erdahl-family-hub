import XCTest
@testable import ErdahlFamilyHub

final class WeeklyPatternsTests: XCTestCase {
    private var calendar: Calendar!
    private var now: Date!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US")
        // A Tuesday.
        now = chicago(2026, 10, 27, 15, 0)
    }

    func testMakeBucketsFeedsAndSleepsIntoTheLastSevenDays() {
        let data = WeeklyPatternsData.make(
            feeds: [feed("today", at: now)],
            sleeps: [sleep("last-night", start: chicago(2026, 10, 26, 20, 0), end: chicago(2026, 10, 27, 6, 0))],
            preferredUnits: nil,
            now: now,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )

        XCTAssertEqual(data.days.count, Entitlements.freeHistoryDays)
        XCTAssertEqual(data.days.last?.feedCount, 1)
        let nightDay = data.days.first { calendar.isDate($0.date, inSameDayAs: chicago(2026, 10, 26, 0, 0)) }
        XCTAssertEqual(nightDay?.sleepHours ?? 0, 10, accuracy: 0.01)
    }

    func testFeedCountExcludesSolidsAndShortNursingSessions() {
        let shortNurse = JackFeedEvent(id: "short", start: now, kind: .breast, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: 20, rightSeconds: 10)
        let solids = JackFeedEvent(id: "solids", start: now, kind: .solids, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: nil, rightSeconds: nil)
        let data = WeeklyPatternsData.make(
            feeds: [feed("real", at: now), shortNurse, solids],
            sleeps: [],
            preferredUnits: nil,
            now: now,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        XCTAssertEqual(data.days.last?.feedCount, 1)
    }

    func testTrendExcludesSolidsFromAverageFeedsPerDay() {
        var feeds: [JackFeedEvent] = []
        for offset in 0..<28 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
            feeds.append(feed("f-\(offset)", at: day))
            feeds.append(JackFeedEvent(id: "solids-\(offset)", start: day, kind: .solids, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: nil, rightSeconds: nil))
        }
        let weeks = WeeklyPatternTrendWeek.trend(feeds: feeds, sleeps: [], now: now, calendar: calendar)
        for week in weeks {
            XCTAssertEqual(week.averageFeedsPerDay, 1, accuracy: 0.01)
        }
    }

    func testBottleAmountIsConvertedToThePreferredUnit() {
        let data = WeeklyPatternsData.make(
            feeds: [bottleFeed("bottle", at: now, amount: 4, unit: .oz)],
            sleeps: [],
            preferredUnits: "ml",
            now: now,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )

        XCTAssertEqual(data.milkUnit, .ml)
        let today = data.days.last
        XCTAssertEqual(today?.bottleAmount ?? 0, VolumeUnit.ml.amount(4, convertedFrom: .oz), accuracy: 0.01)
    }

    func testNursingMinutesSumsLeftAndRightSeconds() {
        let feed = JackFeedEvent(id: "nurse", start: now, kind: .breast, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: 300, rightSeconds: 120)
        let data = WeeklyPatternsData.make(
            feeds: [feed],
            sleeps: [],
            preferredUnits: nil,
            now: now,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        XCTAssertEqual(data.days.last?.nursingMinutes ?? 0, 7, accuracy: 0.01)
    }

    func testLongestSleepStretchInsightNamesTheWeekdayAndDuration() {
        // Tuesday night, 2026-10-27, 8:00pm -> Wednesday 4:10am: 8h 10m.
        let longSleep = sleep("long", start: chicago(2026, 10, 27, 20, 0), end: chicago(2026, 10, 28, 4, 10))
        let data = WeeklyPatternsData.make(
            feeds: [],
            sleeps: [longSleep],
            preferredUnits: nil,
            now: chicago(2026, 10, 28, 15, 0),
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        let insight = data.insights.first { $0.contains("Longest sleep stretch") }
        XCTAssertNotNil(insight)
        XCTAssertTrue(insight?.contains("Tuesday night") ?? false, insight ?? "nil")
        XCTAssertTrue(insight?.contains("8 hr 10 min") ?? false, insight ?? "nil")
    }

    func testFeedInsightReadsSteadyWhenThisWeekMatchesLastWeek() {
        var feeds: [JackFeedEvent] = []
        // 8 feeds/day for the current 7-day window and the prior 7-day window.
        for offset in 0..<14 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
            for feedIndex in 0..<8 {
                feeds.append(feed("f-\(offset)-\(feedIndex)", at: day))
            }
        }
        let data = WeeklyPatternsData.make(
            feeds: feeds,
            sleeps: [],
            preferredUnits: nil,
            now: now,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        let insight = data.insights.first { $0.contains("Feeds are averaging") }
        XCTAssertNotNil(insight)
        XCTAssertTrue(insight?.contains("steady vs last week") ?? false, insight ?? "nil")
    }

    func testFeedInsightReadsUpWhenThisWeekHasMoreFeedsThanLastWeek() {
        var feeds: [JackFeedEvent] = []
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
            for feedIndex in 0..<10 {
                feeds.append(feed("current-\(offset)-\(feedIndex)", at: day))
            }
        }
        for offset in 7..<14 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
            for feedIndex in 0..<4 {
                feeds.append(feed("prior-\(offset)-\(feedIndex)", at: day))
            }
        }
        let data = WeeklyPatternsData.make(
            feeds: feeds,
            sleeps: [],
            preferredUnits: nil,
            now: now,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        let insight = data.insights.first { $0.contains("Feeds are averaging") }
        XCTAssertNotNil(insight)
        XCTAssertTrue(insight?.contains("up from") ?? false, insight ?? "nil")
    }

    func testBedtimeDriftInsightReportsLaterBedtime() {
        var sleeps: [JackSleepEvent] = []
        // This week: bedtime ~9:00pm each night. Last week: ~8:30pm each night.
        for offset in 0..<7 {
            guard let night = calendar.date(byAdding: .day, value: -offset, to: now),
                  let start = calendar.date(bySettingHour: 21, minute: 0, second: 0, of: night) else { continue }
            sleeps.append(sleep("this-\(offset)", start: start, end: start.addingTimeInterval(8 * 3600)))
        }
        for offset in 7..<14 {
            guard let night = calendar.date(byAdding: .day, value: -offset, to: now),
                  let start = calendar.date(bySettingHour: 20, minute: 30, second: 0, of: night) else { continue }
            sleeps.append(sleep("prior-\(offset)", start: start, end: start.addingTimeInterval(8 * 3600)))
        }
        let data = WeeklyPatternsData.make(
            feeds: [],
            sleeps: sleeps,
            preferredUnits: nil,
            now: now,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        let insight = data.insights.first { $0.contains("Bedtime has drifted") }
        XCTAssertNotNil(insight)
        XCTAssertTrue(insight?.contains("later") ?? false, insight ?? "nil")
        XCTAssertTrue(insight?.contains("30 min") ?? false, insight ?? "nil")
    }

    func testTrendReturnsFourWeeksOldestFirst() {
        var feeds: [JackFeedEvent] = []
        for offset in 0..<28 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
            feeds.append(feed("f-\(offset)", at: day))
        }
        let weeks = WeeklyPatternTrendWeek.trend(feeds: feeds, sleeps: [], now: now, calendar: calendar)
        XCTAssertEqual(weeks.count, 4)
        XCTAssertTrue(weeks[0].weekStart < weeks[3].weekStart)
        for week in weeks {
            XCTAssertEqual(week.averageFeedsPerDay, 1, accuracy: 0.01)
        }
    }

    // MARK: - Helpers

    private func chicago(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        return calendar.date(from: components) ?? Date()
    }

    private func feed(_ id: String, at date: Date) -> JackFeedEvent {
        JackFeedEvent(id: id, start: date, kind: .breast, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: 300, rightSeconds: nil)
    }

    private func bottleFeed(_ id: String, at date: Date, amount: Double, unit: VolumeUnit) -> JackFeedEvent {
        JackFeedEvent(id: id, start: date, kind: .bottle, bottleAmount: amount, bottleUnit: unit, bottleType: nil, leftSeconds: nil, rightSeconds: nil)
    }

    private func sleep(_ id: String, start: Date, end: Date) -> JackSleepEvent {
        JackSleepEvent(id: id, start: start, end: end)
    }
}
