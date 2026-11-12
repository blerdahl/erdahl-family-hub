import XCTest
@testable import ErdahlFamilyHub

/// Broad scenario-test round: logging across times of day (midnight, DST,
/// sub-minute, future timestamps), multi-kid isolation, and the two-parent
/// cross-device dedupe matrix (`JackEventMerge`). Scenarios are generated
/// from small tables/loops rather than hand-copied, per the test plan.
final class ScenarioLoggingTests: XCTestCase {
    private var calendar: Calendar!
    private var timeZone: TimeZone!

    override func setUp() {
        super.setUp()
        timeZone = TimeZone(identifier: "America/Chicago")!
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "en_US")
    }

    private func chicago(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        return components.date!
    }

    // MARK: - 1. Logging across times of day, midnight, DST, sub-minute, future

    /// `hourOfDay` must always agree with the wall-clock hour/minute/second
    /// `calendar.component` reads back from the same date — the whole point
    /// of reading components instead of dividing elapsed seconds by 3600 (see
    /// the doc comment on `JackSummary.hourOfDay`). Checked across every hour
    /// of both 2026 DST transition days, found dynamically rather than
    /// hard-coded, plus several minute offsets.
    func testHourOfDayMatchesWallClockAcrossEveryHourOfBothDSTTransitionDays() {
        guard let springForward = timeZone.nextDaylightSavingTimeTransition(after: chicago(2026, 1, 1, 0, 0)) else {
            XCTFail("Expected a spring-forward DST transition in 2026")
            return
        }
        guard let fallBack = timeZone.nextDaylightSavingTimeTransition(after: springForward.addingTimeInterval(86400)) else {
            XCTFail("Expected a fall-back DST transition in 2026")
            return
        }

        for dayStart in [calendar.startOfDay(for: springForward), calendar.startOfDay(for: fallBack)] {
            for hour in 0..<24 {
                for minute in [0, 15, 45] {
                    guard let event = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: dayStart) else { continue }
                    let value = JackSummary.hourOfDay(event, dayStart: dayStart, calendar: calendar)
                    let wallHour = Double(calendar.component(.hour, from: event))
                    let wallMinute = Double(calendar.component(.minute, from: event))
                    let expected = min(max(wallHour + wallMinute / 60, 0), 24)
                    XCTAssertEqual(value, expected, accuracy: 0.001, "day=\(dayStart) hour=\(hour) minute=\(minute)")
                }
            }
        }
    }

    /// On the spring-forward day, naive `elapsed seconds / 3600` must diverge
    /// from the wall-clock-based `hourOfDay` for at least one afternoon hour
    /// — the exact regression `hourOfDay`'s design doc describes (TestFlight
    /// 8301). If this ever stops diverging, the DST-awareness this function
    /// exists for has silently regressed.
    func testHourOfDayDivergesFromNaiveElapsedSecondsOnSpringForwardDay() {
        guard let springForward = timeZone.nextDaylightSavingTimeTransition(after: chicago(2026, 1, 1, 0, 0)) else {
            XCTFail("Expected a spring-forward DST transition in 2026")
            return
        }
        let dayStart = calendar.startOfDay(for: springForward)
        var foundDivergence = false
        for hour in 3..<24 {
            guard let event = calendar.date(byAdding: .hour, value: hour, to: dayStart) else { continue }
            let naive = event.timeIntervalSince(dayStart) / 3600
            let wallClock = JackSummary.hourOfDay(event, dayStart: dayStart, calendar: calendar)
            if abs(naive - wallClock) > 0.01 { foundDivergence = true }
        }
        XCTAssertTrue(foundDivergence, "Expected the spring-forward day to have at least one hour where elapsed seconds and wall clock disagree")
    }

    func testSubMinuteSleepsAlwaysReadAsUnderOneMinuteWithNonNegativeDuration() {
        let start = chicago(2026, 6, 15, 13, 0)
        for seconds in [0.0, 1, 5, 15, 30, 59, 59.9] {
            let sleep = JackSleepEvent(id: "s-\(seconds)", start: start, end: start.addingTimeInterval(seconds))
            XCTAssertEqual(sleep.durationSeconds, seconds, accuracy: 0.001, "seconds=\(seconds)")
            XCTAssertEqual(JackSummary.sleepTitle(sleep), "Slept · under 1 min", "seconds=\(seconds)")
        }
    }

    func testOvernightSleepsCrossingMidnightComputeDurationAndTitleAcrossManyLengths() {
        let bedtime = chicago(2026, 6, 15, 22, 0)
        let lengths: [(hours: Double, label: String)] = [
            (1, "Slept · 1 hr"),
            (1.5, "Slept · 1 hr 30 min"),
            (8, "Slept · 8 hr"),
            (10.25, "Slept · 10 hr 15 min"),
            (12, "Slept · 12 hr")
        ]
        for (hours, label) in lengths {
            let end = bedtime.addingTimeInterval(hours * 3600)
            let sleep = JackSleepEvent(id: "sleep-\(hours)", start: bedtime, end: end)
            XCTAssertEqual(sleep.durationSeconds, hours * 3600, accuracy: 0.01, "hours=\(hours)")
            XCTAssertEqual(JackSummary.sleepTitle(sleep), label, "hours=\(hours)")
            if hours >= 2 {
                XCTAssertNotEqual(calendar.component(.day, from: bedtime), calendar.component(.day, from: end), "expected hours=\(hours) to cross midnight")
            }
        }
    }

    /// `JackSummary.make` filters "today" by calendar day, not by whether the
    /// timestamp is before `now` — a feed or diaper logged for later today
    /// (clock drift, a manual backdated/future entry) still counts.
    func testFutureTimestampedEntriesStillCountForTodayWhenSameCalendarDay() {
        let now = chicago(2026, 6, 15, 10, 0)
        let laterToday = chicago(2026, 6, 15, 23, 0)
        let summary = JackSummary.make(
            childName: "Kid",
            birthdate: nil,
            preferredUnits: "oz",
            feeds: [JackFeedEvent(id: "f1", start: laterToday, kind: .bottle, bottleAmount: 4, bottleUnit: .oz, bottleType: nil, leftSeconds: nil, rightSeconds: nil)],
            diapers: [JackDiaperEvent(id: "d1", start: laterToday, kind: .pee)],
            pumps: [],
            skippedRecords: 0,
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(summary.feedCountToday, 1)
        XCTAssertEqual(summary.diaperCountToday, 1)
        XCTAssertEqual(summary.lastFeedAgo, "Just now")
    }

    func testMidnightBoundaryKeepsYesterdaysEntriesOutOfTodaysCounts() {
        let now = chicago(2026, 6, 16, 0, 5)
        let justBeforeMidnight = chicago(2026, 6, 15, 23, 55)
        let summary = JackSummary.make(
            childName: "Kid",
            birthdate: nil,
            preferredUnits: "oz",
            feeds: [],
            diapers: [JackDiaperEvent(id: "d1", start: justBeforeMidnight, kind: .poo)],
            pumps: [],
            skippedRecords: 0,
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(summary.diaperCountToday, 0)
        XCTAssertEqual(summary.lastDiaperText, "Poo")
        XCTAssertEqual(summary.lastDiaperAgo, "10 min ago")
    }

    // MARK: - 2. Multi-kid isolation

    func testNativeLogAccessorsNeverLeakEntriesAcrossKidIDs() {
        let kidIDs = ["kid-a", "kid-b", "kid-c"]
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        var entries: [NativeLogEntry] = []
        for (kidIndex, kidID) in kidIDs.enumerated() {
            for i in 0..<5 {
                let offset = TimeInterval(kidIndex * 100_000 + i * 600)
                entries.append(NativeLogEntry.feed(
                    id: "\(kidID)-feed-\(i)", kidID: kidID, start: base.addingTimeInterval(offset),
                    fields: NativeFeedFields(feedKind: .bottle, bottleAmount: 4, bottleUnit: .oz, leftSeconds: nil, rightSeconds: nil, solidFoodID: nil)
                ))
                entries.append(NativeLogEntry.diaper(id: "\(kidID)-diaper-\(i)", kidID: kidID, start: base.addingTimeInterval(offset + 60), kind: .pee))
                entries.append(NativeLogEntry.sleep(id: "\(kidID)-sleep-\(i)", kidID: kidID, start: base.addingTimeInterval(offset + 120), end: base.addingTimeInterval(offset + 1800)))
            }
        }

        for kidID in kidIDs {
            let feeds = entries.feedEvents(forKidID: kidID)
            let diapers = entries.diaperEvents(forKidID: kidID)
            let sleeps = entries.sleepEvents(forKidID: kidID)
            XCTAssertEqual(feeds.count, 5, "kidID=\(kidID)")
            XCTAssertEqual(diapers.count, 5, "kidID=\(kidID)")
            XCTAssertEqual(sleeps.count, 5, "kidID=\(kidID)")
            for feed in feeds { XCTAssertTrue(feed.id.hasPrefix(kidID), "feed \(feed.id) leaked under kidID=\(kidID)") }
            for diaper in diapers { XCTAssertTrue(diaper.id.hasPrefix(kidID), "diaper \(diaper.id) leaked under kidID=\(kidID)") }
            for sleep in sleeps { XCTAssertTrue(sleep.id.hasPrefix(kidID), "sleep \(sleep.id) leaked under kidID=\(kidID)") }
        }
    }

    func testActiveSleepIsScopedToItsOwnKidAndNeverReturnsAnotherKidsRunningSleep() {
        let kidA = "kid-a"
        let kidB = "kid-b"
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let entries = [
            NativeLogEntry.sleep(id: "a-active", kidID: kidA, start: base, end: nil),
            NativeLogEntry.sleep(id: "b-active", kidID: kidB, start: base.addingTimeInterval(60), end: nil)
        ]
        XCTAssertEqual(entries.activeSleep(forKidID: kidA)?.id, "a-active")
        XCTAssertEqual(entries.activeSleep(forKidID: kidB)?.id, "b-active")
        XCTAssertNil(entries.activeSleep(forKidID: "kid-c"))
    }

    // MARK: - 3. Two-parent concurrent logs: dedupedAcrossDevices matrix

    private func expectedCrossDeviceDuplicate(
        delta: TimeInterval,
        loggedByA: String?,
        loggedByB: String?,
        detailsSame: Bool
    ) -> Bool {
        let loggedByDiffers = loggedByA != nil && loggedByB != nil && loggedByA != loggedByB
        return delta <= JackEventMerge.duplicateWindow && loggedByDiffers && detailsSame
    }

    func testDedupedAcrossDevicesDiaperMatrixOfDeltasLoggedByAndDetails() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let deltas: [TimeInterval] = [0, 59, 119, 120, 121, 600]
        let loggedByPairs: [(String?, String?)] = [("ben", "jordyn"), ("ben", "ben"), (nil, "ben"), (nil, nil)]
        for delta in deltas {
            for (loggedByA, loggedByB) in loggedByPairs {
                for detailsSame in [true, false] {
                    var a = NativeLogEntry.diaper(id: "a", kidID: "kid", start: base, kind: .pee)
                    a.loggedBy = loggedByA
                    var b = NativeLogEntry.diaper(id: "b", kidID: "kid", start: base.addingTimeInterval(delta), kind: detailsSame ? .pee : .poo)
                    b.loggedBy = loggedByB

                    let deduped = JackEventMerge.dedupedAcrossDevices([a, b])
                    let expectDuplicate = expectedCrossDeviceDuplicate(delta: delta, loggedByA: loggedByA, loggedByB: loggedByB, detailsSame: detailsSame)
                    XCTAssertEqual(
                        deduped.count,
                        expectDuplicate ? 1 : 2,
                        "delta=\(delta) loggedBy=(\(loggedByA ?? "nil"),\(loggedByB ?? "nil")) detailsSame=\(detailsSame)"
                    )
                }
            }
        }
    }

    func testDedupedAcrossDevicesBottleFeedMatrixOfDeltasLoggedByAndAmountTolerance() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let deltas: [TimeInterval] = [0, 59, 119, 120, 121, 600]
        let loggedByPairs: [(String?, String?)] = [("ben", "jordyn"), ("ben", "ben"), (nil, "ben"), (nil, nil)]
        for delta in deltas {
            for (loggedByA, loggedByB) in loggedByPairs {
                for sameAmount in [true, false] {
                    var a = NativeLogEntry.feed(
                        id: "a", kidID: "kid", start: base,
                        fields: NativeFeedFields(feedKind: .bottle, bottleAmount: 4, bottleUnit: .oz, leftSeconds: nil, rightSeconds: nil, solidFoodID: nil)
                    )
                    a.loggedBy = loggedByA
                    // 4 oz vs 8 oz is ~118 mL apart, well outside the 15 mL tolerance.
                    let bAmount: Double = sameAmount ? 4 : 8
                    var b = NativeLogEntry.feed(
                        id: "b", kidID: "kid", start: base.addingTimeInterval(delta),
                        fields: NativeFeedFields(feedKind: .bottle, bottleAmount: bAmount, bottleUnit: .oz, leftSeconds: nil, rightSeconds: nil, solidFoodID: nil)
                    )
                    b.loggedBy = loggedByB

                    let deduped = JackEventMerge.dedupedAcrossDevices([a, b])
                    let expectDuplicate = expectedCrossDeviceDuplicate(delta: delta, loggedByA: loggedByA, loggedByB: loggedByB, detailsSame: sameAmount)
                    XCTAssertEqual(
                        deduped.count,
                        expectDuplicate ? 1 : 2,
                        "delta=\(delta) loggedBy=(\(loggedByA ?? "nil"),\(loggedByB ?? "nil")) sameAmount=\(sameAmount)"
                    )
                }
            }
        }
    }

    func testDedupedAcrossDevicesSleepMatrixOfDeltasAndLoggedBy() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let deltas: [TimeInterval] = [0, 59, 119, 120, 121, 600]
        let loggedByPairs: [(String?, String?)] = [("ben", "jordyn"), ("ben", "ben"), (nil, "ben"), (nil, nil)]
        for delta in deltas {
            for (loggedByA, loggedByB) in loggedByPairs {
                var a = NativeLogEntry.sleep(id: "a", kidID: "kid", start: base)
                a.loggedBy = loggedByA
                var b = NativeLogEntry.sleep(id: "b", kidID: "kid", start: base.addingTimeInterval(delta))
                b.loggedBy = loggedByB

                let deduped = JackEventMerge.dedupedAcrossDevices([a, b])
                let expectDuplicate = expectedCrossDeviceDuplicate(delta: delta, loggedByA: loggedByA, loggedByB: loggedByB, detailsSame: true)
                XCTAssertEqual(deduped.count, expectDuplicate ? 1 : 2, "delta=\(delta) loggedBy=(\(loggedByA ?? "nil"),\(loggedByB ?? "nil"))")
            }
        }
    }

    func testHuckleberryVsNativeFeedMergeMatrixOfOffsetsAndKind() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let offsets: [TimeInterval] = [-300, -121, -120, -61, -60, -1, 0, 1, 60, 61, 119, 120, 121, 300]
        for offset in offsets {
            for sameKind in [true, false] {
                let native = JackFeedEvent(id: "n1", start: base, kind: .bottle, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: nil, rightSeconds: nil)
                let huckleberry = JackFeedEvent(id: "h1", start: base.addingTimeInterval(offset), kind: sameKind ? .bottle : .breast, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: nil, rightSeconds: nil)
                let merged = JackEventMerge.merge(huckleberry: [huckleberry], native: [native], start: \.start, sameKind: { $0.kind == $1.kind })
                let expectDrop = sameKind && abs(offset) <= JackEventMerge.duplicateWindow
                XCTAssertEqual(merged.count, expectDrop ? 1 : 2, "offset=\(offset) sameKind=\(sameKind)")
            }
        }
    }

    func testDedupedAcrossDevicesHandlesFiveThousandEntriesQuickly() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        var entries: [NativeLogEntry] = []
        entries.reserveCapacity(5000)
        for i in 0..<5000 {
            var entry = NativeLogEntry.diaper(id: "e\(i)", kidID: "kid", start: base.addingTimeInterval(TimeInterval(i) * 30), kind: i % 2 == 0 ? .pee : .poo)
            entry.loggedBy = i % 2 == 0 ? "ben" : "jordyn"
            entries.append(entry)
        }
        let started = CFAbsoluteTimeGetCurrent()
        let deduped = JackEventMerge.dedupedAcrossDevices(entries)
        let elapsed = CFAbsoluteTimeGetCurrent() - started
        XCTAssertLessThan(elapsed, 1.0, "dedupedAcrossDevices took \(elapsed)s for 5000 entries, expected < 1s")
        XCTAssertLessThanOrEqual(deduped.count, entries.count)
        XCTAssertGreaterThan(deduped.count, 0)
    }

    // MARK: - 4. Empty and huge datasets (JackSummary and WeeklyPatterns)

    func testJackSummaryWithNoEntriesAtAllIsSafe() {
        let now = chicago(2026, 6, 15, 12, 0)
        let summary = JackSummary.make(
            childName: "Kid", birthdate: nil, preferredUnits: nil,
            feeds: [], diapers: [], pumps: [], sleeps: [],
            skippedRecords: 0, now: now, calendar: calendar
        )
        XCTAssertEqual(summary.feedCountToday, 0)
        XCTAssertEqual(summary.diaperCountToday, 0)
        XCTAssertNil(summary.lastFeedText)
        XCTAssertNil(summary.lastDiaperText)
        XCTAssertNil(summary.nextFeed)
        XCTAssertTrue(summary.recent.isEmpty)
    }

    func testJackSummaryWithTenThousandEntriesComputesCountsConsistentlyWithTheInput() {
        let now = chicago(2026, 6, 15, 12, 0)
        var feeds: [JackFeedEvent] = []
        var diapers: [JackDiaperEvent] = []
        feeds.reserveCapacity(10_000)
        diapers.reserveCapacity(10_000)
        for i in 0..<10_000 {
            let start = now.addingTimeInterval(TimeInterval(-i * 300))
            feeds.append(JackFeedEvent(id: "f\(i)", start: start, kind: .bottle, bottleAmount: 2, bottleUnit: .oz, bottleType: nil, leftSeconds: nil, rightSeconds: nil))
            diapers.append(JackDiaperEvent(id: "d\(i)", start: start, kind: .pee))
        }

        let expectedFeedsToday = feeds.filter { calendar.isDate($0.start, inSameDayAs: now) }.count
        let expectedDiapersToday = diapers.filter { calendar.isDate($0.start, inSameDayAs: now) }.count

        let summary = JackSummary.make(
            childName: "Kid", birthdate: nil, preferredUnits: "oz",
            feeds: feeds, diapers: diapers, pumps: [], sleeps: [],
            skippedRecords: 0, now: now, calendar: calendar
        )
        XCTAssertEqual(summary.feedCountToday, expectedFeedsToday)
        XCTAssertEqual(summary.diaperCountToday, expectedDiapersToday)
        XCTAssertEqual(summary.recent.count, JackSummary.recentLimit)
    }

    func testWeeklyPatternsWithNoDataHasSevenEmptyDaysAndNoInsights() {
        let now = chicago(2026, 6, 15, 12, 0)
        let data = WeeklyPatternsData.make(feeds: [], sleeps: [], preferredUnits: nil, now: now, calendar: calendar, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(data.days.count, Entitlements.freeHistoryDays)
        XCTAssertFalse(data.hasData)
        XCTAssertTrue(data.days.allSatisfy { $0.feedCount == 0 && $0.sleepHours == 0 })
    }

    func testWeeklyPatternsWithThousandsOfFeedsAndSleepsStaysWithinSevenDays() {
        let now = chicago(2026, 6, 15, 12, 0)
        var feeds: [JackFeedEvent] = []
        for i in 0..<5000 {
            let day = -(i % 7)
            guard let dayDate = calendar.date(byAdding: .day, value: day, to: now) else { continue }
            feeds.append(JackFeedEvent(id: "f\(i)", start: dayDate.addingTimeInterval(TimeInterval(i % 1000)), kind: .bottle, bottleAmount: 2, bottleUnit: .oz, bottleType: nil, leftSeconds: nil, rightSeconds: nil))
        }
        var sleeps: [JackSleepEvent] = []
        for i in 0..<2000 {
            let day = -(i % 7)
            guard let dayDate = calendar.date(byAdding: .day, value: day, to: now) else { continue }
            let start = dayDate.addingTimeInterval(TimeInterval(i % 500))
            sleeps.append(JackSleepEvent(id: "s\(i)", start: start, end: start.addingTimeInterval(1800)))
        }

        let data = WeeklyPatternsData.make(feeds: feeds, sleeps: sleeps, preferredUnits: "oz", now: now, calendar: calendar, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(data.days.count, Entitlements.freeHistoryDays)
        XCTAssertTrue(data.hasData)
        let totalFeedCount = data.days.reduce(0) { $0 + $1.feedCount }
        XCTAssertGreaterThan(totalFeedCount, 0)
        XCTAssertLessThanOrEqual(totalFeedCount, feeds.count)
    }
}
