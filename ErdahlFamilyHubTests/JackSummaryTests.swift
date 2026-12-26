import XCTest
@testable import ErdahlFamilyHub

final class JackSummaryTests: XCTestCase {
    private var calendar: Calendar!
    private var now: Date!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US")
        now = chicago(2026, 10, 27, 15, 0)
    }

    func testTodayUsesChicagoAndKeepsYesterdaysLastDiaper() {
        let lateYesterday = chicago(2026, 10, 27, 23, 30)
        let afterMidnight = chicago(2026, 10, 28, 0, 10)
        let summary = summarize(
            now: chicago(2026, 10, 28, 0, 30),
            diapers: [
                diaper("late", at: lateYesterday, mode: "pee"),
                diaper("early", at: afterMidnight, mode: "both")
            ]
        )

        XCTAssertEqual(summary.diaperCountToday, 1)
        XCTAssertEqual(summary.lastDiaperText, "Pee and poo")
        XCTAssertEqual(summary.lastDiaperAgo, "20 min ago")
    }

    func testElapsedTimeCrossesMidnightWithoutSayingYesterday() {
        let summary = summarize(
            now: chicago(2026, 10, 28, 1, 0),
            diapers: [diaper("night", at: chicago(2026, 10, 27, 22, 0), mode: "poo")]
        )

        XCTAssertEqual(summary.diaperCountToday, 0)
        XCTAssertEqual(summary.lastDiaperText, "Poo")
        XCTAssertEqual(summary.lastDiaperAgo, "3 hr ago")
    }

    func testTimeSinceLabels() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(-30), to: now), "Just now")
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(10), to: now), "Just now")
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(-60), to: now), "1 min ago")
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(-45 * 60), to: now), "45 min ago")
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(-90 * 60), to: now), "1 hr 30 min ago")
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(-2 * 60 * 60), to: now), "2 hr ago")
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(-26 * 60 * 60), to: now), "Yesterday")
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(-48 * 60 * 60), to: now), "2 days ago")
    }

    func testShortTimeSinceFitsCareTiles() {
        let now = Date()
        XCTAssertEqual(JackSummary.shortTimeSince(from: now.addingTimeInterval(-30), to: now), "Just now")
        XCTAssertEqual(JackSummary.shortTimeSince(from: now.addingTimeInterval(-60), to: now), "1m ago")
        XCTAssertEqual(JackSummary.shortTimeSince(from: now.addingTimeInterval(-45 * 60), to: now), "45m ago")
        XCTAssertEqual(JackSummary.shortTimeSince(from: now.addingTimeInterval(-90 * 60), to: now), "1h ago")
        XCTAssertEqual(JackSummary.shortTimeSince(from: now.addingTimeInterval(-3 * 60 * 60), to: now), "3h ago")
        XCTAssertEqual(JackSummary.shortTimeSince(from: now.addingTimeInterval(-26 * 60 * 60), to: now), "Yesterday")
        XCTAssertEqual(JackSummary.shortTimeSince(from: now.addingTimeInterval(-48 * 60 * 60), to: now), "2d ago")
    }


    func testBottleTotalConvertsMixedUnitsIntoTheSavedPreference() {
        let summary = summarize(
            preferredUnits: "oz",
            feeds: [
                bottle("morning", at: chicago(2026, 10, 27, 9, 0), amount: 2, units: "oz"),
                bottle("noon", at: chicago(2026, 10, 27, 12, 0), amount: 60, units: "ml")
            ]
        )

        XCTAssertEqual(summary.feedCountToday, 2)
        XCTAssertEqual(summary.bottleTotalText, VolumeText.bothUnits(2 + 60 / VolumeUnit.millilitersPerOunce, unit: .oz))
        XCTAssertEqual(summary.lastFeedText, "Bottle · \(VolumeText.bothUnits(60, unit: .ml)) · Formula")
    }

    func testBottleTotalUsesMillilitersWhenThatIsThePreference() {
        let summary = summarize(
            preferredUnits: "ml",
            feeds: [
                bottle("morning", at: chicago(2026, 10, 27, 9, 0), amount: 2, units: "oz"),
                bottle("noon", at: chicago(2026, 10, 27, 12, 0), amount: 60, units: "ml")
            ]
        )

        XCTAssertEqual(summary.bottleTotalText, VolumeText.bothUnits(2 * VolumeUnit.millilitersPerOunce + 60, unit: .ml))
    }

    func testLatestBottleUnitWinsWhenTheAccountHasNoPreference() {
        let summary = summarize(
            preferredUnits: nil,
            locale: Locale(identifier: "fr_FR"),
            feeds: [
                bottle("morning", at: chicago(2026, 10, 27, 9, 0), amount: 60, units: "ml"),
                bottle("noon", at: chicago(2026, 10, 27, 12, 0), amount: 2, units: "oz")
            ]
        )

        XCTAssertEqual(summary.bottleTotalText, VolumeText.bothUnits(60 / VolumeUnit.millilitersPerOunce + 2, unit: .oz))
    }

    func testMissingBottleAmountStillCountsTheFeed() {
        let summary = summarize(
            preferredUnits: "oz",
            feeds: [
                bottle("empty", at: chicago(2026, 10, 27, 9, 0), amount: nil, units: "oz"),
                bottle("negative", at: chicago(2026, 10, 27, 10, 0), amount: -1, units: "oz"),
                breast("nurse", at: chicago(2026, 10, 27, 11, 0))
            ]
        )

        XCTAssertEqual(summary.feedCountToday, 3)
        XCTAssertNil(summary.bottleTotalText)
        XCTAssertEqual(summary.lastFeedText, "Nursing · 10 min")
    }

    func testPumpAndSolidsAreNotFeeds() {
        let summary = summarize(
            preferredUnits: "oz",
            feeds: [
                bottle("bottle", at: chicago(2026, 10, 27, 8, 0), amount: 2, units: "oz"),
                JackFeedEvent(id: "solids", start: chicago(2026, 10, 27, 13, 0), kind: .solids, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: nil, rightSeconds: nil)
            ],
            pumps: [
                JackPumpEvent(id: "pump", start: chicago(2026, 10, 27, 14, 0), amount: 3, unit: .oz)
            ]
        )

        // Solids still appear in the timeline/last-feed text, but neither
        // a pump nor solids count toward the feed tally.
        XCTAssertEqual(summary.feedCountToday, 1)
        XCTAssertEqual(summary.bottleTotalText, VolumeText.bothUnits(2, unit: .oz))
        XCTAssertEqual(summary.lastFeedText, "Solids")
        XCTAssertEqual(summary.recent.first?.title, "Pump · \(VolumeText.bothUnits(3, unit: .oz))")
    }

    func testShortNursingSessionDoesNotCountTowardFeedTotals() {
        let short = JackFeedEvent(id: "short", start: chicago(2026, 10, 27, 9, 0), kind: .breast, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: 30, rightSeconds: 20)
        XCTAssertFalse(short.countsTowardFeedTally)

        let summary = summarize(feeds: [
            short,
            bottle("bottle", at: chicago(2026, 10, 27, 11, 0), amount: 2, units: "oz")
        ])

        XCTAssertEqual(summary.feedCountToday, 1)
    }

    func testRecentListIsNewestFirstAndCapped() {
        let diapers = (0..<10).map { index in
            diaper("d\(index)", at: chicago(2026, 10, 27, 8, index), mode: "pee")
        }
        let summary = summarize(diapers: diapers)

        XCTAssertEqual(summary.recent.count, JackSummary.recentLimit)
        XCTAssertEqual(summary.recent.first?.title, "Pee")
        XCTAssertEqual(summary.recent.first?.timeLabel, "8:09 AM")
        XCTAssertGreaterThan(summary.recent[0].start, summary.recent[1].start)
        XCTAssertEqual(summary.diaperCountToday, 10)
    }

    func testNextFeedEstimateUsesMedianGapAndHidesWithFewerThanTwoFeeds() {
        XCTAssertNil(summarize().nextFeed)

        let oneFeed = summarize(feeds: [bottle("only", at: chicago(2026, 10, 27, 9, 0), amount: 2, units: "oz")])
        XCTAssertNil(oneFeed.nextFeed)

        let summary = summarize(feeds: [
            bottle("a", at: chicago(2026, 10, 27, 9, 0), amount: 2, units: "oz"),
            bottle("b", at: chicago(2026, 10, 27, 11, 0), amount: 2, units: "oz"),
            bottle("c", at: chicago(2026, 10, 27, 13, 30), amount: 2, units: "oz")
        ])

        XCTAssertEqual(summary.nextFeed?.timeText, "3:45 PM")
        XCTAssertEqual(summary.nextFeed?.countdownText, "in 45m")
        XCTAssertEqual(summary.nextFeed?.displayText, "Next feed ~3:45 PM (in 45m)")
    }

    func testNextFeedEstimateIgnoresSolidsAndShortNursingSessions() {
        let summary = summarize(feeds: [
            bottle("a", at: chicago(2026, 10, 27, 9, 0), amount: 2, units: "oz"),
            JackFeedEvent(id: "solids", start: chicago(2026, 10, 27, 10, 0), kind: .solids, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: nil, rightSeconds: nil),
            JackFeedEvent(id: "short", start: chicago(2026, 10, 27, 10, 30), kind: .breast, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: 20, rightSeconds: 10),
            bottle("b", at: chicago(2026, 10, 27, 11, 0), amount: 2, units: "oz"),
            bottle("c", at: chicago(2026, 10, 27, 13, 30), amount: 2, units: "oz")
        ])

        // Same median-gap result as if solids/the short session were never
        // logged — only the three bottles count.
        XCTAssertEqual(summary.nextFeed?.timeText, "3:45 PM")
    }

    func testNextFeedEstimateIgnoresFeedsOlderThan48Hours() {
        let summary = summarize(feeds: [
            bottle("stale", at: chicago(2026, 10, 24, 9, 0), amount: 2, units: "oz"),
            bottle("recent", at: chicago(2026, 10, 27, 13, 0), amount: 2, units: "oz")
        ])

        XCTAssertNil(summary.nextFeed)
    }

    func testNextNapEstimateUsesAgeBasedWindowWithoutRecentHistory() {
        let birthdate = calendar.date(byAdding: .month, value: -10, to: now)!
        let summary = summarize(
            birthdate: birthdate,
            sleeps: [sleep("last", start: chicago(2026, 10, 27, 12, 0), end: chicago(2026, 10, 27, 13, 0))]
        )

        // 10 months old falls in the 10–14 month bucket: a 3–4 hour wake
        // window, with no personalization since there's only one logged nap.
        XCTAssertEqual(summary.nextNap?.windowStart, chicago(2026, 10, 27, 16, 0))
        XCTAssertEqual(summary.nextNap?.windowEnd, chicago(2026, 10, 27, 17, 0))
        XCTAssertEqual(summary.nextNap?.rangeText, "4:00–5:00 PM")
        XCTAssertEqual(summary.nextNap?.displayText, "Next nap ~4:00–5:00 PM")
    }

    func testNextNapEstimateBlendsTowardRecentDaytimeWakeGaps() {
        let birthdate = calendar.date(byAdding: .month, value: -6, to: now)!
        let summary = summarize(
            birthdate: birthdate,
            sleeps: [
                sleep("a", start: chicago(2026, 10, 23, 9, 0), end: chicago(2026, 10, 23, 9, 30)),
                sleep("b", start: chicago(2026, 10, 23, 11, 0), end: chicago(2026, 10, 23, 11, 30)),
                sleep("c", start: chicago(2026, 10, 23, 13, 10), end: chicago(2026, 10, 23, 13, 40)),
                sleep("d", start: chicago(2026, 10, 23, 15, 30), end: chicago(2026, 10, 23, 16, 0)),
                sleep("last", start: chicago(2026, 10, 27, 12, 0), end: chicago(2026, 10, 27, 13, 0))
            ]
        )

        // Three daytime wake gaps (90, 100, 110 min) median to 100 min,
        // blended halfway with the 6-month age range (120–180 min) to 95–155
        // min — the far gap between "d" and "last" is days long and is
        // excluded as implausible.
        XCTAssertEqual(summary.nextNap?.windowStart, chicago(2026, 10, 27, 14, 35))
        XCTAssertEqual(summary.nextNap?.windowEnd, chicago(2026, 10, 27, 15, 35))
        XCTAssertEqual(summary.nextNap?.rangeText, "2:35–3:35 PM")
    }

    func testNextNapEstimateIsNilWhileAsleep() {
        let birthdate = calendar.date(byAdding: .month, value: -10, to: now)!
        let summary = summarize(
            birthdate: birthdate,
            sleeps: [sleep("last", start: chicago(2026, 10, 27, 12, 0), end: chicago(2026, 10, 27, 13, 0))],
            activeSleepStart: chicago(2026, 10, 27, 14, 0)
        )

        XCTAssertNil(summary.nextNap)
    }

    func testNextNapEstimateIsNilWithoutABirthday() {
        let summary = summarize(
            birthdate: nil,
            sleeps: [sleep("last", start: chicago(2026, 10, 27, 12, 0), end: chicago(2026, 10, 27, 13, 0))]
        )

        XCTAssertNil(summary.nextNap)
    }

    func testReportingWindowIsSevenDaysThroughTomorrowInChicago() {
        let window = JackCalendar.reportingWindow(containing: now, calendar: calendar)

        XCTAssertEqual(window.start, chicago(2026, 10, 20, 0, 0))
        XCTAssertEqual(window.end, chicago(2026, 10, 29, 0, 0))
        XCTAssertTrue(window.contains(chicago(2026, 10, 20, 0, 0)))
        XCTAssertFalse(window.contains(chicago(2026, 10, 19, 23, 59)))
    }

    func testAgeUsesTheLocalBirthday() {
        let birth = calendar.date(byAdding: .day, value: -4, to: calendar.startOfDay(for: now))!
        let summary = summarize(birthdate: birth)

        XCTAssertEqual(summary.ageText, "4 days old")
        XCTAssertEqual(JackSummary.ageText(birthdate: now, now: now, calendar: calendar), "Born today")
        let twentyEight = calendar.date(byAdding: .day, value: -28, to: now)!
        XCTAssertEqual(JackSummary.ageText(birthdate: twentyEight, now: now, calendar: calendar), "4 weeks old")
    }

    /// A preschooler used to read as "208 weeks old" — weeks had no upper
    /// bound, so it just kept counting instead of ever switching to months
    /// or years.
    func testAgeSwitchesFromWeeksToMonthsToYears() {
        let tenMonthsAgo = calendar.date(byAdding: .month, value: -10, to: now)!
        XCTAssertEqual(JackSummary.ageText(birthdate: tenMonthsAgo, now: now, calendar: calendar), "10 months old")

        let fourYearsAgo = calendar.date(byAdding: .year, value: -4, to: now)!
        XCTAssertEqual(JackSummary.ageText(birthdate: fourYearsAgo, now: now, calendar: calendar), "4 years old")

        let twentyFiveMonthsAgo = calendar.date(byAdding: .month, value: -25, to: now)!
        XCTAssertEqual(JackSummary.ageText(birthdate: twentyFiveMonthsAgo, now: now, calendar: calendar), "2 years old")
    }

    func testHourOfDayMatchesTheWallClockTimeLabelReads() {
        let dayStart = chicago(2026, 10, 27, 0, 0)
        let event = chicago(2026, 10, 27, 9, 15)

        XCTAssertEqual(JackSummary.hourOfDay(event, dayStart: dayStart, calendar: calendar), 9.25, accuracy: 0.001)
        XCTAssertEqual(JackSummary.timeLabel(event, calendar: calendar), "9:15 AM")
    }

    func testHourOfDayClampsBeforeMidnightAndAtTheNextDayToTheAxisEdges() {
        let dayStart = chicago(2026, 10, 27, 0, 0)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)!

        XCTAssertEqual(JackSummary.hourOfDay(chicago(2026, 10, 26, 23, 0), dayStart: dayStart, calendar: calendar), 0)
        XCTAssertEqual(JackSummary.hourOfDay(dayEnd, dayStart: dayStart, calendar: calendar), 24)
    }

    /// DST springs forward at 2am local on March 8, 2026 — that day only
    /// has 23 real hours between midnight and 9:15 AM, so a naive
    /// `date.timeIntervalSince(dayStart) / 3600` would read 8.25, an hour
    /// earlier than the clock a nap's own row actually shows (TestFlight
    /// 8301: a sleep mark drawn hours away from where it was logged).
    /// Reading `date`'s own wall-clock components instead keeps the two in
    /// sync on every day, DST transition or not.
    func testHourOfDaySurvivesASpringForwardDST() {
        let dayStart = chicago(2026, 3, 8, 0, 0)
        let event = chicago(2026, 3, 8, 9, 15)

        XCTAssertEqual(event.timeIntervalSince(dayStart) / 3600, 8.25, accuracy: 0.001)
        XCTAssertEqual(JackSummary.hourOfDay(event, dayStart: dayStart, calendar: calendar), 9.25, accuracy: 0.001)
    }

    // MARK: - Diaper optional details (compactDetailsText / hasAnyDetails)

    func testCompactDetailsTextIsNilWhenNoOptionalDetailIsSet() {
        let plain = JackDiaperEvent(id: "d1", start: now, kind: .pee)
        XCTAssertNil(plain.compactDetailsText)
        XCTAssertFalse(plain.hasAnyDetails)
    }

    func testCompactDetailsTextOmitsUnsetFieldsAndJoinsSetOnes() {
        let diaper = JackDiaperEvent(id: "d1", start: now, kind: .poo, stoolColor: .yellow, consistency: .seedy, dirtyAmount: .medium, hasRash: true)
        XCTAssertEqual(diaper.compactDetailsText, "Yellow · Seedy · Medium · Rash")
        XCTAssertTrue(diaper.hasAnyDetails)
    }

    func testCompactDetailsTextSkipsRashWhenExplicitlyNotedFalse() {
        let diaper = JackDiaperEvent(id: "d1", start: now, kind: .pee, wetAmount: .small, hasRash: false)
        XCTAssertEqual(diaper.compactDetailsText, "Small")
        // An explicit "no rash" is still a logged detail even though it
        // doesn't show up in the compact text.
        XCTAssertTrue(diaper.hasAnyDetails)
    }

    func testCompactDetailsTextLabelsBothWetAndDirtyAmountsForBothKind() {
        let diaper = JackDiaperEvent(id: "d1", start: now, kind: .both, wetAmount: .large, dirtyAmount: .small)
        XCTAssertEqual(diaper.compactDetailsText, "Wet Large · Dirty Small")
    }

    func testCompactDetailsTextIsNilForNoteOnlyDiaperSinceNoteIsExcludedFromTheCompactText() {
        let diaper = JackDiaperEvent(id: "d1", start: now, kind: .pee, note: "Smells different today")
        XCTAssertNil(diaper.compactDetailsText)
        XCTAssertTrue(diaper.hasAnyDetails)
    }

    private func summarize(
        now: Date? = nil,
        preferredUnits: String? = "oz",
        locale: Locale? = nil,
        birthdate: Date? = nil,
        feeds: [JackFeedEvent] = [],
        diapers: [JackDiaperEvent] = [],
        pumps: [JackPumpEvent] = [],
        sleeps: [JackSleepEvent] = [],
        activeSleepStart: Date? = nil
    ) -> JackSummary {
        JackSummary.make(
            childName: "Max",
            birthdate: birthdate,
            preferredUnits: preferredUnits,
            feeds: feeds,
            diapers: diapers,
            pumps: pumps,
            sleeps: sleeps,
            activeSleepStart: activeSleepStart,
            skippedRecords: 0,
            now: now ?? self.now,
            calendar: calendar,
            locale: locale ?? calendar.locale!
        )
    }

    private func sleep(_ id: String, start: Date, end: Date) -> JackSleepEvent {
        JackSleepEvent(id: id, start: start, end: end)
    }

    private func diaper(_ id: String, at date: Date, mode: String) -> JackDiaperEvent {
        JackDiaperEvent(id: id, start: date, kind: JackDiaperKind(rawValue: mode)!)
    }

    private func bottle(_ id: String, at date: Date, amount: Double?, units: String) -> JackFeedEvent {
        JackFeedEvent(
            id: id,
            start: date,
            kind: .bottle,
            bottleAmount: amount,
            bottleUnit: VolumeUnit(rawValue: units),
            bottleType: "Formula",
            leftSeconds: nil,
            rightSeconds: nil
        )
    }

    private func breast(_ id: String, at date: Date) -> JackFeedEvent {
        JackFeedEvent(
            id: id,
            start: date,
            kind: .breast,
            bottleAmount: nil,
            bottleUnit: nil,
            bottleType: nil,
            leftSeconds: 600,
            rightSeconds: 0
        )
    }

    private func chicago(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        return components.date!
    }

    func testNextFeedEstimateRollsForwardWhenEstimateHasPassed() {
        // Feeds at 12:00 AM and 2:24 AM -> 2h 24m gap -> raw estimate 4:48 AM.
        // At 9:41 AM, that 4:48 AM prediction has passed and must roll forward
        // past now (4:48 + 2*2h24m = 9:36 still past -> + 3*2h24m = 12:00 PM).
        let nowLateMorning = chicago(2026, 10, 27, 9, 41)
        let feeds = [
            bottle("a", at: chicago(2026, 10, 27, 0, 0), amount: 3.5, units: "oz"),
            bottle("b", at: chicago(2026, 10, 27, 2, 24), amount: 3.5, units: "oz")
        ]
        let estimate = JackSummary.nextFeedEstimate(feeds: feeds, now: nowLateMorning, calendar: calendar)
        XCTAssertNotNil(estimate)
        XCTAssertGreaterThan(estimate!.time, nowLateMorning)
        XCTAssertEqual(estimate?.timeText, "12:00 PM")
        XCTAssertNotNil(estimate?.countdownText)
    }

    func testTodosSummaryLineNeverSaysAllCaughtUpWhenDueTodayOrOverdue() {
        XCTAssertEqual(TodosSummaryLine.headline(overdue: 0, dueToday: 3), "3 due today")
        XCTAssertEqual(TodosSummaryLine.headline(overdue: 0, dueToday: 1), "1 due today")
        XCTAssertEqual(TodosSummaryLine.headline(overdue: 2, dueToday: 3), "2 overdue")
        XCTAssertEqual(TodosSummaryLine.headline(overdue: 0, dueToday: 0), "All caught up")

        let dueParts = TodosSummaryLine.parts(overdue: 0, dueToday: 3, upcoming: 3)
        XCTAssertEqual(dueParts.primary, "3 due today")
        XCTAssertEqual(dueParts.trailing, ["3 upcoming", "nothing overdue"])

        let clearParts = TodosSummaryLine.parts(overdue: 0, dueToday: 0, upcoming: 0)
        XCTAssertEqual(clearParts.primary, "All caught up")
        XCTAssertTrue(clearParts.trailing.isEmpty)
    }
}
