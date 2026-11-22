import XCTest
@testable import ErdahlFamilyHub

/// Broad scenario-test round: Groceries & Pantry summaries at scale, the
/// Trip details sheet's pure helpers (store route, meals, essentials, pantry
/// restock ideas, week-over-week history), the Schedule week strip, and kids
/// logging through a real `JackNativeLogStore` backed by a temp-file
/// `FamilySyncStore` so saves/deletes/active-sleep all run through the
/// actual store rather than hand-built fixtures.
final class ScenarioGroceriesScheduleKidsTests: XCTestCase {

    private var chicago: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        chicago.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func grocery(id: String, title: String, aisle: GroceryAisle, isCompleted: Bool = false) -> ReminderItem {
        ReminderItem(
            id: id, title: title, notes: "Aisle: \(aisle.title)", isCompleted: isCompleted, dueDate: nil, dueHasTime: false,
            completionDate: isCompleted ? Date() : nil, createdAt: .distantPast, listID: ReminderBucket.groceries.appListID,
            listName: "Groceries and household goods", bucket: .groceries, hasAlarm: false, choreFrequency: nil, assignee: nil
        )
    }

    private func pantryItem(id: String, title: String, low: Bool = false, dueDate: Date? = nil, isCompleted: Bool = false) -> ReminderItem {
        ReminderItem(
            id: id, title: title, notes: PantryTag.notes(quantity: nil, unit: nil, category: nil, low: low, body: ""), isCompleted: isCompleted,
            dueDate: dueDate, dueHasTime: false, completionDate: nil, createdAt: .distantPast, listID: ReminderBucket.pantry.appListID,
            listName: "Pantry", bucket: .pantry, hasAlarm: false, choreFrequency: nil, assignee: nil
        )
    }

    // MARK: - Groceries & Pantry summaries at scale

    func testGroceryTripSummaryAcrossEveryAisleAtOnceFractionsSumToOne() {
        var items: [ReminderItem] = []
        for aisle in GroceryAisle.allCases {
            items.append(grocery(id: aisle.rawValue, title: "Item for \(aisle.rawValue)", aisle: aisle))
        }
        let summary = GroceryTripSummary.make(from: items)
        XCTAssertEqual(summary.slices.count, GroceryAisle.allCases.count)
        XCTAssertEqual(Set(summary.slices.map(\.aisle)), Set(GroceryAisle.allCases))
        let totalFraction = summary.slices.reduce(0) { $0 + $1.fraction }
        XCTAssertEqual(totalFraction, 1.0, accuracy: 0.0001)
    }

    func testGroceryAndPantrySummariesHandleOneThousandItems() {
        var groceries: [ReminderItem] = []
        for index in 0..<1000 {
            let aisle = GroceryAisle.allCases[index % GroceryAisle.allCases.count]
            groceries.append(grocery(id: "g\(index)", title: "Item \(index)", aisle: aisle, isCompleted: index % 3 == 0))
        }
        let groceryContent = GroceryTripSummary.make(from: groceries)
        XCTAssertEqual(groceryContent.totalCount, 1000)
        XCTAssertEqual(groceryContent.checkedCount, groceries.filter(\.isCompleted).count)

        var pantry: [ReminderItem] = []
        for index in 0..<1000 {
            pantry.append(pantryItem(id: "p\(index)", title: "Pantry \(index)", low: index % 5 == 0, dueDate: index % 7 == 0 ? date(2026, 11, 1) : nil))
        }
        let pantryContent = PantryGlanceSummary.make(from: pantry, now: date(2026, 11, 18), calendar: chicago)
        XCTAssertEqual(pantryContent.totalCount, 1000)
        XCTAssertGreaterThan(pantryContent.lowCount, 0)
    }

    // MARK: - Trip details: low-stock suggestions dedupe against quantities

    func testLowStockSuggestionsDedupeIgnoresGroceryQuantityPrefixes() {
        let pantry = [pantryItem(id: "p1", title: "Milk", low: true), pantryItem(id: "p2", title: "Rice", low: true)]
        let groceries = [grocery(id: "g1", title: "2 cups Milk", aisle: .dairy)]
        let ideas = GroceryTripDetail.lowStockSuggestions(pantry: pantry, groceries: groceries, now: date(2026, 11, 18), calendar: chicago)
        XCTAssertEqual(ideas.map(\.title), ["Rice"], "milk is already on the grocery list (as '2 cups Milk') so it must not be suggested again")
    }

    // MARK: - Trip details: week-over-week history across year boundaries

    func testWeeklyHistoryCrossesAYearBoundaryCleanly() {
        let now = date(2027, 1, 3, 12)
        let dates = [date(2026, 12, 28, 8), date(2026, 12, 30, 8), date(2027, 1, 1, 8), date(2027, 1, 2, 8)]
        let buckets = GroceryTripDetail.weeklyHistory(dates: dates, now: now, calendar: chicago, weeks: 6)
        XCTAssertEqual(buckets.count, 6)
        let totalCounted = buckets.reduce(0) { $0 + $1.count }
        XCTAssertEqual(totalCounted, dates.count)
        XCTAssertTrue(zip(buckets, buckets.dropFirst()).allSatisfy { $0.start < $1.start })
    }

    func testMostBoughtSinceFilterExcludesOlderRecords() {
        let recent = date(2026, 11, 15, 8)
        let old = date(2026, 1, 1, 8)
        let records = [
            GroceryPurchaseRecord(key: "milk", displayName: "Milk", date: recent),
            GroceryPurchaseRecord(key: "milk", displayName: "Milk", date: old),
            GroceryPurchaseRecord(key: "eggs", displayName: "Eggs", date: old)
        ]
        let sinceRecent = GroceryTripDetail.mostBought(records: records, since: date(2026, 11, 1, 0))
        XCTAssertEqual(sinceRecent.map(\.name), ["Milk"])
        XCTAssertEqual(sinceRecent.first?.count, 1)

        let everything = GroceryTripDetail.mostBought(records: records, since: nil)
        XCTAssertEqual(Set(everything.map(\.name)), ["Milk", "Eggs"])
    }

    // MARK: - GroceryPurchaseHistory: 500-record cap and the completion seeder

    func testGroceryPurchaseHistoryCapsAtFiveHundredRecordsOldestFirst() {
        let suite = "ScenarioGroceriesScheduleKidsTests.history.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        addTeardownBlock {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        }

        for index in 0..<520 {
            GroceryPurchaseHistory.record(titles: ["Item \(index)"], date: Date(timeIntervalSince1970: TimeInterval(index)), defaults: defaults)
        }
        let records = GroceryPurchaseHistory.records(defaults: defaults)
        XCTAssertEqual(records.count, GroceryPurchaseHistory.maxRecords)
        XCTAssertEqual(records.first?.displayName, "Item 20", "the oldest 20 records must have been dropped to stay at the cap")
        XCTAssertEqual(records.last?.displayName, "Item 519")
    }

    func testGroceryPurchaseHistorySeederOnlyReturnsNewlyCompletedItemsAndForgetsUncompletedOnes() {
        let completions = [
            GroceryPurchaseHistorySeeder.Completion(id: "a", title: "Milk", date: date(2026, 11, 1)),
            GroceryPurchaseHistorySeeder.Completion(id: "b", title: "Eggs", date: date(2026, 11, 2))
        ]
        let first = GroceryPurchaseHistorySeeder.pending(completions: completions, recorded: [])
        XCTAssertEqual(Set(first.pending.map(\.id)), ["a", "b"])
        XCTAssertEqual(first.recorded, ["a", "b"])

        // Nothing new the second time around.
        let second = GroceryPurchaseHistorySeeder.pending(completions: completions, recorded: first.recorded)
        XCTAssertTrue(second.pending.isEmpty)

        // "a" was unchecked and is no longer completed; a later re-completion must record it again.
        let thirdRecorded = first.recorded.subtracting(["a"])
        let fourth = GroceryPurchaseHistorySeeder.pending(completions: completions, recorded: thirdRecorded)
        XCTAssertEqual(fourth.pending.map(\.id), ["a"])
    }

    // MARK: - WeekCalendar across every week of 2026, a leap day, and both first-weekday conventions

    func testWeekCalendarCoversEveryWeekOf2026AcrossBothFirstWeekdayConventionsAndMultipleTimeZones() {
        for zoneID in ["America/Chicago", "UTC", "Asia/Tokyo"] {
            for firstWeekday in [1, 2] {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = TimeZone(identifier: zoneID)!
                calendar.locale = Locale(identifier: "en_US_POSIX")
                calendar.firstWeekday = firstWeekday
                for weekOffset in 0..<52 {
                    guard let day = calendar.date(byAdding: .weekOfYear, value: weekOffset, to: calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 12))!) else { continue }
                    let start = WeekCalendar.startOfWeek(containing: day, calendar: calendar)
                    let days = WeekCalendar.days(containing: day, calendar: calendar)
                    let interval = WeekCalendar.interval(containing: day, calendar: calendar)
                    let scenario = "zone=\(zoneID) firstWeekday=\(firstWeekday) weekOffset=\(weekOffset)"
                    XCTAssertEqual(days.count, 7, scenario)
                    XCTAssertEqual(days.first, start, scenario)
                    XCTAssertTrue(interval.contains(day), scenario)
                    XCTAssertEqual(calendar.component(.weekday, from: start), firstWeekday, scenario)
                }
            }
        }
    }

    func testWeekCalendarHandlesLeapDayFebruary292024() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        let leapDay = calendar.date(from: DateComponents(year: 2024, month: 2, day: 29, hour: 12))!
        let days = WeekCalendar.days(containing: leapDay, calendar: calendar)
        XCTAssertEqual(days.count, 7)
        XCTAssertTrue(days.contains { calendar.isDate($0, inSameDayAs: leapDay) })
    }

    // MARK: - Kids logging through a real JackNativeLogStore

    /// `JackNativeLogStore.entries` is a Combine-driven cache of
    /// `familySync.records` (see its doc comment, and
    /// `HouseholdListStore.freshItems`'s identical caveat) that can still
    /// read one run-loop turn stale immediately after a save/delete made in
    /// the same call stack — there's no "fresh" bypass accessor for it the
    /// way `HouseholdListStore` has. `KidsHarness.fresh()` builds a brand
    /// new store pointed at the same `familySync`, whose `init` parses
    /// `familySync.records` directly and synchronously, so assertions right
    /// after a save are reading guaranteed-current state rather than racing
    /// that cache.
    @MainActor
    private struct KidsHarness {
        var familySync: FamilySyncStore
        var familyProfile: FamilyProfileStore
        var onDutyShift: OnDutyShiftStore
        var nativeLog: JackNativeLogStore

        func fresh() -> JackNativeLogStore {
            JackNativeLogStore(familySync: familySync, familyProfile: familyProfile, onDutyShift: onDutyShift)
        }
    }

    @MainActor
    private func makeKidsHarness(name: String = #function) -> KidsHarness {
        let suite = "ScenarioGroceriesScheduleKidsTests.\(name).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let cacheURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(suite).json")
        try? FileManager.default.removeItem(at: cacheURL)
        addTeardownBlock {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: cacheURL)
        }

        let familyCloud = FamilyCloud(defaults: defaults)
        let familySync = FamilySyncStore(familyCloud: familyCloud, defaults: defaults, cacheURL: cacheURL)
        let familyProfile = FamilyProfileStore(familySync: familySync, familyCloud: familyCloud, defaults: defaults)
        let onDutyShift = OnDutyShiftStore(familySync: familySync)
        let nativeLog = JackNativeLogStore(familySync: familySync, familyProfile: familyProfile, onDutyShift: onDutyShift)
        return KidsHarness(familySync: familySync, familyProfile: familyProfile, onDutyShift: onDutyShift, nativeLog: nativeLog)
    }

    @MainActor
    func testJackNativeLogStoreSavesBottleFeedsWithUnitConversionAndExcludesShortNursingFromTally() async {
        let harness = makeKidsHarness()
        let kidID = "kid-1"

        let bottleOz = NativeLogEntry.feed(kidID: kidID, fields: NativeFeedFields(feedKind: .bottle, bottleAmount: 4, bottleUnit: .oz))
        await harness.nativeLog.save(bottleOz)
        let bottleML = NativeLogEntry.feed(kidID: kidID, fields: NativeFeedFields(feedKind: .bottle, bottleAmount: 120, bottleUnit: .ml))
        await harness.nativeLog.save(bottleML)
        let shortNursing = NativeLogEntry.feed(kidID: kidID, fields: NativeFeedFields(feedKind: .breast, leftSeconds: 30, rightSeconds: 20))
        await harness.nativeLog.save(shortNursing)
        let realNursing = NativeLogEntry.feed(kidID: kidID, fields: NativeFeedFields(feedKind: .breast, leftSeconds: 300, rightSeconds: 0))
        await harness.nativeLog.save(realNursing)
        let solids = NativeLogEntry.feed(kidID: kidID, fields: NativeFeedFields(feedKind: .solids))
        await harness.nativeLog.save(solids)

        let feeds = harness.fresh().feedEvents(forKidID: kidID)
        XCTAssertEqual(feeds.count, 5)
        let tallyCount = feeds.filter(\.countsTowardFeedTally).count
        XCTAssertEqual(tallyCount, 3, "bottle x2 + the real nursing session count; the <60s nursing and the solids feed do not")
        let bottle = feeds.first { $0.id == bottleML.id }
        XCTAssertEqual(bottle?.bottleAmount, 120)
        XCTAssertEqual(bottle?.bottleUnit, .ml)
    }

    @MainActor
    func testJackNativeLogStoreDiaperDetailsRoundTripEveryOptionalField() async {
        let harness = makeKidsHarness()
        let kidID = "kid-1"
        let entry = NativeLogEntry.diaper(
            kidID: kidID, kind: .both, stoolColor: .red, consistency: .seedy, wetAmount: .medium, dirtyAmount: .large,
            hasRash: true, note: "Check with pediatrician"
        )
        await harness.nativeLog.save(entry)
        let diapers = harness.fresh().diaperEvents(forKidID: kidID)
        XCTAssertEqual(diapers.count, 1)
        let diaper = diapers[0]
        XCTAssertTrue(diaper.hasAnyDetails)
        XCTAssertTrue(diaper.stoolColor?.isPediatricianFlag == true)
        XCTAssertEqual(diaper.compactDetailsText, "Red · Seedy · Wet Medium · Dirty Large · Rash")

        // A one-tap quick log (no optional details at all) must decode cleanly too.
        let quickLog = NativeLogEntry.diaper(kidID: kidID, kind: .pee)
        await harness.nativeLog.save(quickLog)
        let afterQuickLog = harness.fresh().diaperEvents(forKidID: kidID)
        let quick = afterQuickLog.first { $0.id == quickLog.id }
        XCTAssertFalse(quick?.hasAnyDetails ?? true)
        XCTAssertNil(quick?.compactDetailsText)
    }

    /// An old `NativeDiaperFields` JSON payload with none of the optional
    /// detail keys must still decode, since every optional field defaults to
    /// nil on a missing key.
    func testNativeDiaperFieldsDecodesAnOldPayloadMissingEveryOptionalDetailKey() throws {
        let json = #"{"kind":"pee"}"#
        let decoded = try JSONDecoder().decode(NativeDiaperFields.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.kind, .pee)
        XCTAssertNil(decoded.stoolColor)
        XCTAssertNil(decoded.consistency)
        XCTAssertFalse(decoded.hasAnyDetails)
    }

    @MainActor
    func testJackNativeLogStoreActiveSleepStartStopAndUndoByDeletion() async {
        let harness = makeKidsHarness()
        let kidID = "kid-1"
        XCTAssertNil(harness.fresh().activeSleep(forKidID: kidID))

        let started = NativeLogEntry.sleep(kidID: kidID, start: date(2026, 11, 18, 20, 0))
        await harness.nativeLog.save(started)
        XCTAssertEqual(harness.fresh().activeSleep(forKidID: kidID)?.id, started.id)

        var stopped = started
        stopped.sleep?.end = date(2026, 11, 19, 6, 0)
        await harness.nativeLog.save(stopped)
        XCTAssertNil(harness.fresh().activeSleep(forKidID: kidID), "no longer active once it has an end")
        let sleeps = harness.fresh().sleepEvents(forKidID: kidID)
        XCTAssertEqual(sleeps.first?.durationSeconds ?? 0, 10 * 3600.0, accuracy: 1)

        // Undo: deleting the entry removes it from every accessor.
        await harness.nativeLog.delete(id: started.id)
        XCTAssertTrue(harness.fresh().sleepEvents(forKidID: kidID).isEmpty)
    }

    /// A sleep that starts in the evening and ends after midnight must report
    /// a positive, midnight-crossing duration rather than going negative.
    @MainActor
    func testOvernightSleepCrossingMidnightReportsAPositiveDuration() async {
        let harness = makeKidsHarness()
        let kidID = "kid-1"
        let start = date(2026, 11, 18, 22, 30)
        let end = date(2026, 11, 19, 6, 15)
        var entry = NativeLogEntry.sleep(kidID: kidID, start: start)
        entry.sleep?.end = end
        await harness.nativeLog.save(entry)
        let sleeps = harness.fresh().sleepEvents(forKidID: kidID)
        XCTAssertEqual(sleeps.first?.durationSeconds ?? 0, end.timeIntervalSince(start), accuracy: 1)
        XCTAssertGreaterThan(sleeps.first?.durationSeconds ?? 0, 0)
    }

    // MARK: - AskFeedStats across many realistic feeding patterns

    func testTypicalIntervalAcrossDozensOfRealisticFeedingPatterns() {
        let now = date(2026, 11, 18, 18, 0)
        // Each pattern is a list of hour offsets back from `now`, describing when a feed happened.
        let patterns: [(name: String, hoursAgo: [Double], expectNil: Bool)] = [
            ("tight 3-hour schedule", [3, 6, 9, 12, 15, 18, 21], false),
            ("cluster feeding evenings", [0.5, 1, 1.5, 2, 5, 8, 11], false),
            ("two feeds only", [3, 6], true),
            ("one overnight gap too long", [3, 6, 9, 20], false),
            ("all gaps too short", [0.1, 0.2, 0.3, 0.4], true),
            ("all gaps too long", [10, 20, 30, 40], true),
            ("sparse but valid (3 gaps)", [2, 5, 9, 13], false),
            ("only two gaps (below minimumIntervals)", [2, 5, 9], true),
            ("no feeds", [], true)
        ]
        for pattern in patterns {
            let feedDates = pattern.hoursAgo.map { now.addingTimeInterval(-$0 * 3600) }
            let interval = AskFeedStats.typicalInterval(feedDates: feedDates, now: now, calendar: chicago)
            if pattern.expectNil {
                XCTAssertNil(interval, "pattern=\(pattern.name)")
            } else {
                XCTAssertNotNil(interval, "pattern=\(pattern.name)")
            }
        }
    }

    func testTypicalDailyCountAcrossManyPlausibleAndImplausibleHistories() {
        let cases: [(name: String, dayCounts: [Int], expectNil: Bool)] = [
            ("steady 8/day", [8, 8, 8, 8, 8, 8, 8], false),
            ("too few prior days", [0, 0, 5, 3], true),
            ("wildly implausible", [40, 45, 42, 10], true),
            ("single day history", [5], true),
            ("rounds to a sane number", [7, 9, 8, 6], false)
        ]
        for testCase in cases {
            let result = AskFeedStats.typicalDailyCount(dayCounts: testCase.dayCounts)
            if testCase.expectNil {
                XCTAssertNil(result, "pattern=\(testCase.name)")
            } else {
                XCTAssertNotNil(result, "pattern=\(testCase.name)")
                XCTAssertTrue((1...20).contains(result ?? -1), "pattern=\(testCase.name)")
            }
        }
    }

    // MARK: - Trip details: route, meals, essentials, week-over-week caption, and PantryRestockBook

    func testGroceryTripDetailRouteMealsEssentialsAndWeekDeltaCaption() {
        var items = [
            grocery(id: "g1", title: "Bananas", aisle: .produce, isCompleted: true),
            grocery(id: "g2", title: "Apples", aisle: .produce, isCompleted: false),
            grocery(id: "g3", title: "Diapers", aisle: .baby, isCompleted: false),
            grocery(id: "g4", title: "Dish soap", aisle: .household, isCompleted: false),
            grocery(id: "g5", title: "Sourdough", aisle: .bakery, isCompleted: true)
        ]
        items[1].notes = "Aisle: Produce\nFor: Taco Night"
        items[2].notes = "Aisle: Baby"
        items[3].notes = "Aisle: Household\nFor: taco night"

        let routes = GroceryTripDetail.routeGroups(items: items)
        XCTAssertEqual(routes.map(\.aisle), [.produce, .bakery, .baby, .household])
        let produce = routes[0]
        XCTAssertEqual(produce.items.map(\.title), ["Apples", "Bananas"], "open items must precede checked items")
        XCTAssertEqual(produce.progress, 0.5, accuracy: 0.0001)
        XCTAssertFalse(produce.isDone)
        XCTAssertTrue(routes[1].isDone)

        let meals = GroceryTripDetail.mealGroups(items: items)
        XCTAssertEqual(meals.count, 2)
        XCTAssertEqual(meals[0].meal, "Taco Night", "case-insensitive For: grouping preserves first spelling")
        XCTAssertEqual(meals[0].items.map(\.title), ["Apples", "Dish soap"])
        XCTAssertNil(meals[1].meal)
        XCTAssertEqual(meals[1].items.map(\.title), ["Diapers"])

        let essentials = GroceryTripDetail.essentials(items: items)
        XCTAssertEqual(essentials.baby.map(\.title), ["Diapers"])
        XCTAssertEqual(essentials.household.map(\.title), ["Dish soap"])

        XCTAssertNil(GroceryTripDetail.weekDeltaCaption(thisWeek: 0, lastWeek: 0))
        XCTAssertEqual(GroceryTripDetail.weekDeltaCaption(thisWeek: 5, lastWeek: 5), "Same as last week")
        XCTAssertEqual(GroceryTripDetail.weekDeltaCaption(thisWeek: 6, lastWeek: 5), "1 more item than last week")
        XCTAssertEqual(GroceryTripDetail.weekDeltaCaption(thisWeek: 4, lastWeek: 7), "3 fewer items than last week")
    }

    func testPantryRestockBookRanksExpiredThenExpiringThenLow() {
        let now = Date()
        let past = now.addingTimeInterval(-3 * 86_400)
        let soon = now.addingTimeInterval(2 * 86_400)
        let far = now.addingTimeInterval(30 * 86_400)
        let pantry = [
            pantryItem(id: "low", title: "Olive oil", low: true, dueDate: far),
            pantryItem(id: "soon", title: "Yogurt", low: false, dueDate: soon),
            pantryItem(id: "expired", title: "Spinach", low: false, dueDate: past),
            pantryItem(id: "ok", title: "Pasta", low: false, dueDate: far),
            pantryItem(id: "done", title: "Done item", low: true, dueDate: past, isCompleted: true)
        ]
        let candidates = PantryRestockBook.candidates(from: pantry)
        let ranked = PantryRestockBook.rank(candidates, limit: 10)
        XCTAssertEqual(ranked.map(\.name), ["Spinach", "Yogurt", "Olive oil"])
        XCTAssertEqual(ranked.map(\.reason), ["Expired", "Use soon", "Running low"])
    }

    // MARK: - ScheduleWeekSummary & ScheduleMerge scenarios

    func testScheduleWeekSummaryNextUpTextAcrossAllStates() {
        let now = date(2026, 11, 18, 12, 0)
        XCTAssertEqual(ScheduleWeekSummary.nextUpText(eventsToday: [], now: now), "Nothing today")

        let pastTimed = ScheduleWeekSummary.UpcomingEvent(title: "Morning run", start: date(2026, 11, 18, 7), end: date(2026, 11, 18, 8), isAllDay: false)
        XCTAssertEqual(ScheduleWeekSummary.nextUpText(eventsToday: [pastTimed], now: now), "Nothing else today")

        let allDay = ScheduleWeekSummary.UpcomingEvent(title: "School break", start: date(2026, 11, 18, 0), end: date(2026, 11, 19, 0), isAllDay: true)
        XCTAssertEqual(ScheduleWeekSummary.nextUpText(eventsToday: [pastTimed, allDay], now: now), "Next up: School break, all day")

        let inProgress = ScheduleWeekSummary.UpcomingEvent(title: "   ", start: date(2026, 11, 18, 11, 30), end: date(2026, 11, 18, 12, 30), isAllDay: false)
        let later = ScheduleWeekSummary.UpcomingEvent(title: "Soccer", start: date(2026, 11, 18, 15, 30), end: date(2026, 11, 18, 16, 30), isAllDay: false)
        let text = ScheduleWeekSummary.nextUpText(eventsToday: [later, inProgress, allDay], now: now)
        XCTAssertTrue(text.hasPrefix("Next up: Untitled at "), "in-progress timed event with blank title falls back to Untitled: got \(text)")
    }

    func testScheduleEventMergerAndCalendarPolicyMatrix() {
        let calendars = [
            ScheduleCalendarSnapshot(id: "fam", title: "Family", isBirthdayCalendar: false, allowsModifications: true),
            ScheduleCalendarSnapshot(id: "bday", title: "Birthdays", isBirthdayCalendar: true, allowsModifications: false),
            ScheduleCalendarSnapshot(id: "hol-ro", title: "US Holidays", isBirthdayCalendar: false, allowsModifications: false),
            ScheduleCalendarSnapshot(id: "hol-rw", title: "Family Holidays", isBirthdayCalendar: false, allowsModifications: true)
        ]
        let choices = ScheduleCalendarPolicy.reconcile(.unset, calendars: calendars)
        XCTAssertEqual(choices.enabledIDs, ["fam", "hol-rw"])

        let start = date(2026, 11, 18, 14)
        let end = date(2026, 11, 18, 15)
        let events = [
            ScheduleEventRecord(occurrenceID: "1", calendarItemIdentifier: "c1", title: "  Dentist ", location: "", notes: "", start: start, end: end, isAllDay: false, calendarID: "ro", calendarTitle: "Shared", isRecurring: false, allowsModifications: false),
            ScheduleEventRecord(occurrenceID: "2", calendarItemIdentifier: "c2", title: "dentist", location: "Clinic", notes: "", start: start, end: end, isAllDay: false, calendarID: "fam", calendarTitle: "Family", isRecurring: false, allowsModifications: true)
        ]
        let merged = ScheduleEventMerger.merge(events)
        XCTAssertEqual(merged.count, 1)
        XCTAssertTrue(merged[0].record.allowsModifications, "editable calendar copy must win")
        XCTAssertEqual(merged[0].calendars.count, 2)
    }

    // MARK: - Multi-kid isolation, BreastManualEntry, SleepPattern, Growth, and JackSummary

    @MainActor
    func testJackNativeLogStoreIsolatesMultipleKids() async {
        let harness = makeKidsHarness()
        await harness.nativeLog.save(.feed(kidID: "kid-a", fields: NativeFeedFields(feedKind: .bottle, bottleAmount: 4, bottleUnit: .oz)))
        await harness.nativeLog.save(.feed(kidID: "kid-b", fields: NativeFeedFields(feedKind: .bottle, bottleAmount: 6, bottleUnit: .oz)))
        await harness.nativeLog.save(.diaper(kidID: "kid-b", kind: .poo))

        let fresh = harness.fresh()
        XCTAssertEqual(fresh.feedEvents(forKidID: "kid-a").count, 1)
        XCTAssertEqual(fresh.feedEvents(forKidID: "kid-b").count, 1)
        XCTAssertEqual(fresh.diaperEvents(forKidID: "kid-a").count, 0)
        XCTAssertEqual(fresh.diaperEvents(forKidID: "kid-b").count, 1)
    }

    func testBreastManualEntryValidationAndJackSleepPatternOvernightGrouping() {
        XCTAssertFalse(BreastManualEntry(leftMinutes: 0, rightMinutes: 0).isSavable)
        XCTAssertNil(BreastManualEntry(leftMinutes: 0, rightMinutes: 0).fields)
        XCTAssertEqual(BreastManualEntry.minutes(fromText: "8.5"), 0)
        XCTAssertEqual(BreastManualEntry.minutes(fromText: "-3"), 0)
        XCTAssertEqual(BreastManualEntry.minutes(fromText: "12"), 12)
        let manualFields = BreastManualEntry(leftMinutes: 10, rightMinutes: 0).fields
        XCTAssertEqual(manualFields?.leftSeconds, 600)
        XCTAssertNil(manualFields?.rightSeconds)

        // Overnight sleep with a waking at 1:30 AM stays anchored to the evening before.
        let now = date(2026, 11, 18, 10, 0)
        let sleeps = [
            JackSleepEvent(id: "s1", start: date(2026, 11, 17, 20, 0), end: date(2026, 11, 18, 1, 0)),
            JackSleepEvent(id: "s2", start: date(2026, 11, 18, 1, 30), end: date(2026, 11, 18, 6, 30)),
            JackSleepEvent(id: "nap", start: date(2026, 11, 18, 9, 0), end: date(2026, 11, 18, 9, 45))
        ]
        let pattern = JackSleepPatternData.make(sleeps: sleeps, now: now, calendar: chicago)
        XCTAssertTrue(pattern.hasData)
        XCTAssertEqual(pattern.nightsWithDataCount, 1)
        XCTAssertEqual(pattern.typicalNightWakings ?? -1, 1.0, accuracy: 0.01)
        XCTAssertEqual(pattern.days.last?.napsCount, 1)
        XCTAssertEqual(pattern.days.last?.daytimeMinutes ?? 0, 45, accuracy: 0.1)
    }

    func testWHOGrowthStandardsInterpolatesWithinRangeAndReturnsNilOutOfRange() {
        for sex in ChildSex.allCases {
            for metric in [WHOGrowthStandards.Metric.weight, .length, .headCircumference] {
                XCTAssertNotNil(WHOGrowthStandards.lms(sex: sex, metric: metric, ageMonths: 0))
                XCTAssertNotNil(WHOGrowthStandards.lms(sex: sex, metric: metric, ageMonths: 6.5))
                XCTAssertNotNil(WHOGrowthStandards.lms(sex: sex, metric: metric, ageMonths: 24))
                XCTAssertNil(WHOGrowthStandards.lms(sex: sex, metric: metric, ageMonths: -0.1))
                XCTAssertNil(WHOGrowthStandards.lms(sex: sex, metric: metric, ageMonths: 24.5))
            }
        }
    }

    func testJackSummaryAndDashboardComputeConsistentFeedCounts() {
        let now = date(2026, 11, 18, 18, 0)
        let feeds = [
            JackFeedEvent(id: "f1", start: date(2026, 11, 18, 8, 0), kind: .bottle, bottleAmount: 4, bottleUnit: .oz),
            JackFeedEvent(id: "f2", start: date(2026, 11, 18, 11, 0), kind: .bottle, bottleAmount: 120, bottleUnit: .ml),
            JackFeedEvent(id: "f3", start: date(2026, 11, 18, 14, 0), kind: .breast, leftSeconds: 30, rightSeconds: 10),
            JackFeedEvent(id: "f4", start: date(2026, 11, 18, 17, 0), kind: .solids)
        ]
        let summary = JackSummary.make(
            childName: "Sam", birthdate: nil, preferredUnits: "oz",
            feeds: feeds, diapers: [], pumps: [], skippedRecords: 0,
            now: now, calendar: chicago, locale: Locale(identifier: "en_US_POSIX")
        )
        XCTAssertEqual(summary.feedCountToday, 2)
        let dashboard = JackDashboardData.make(
            feeds: feeds, diapers: [], sleeps: [], preferredUnits: "oz",
            now: now, calendar: chicago, locale: Locale(identifier: "en_US_POSIX")
        )
        XCTAssertTrue(dashboard.showsMilk)
        XCTAssertEqual(dashboard.days.last?.feedCount, 2)
    }
}
