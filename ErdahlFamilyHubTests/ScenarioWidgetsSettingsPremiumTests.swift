import XCTest
@testable import ErdahlFamilyHub

/// Broad scenario-test round: widget snapshot encode/decode (including old
/// payloads missing newer keys) and timeline text helpers, 3 AM night mode's
/// hour-window math, and the free/premium entitlement truth table. Also
/// covers the Siri "how's the baby doing" answer builder (`JackLastFeedSpeech`),
/// which reads the same widget snapshot.
final class ScenarioWidgetsSettingsPremiumTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: - 11. Widget snapshot encode/decode and timeline text

    func testBrightDoorWidgetSnapshotEncodeDecodeRoundTripsEveryFieldPopulated() throws {
        let snapshot = BrightDoorWidgetSnapshot(
            childName: "Ada", childID: "kid-ada",
            lastFeedAt: now.addingTimeInterval(-600), lastFeedAmountText: "4 oz",
            lastFeedKindRaw: "bottle", lastFeedBottleAmount: 4, lastFeedBottleUnitRaw: "oz",
            lastFeedLeftSeconds: nil, lastFeedRightSeconds: nil,
            lastDiaperAt: now.addingTimeInterval(-1200), lastDiaperKind: "pee",
            sleepStartedAt: now.addingTimeInterval(-3600), lastSleepEndAt: now.addingTimeInterval(-7200),
            activeSleepEntryID: "sleep-1", todayFeedCount: 3, todayDiaperCount: 2, todaySleepSeconds: 5400,
            updatedAt: now, confirmationText: "Logged", groceryRemainingCount: 5, groceryUpdatedAt: now
        )
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(BrightDoorWidgetSnapshot.self, from: data)
        XCTAssertEqual(decoded, snapshot)
    }

    /// Each newer key (`todayDiaperCount`, `groceryRemainingCount`,
    /// `groceryUpdatedAt`, `lastSleepEndAt`, `todayFeedCount`,
    /// `todaySleepSeconds`) must decode to its safe default when a payload
    /// written before that key existed is missing it — one key at a time.
    func testDecodingOldPayloadsMissingEachNewKeyIndividuallyUsesSafeDefaults() throws {
        let allFields: [String: Any] = [
            "childName": "Ada", "updatedAt": now.timeIntervalSinceReferenceDate,
            "todayFeedCount": 3, "todayDiaperCount": 2, "todaySleepSeconds": 1800.0,
            "groceryRemainingCount": 5, "groceryUpdatedAt": now.timeIntervalSinceReferenceDate,
            "lastSleepEndAt": now.timeIntervalSinceReferenceDate
        ]
        let keysToOmit = ["todayDiaperCount", "groceryRemainingCount", "groceryUpdatedAt", "lastSleepEndAt", "todayFeedCount", "todaySleepSeconds"]

        for omitted in keysToOmit {
            var fields = allFields
            fields.removeValue(forKey: omitted)
            let data = try JSONSerialization.data(withJSONObject: fields)
            let snapshot = try JSONDecoder().decode(BrightDoorWidgetSnapshot.self, from: data)
            XCTAssertEqual(snapshot.childName, "Ada", "omitted=\(omitted)")
            switch omitted {
            case "todayDiaperCount": XCTAssertEqual(snapshot.todayDiaperCount, 0, "omitted=\(omitted)")
            case "todayFeedCount": XCTAssertEqual(snapshot.todayFeedCount, 0, "omitted=\(omitted)")
            case "todaySleepSeconds": XCTAssertEqual(snapshot.todaySleepSeconds, 0, "omitted=\(omitted)")
            case "groceryRemainingCount": XCTAssertNil(snapshot.groceryRemainingCount, "omitted=\(omitted)")
            case "groceryUpdatedAt": XCTAssertNil(snapshot.groceryUpdatedAt, "omitted=\(omitted)")
            case "lastSleepEndAt": XCTAssertNil(snapshot.lastSleepEndAt, "omitted=\(omitted)")
            default: XCTFail("unexpected key \(omitted)")
            }
        }
    }

    func testDecodingAVeryOldPayloadMissingAllNewKeysAtOnceStillDecodesEveryOtherField() throws {
        let json = """
        {"childName":"Bea","childID":"kid-bea","updatedAt":\(now.timeIntervalSinceReferenceDate)}
        """
        let snapshot = try JSONDecoder().decode(BrightDoorWidgetSnapshot.self, from: Data(json.utf8))
        XCTAssertEqual(snapshot.childName, "Bea")
        XCTAssertEqual(snapshot.childID, "kid-bea")
        XCTAssertEqual(snapshot.todayFeedCount, 0)
        XCTAssertEqual(snapshot.todayDiaperCount, 0)
        XCTAssertEqual(snapshot.todaySleepSeconds, 0)
        XCTAssertNil(snapshot.groceryRemainingCount)
        XCTAssertNil(snapshot.groceryUpdatedAt)
        XCTAssertNil(snapshot.lastSleepEndAt)
        XCTAssertNil(snapshot.lastFeedAt)
    }

    /// `needsGroceryRemainingCountUpdate` must look at every kid's snapshot,
    /// not just one — a dictionary has no stable "first" element, so a
    /// second kid still carrying the old count must still trigger an update
    /// even when the first kid (in whatever order `Dictionary` iterates)
    /// already matches.
    func testNeedsGroceryRemainingCountUpdateCatchesAnyMismatchedKid() {
        let upToDate = BrightDoorWidgetSnapshot(childName: "Ada", updatedAt: now, groceryRemainingCount: 5)
        let stale = BrightDoorWidgetSnapshot(childName: "Bea", updatedAt: now, groceryRemainingCount: 2)
        XCTAssertTrue(BrightDoorWidgetStore.needsGroceryRemainingCountUpdate(["ada": upToDate, "bea": stale], count: 5))
        XCTAssertTrue(BrightDoorWidgetStore.needsGroceryRemainingCountUpdate(["bea": stale, "ada": upToDate], count: 5))
        XCTAssertFalse(BrightDoorWidgetStore.needsGroceryRemainingCountUpdate(["ada": upToDate], count: 5))
        XCTAssertFalse(BrightDoorWidgetStore.needsGroceryRemainingCountUpdate([:], count: 5))
    }

    func testBrightDoorFeedTextAmountAcrossKindsAndEdgeValues() {
        let bottleCases: [(Double, String, String)] = [
            (4, "oz", "4 oz"), (4.5, "oz", "4.5 oz"), (0, "oz", "0 oz"),
            (120, "ml", "120 mL"), (59.5, "ml", "59.5 mL")
        ]
        for (amount, unit, expected) in bottleCases {
            XCTAssertEqual(
                BrightDoorFeedText.amount(feedKindRaw: "bottle", bottleAmount: amount, bottleUnitRaw: unit, leftSeconds: nil, rightSeconds: nil),
                expected, "amount=\(amount) unit=\(unit)"
            )
        }
        XCTAssertNil(BrightDoorFeedText.amount(feedKindRaw: "bottle", bottleAmount: nil, bottleUnitRaw: "oz", leftSeconds: nil, rightSeconds: nil))
        XCTAssertNil(BrightDoorFeedText.amount(feedKindRaw: "bottle", bottleAmount: 4, bottleUnitRaw: nil, leftSeconds: nil, rightSeconds: nil))

        let nursingCases: [(Double?, Double?, String?)] = [
            (300, 0, "5 min"), (0, 300, "5 min"), (60, 60, "1 min"), (0, 0, nil), (nil, nil, nil)
        ]
        for (left, right, expected) in nursingCases {
            XCTAssertEqual(
                BrightDoorFeedText.amount(feedKindRaw: "breast", bottleAmount: nil, bottleUnitRaw: nil, leftSeconds: left, rightSeconds: right),
                expected, "left=\(String(describing: left)) right=\(String(describing: right))"
            )
        }
        XCTAssertEqual(BrightDoorFeedText.amount(feedKindRaw: "solids", bottleAmount: nil, bottleUnitRaw: nil, leftSeconds: nil, rightSeconds: nil), "Solids")
        XCTAssertNil(BrightDoorFeedText.amount(feedKindRaw: "unknown", bottleAmount: nil, bottleUnitRaw: nil, leftSeconds: nil, rightSeconds: nil))
    }

    func testBrightDoorTimeTextShortProducesAClockStringAcrossManyTimesOfDay() {
        let calendar = Calendar(identifier: .gregorian)
        for hour in [0, 1, 6, 11, 12, 13, 18, 23] {
            for minute in [0, 5, 30, 59] {
                var components = DateComponents()
                components.year = 2026; components.month = 6; components.day = 15
                components.hour = hour; components.minute = minute
                guard let date = calendar.date(from: components) else { continue }
                let text = BrightDoorTimeText.short(date)
                XCTAssertFalse(text.isEmpty, "hour=\(hour) minute=\(minute)")
                XCTAssertTrue(text.contains(":"), "hour=\(hour) minute=\(minute) text=\(text)")
            }
        }
    }

    // MARK: - 10. Siri summary text (reuses the widget snapshot JackLastFeedSpeech reads for "How's the baby doing")

    func testJackLastFeedSpeechAcrossManyElapsedTimesAndFeedKinds() {
        let cases: [(elapsed: TimeInterval, kindRaw: String, amountText: String, expectedSubstring: String)] = [
            (30, "bottle", "4 oz", "just now"),
            (600, "bottle", "4 oz", "10 min ago"),
            (3600, "breast", "10 min", "1 hr ago"),
            (90_000, "solids", "Solids", "yesterday")
        ]
        for testCase in cases {
            var snapshot = BrightDoorWidgetSnapshot(childName: "Ada", childID: "kid-ada", updatedAt: now)
            snapshot.lastFeedAt = now.addingTimeInterval(-testCase.elapsed)
            snapshot.lastFeedKindRaw = testCase.kindRaw
            snapshot.lastFeedAmountText = testCase.amountText
            let message = JackLastFeedSpeech.message(snapshot: snapshot, now: now)
            XCTAssertTrue(message.contains(testCase.expectedSubstring), "elapsed=\(testCase.elapsed) kind=\(testCase.kindRaw) message=\(message)")
            XCTAssertTrue(message.contains("Ada"), "elapsed=\(testCase.elapsed)")
        }
    }

    func testJackLastFeedSpeechFallsBackToGenericDetailWhenAmountTextIsMissing() {
        var bottleNoAmount = BrightDoorWidgetSnapshot(childName: "Ada", childID: "kid-ada", updatedAt: now)
        bottleNoAmount.lastFeedAt = now.addingTimeInterval(-60)
        bottleNoAmount.lastFeedKindRaw = "bottle"
        XCTAssertEqual(JackLastFeedSpeech.message(snapshot: bottleNoAmount, now: now), "Ada last ate 1 min ago: a bottle.")

        var breastNoAmount = BrightDoorWidgetSnapshot(childName: "Ada", childID: "kid-ada", updatedAt: now)
        breastNoAmount.lastFeedAt = now.addingTimeInterval(-60)
        breastNoAmount.lastFeedKindRaw = "breast"
        XCTAssertEqual(JackLastFeedSpeech.message(snapshot: breastNoAmount, now: now), "Ada last ate 1 min ago: nursing.")
    }

    // MARK: - 12. 3 AM night mode

    private func expectedWithinWindow(hour: Int, start: Int, end: Int) -> Bool {
        if start == end { return false }
        if start < end { return hour >= start && hour < end }
        return hour >= start || hour < end
    }

    func testNightModeIsWithinWindowAcrossAllTwentyFourHoursAndManyWindowsIncludingWrapAndEqualBounds() {
        let windows: [(start: Int, end: Int)] = [
            (22, 7), (0, 0), (23, 23), (9, 17), (0, 23), (12, 12), (6, 6), (1, 0), (20, 4), (0, 1)
        ]
        for window in windows {
            for hour in 0..<24 {
                let result = NightModeSchedule.isWithinWindow(hour: hour, startHour: window.start, endHour: window.end)
                let expected = expectedWithinWindow(hour: hour, start: window.start, end: window.end)
                XCTAssertEqual(result, expected, "hour=\(hour) window=\(window.start)-\(window.end)")
            }
        }
    }

    func testNightModeIsActiveRespectsSettingAcrossOnOffAndAutoForEveryHour() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        for hour in 0..<24 {
            guard let now = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now) else { continue }
            XCTAssertTrue(NightModeSchedule.isActive(setting: .on, now: now, startHour: 22, endHour: 7, calendar: calendar), "hour=\(hour)")
            XCTAssertFalse(NightModeSchedule.isActive(setting: .off, now: now, startHour: 22, endHour: 7, calendar: calendar), "hour=\(hour)")
            let autoResult = NightModeSchedule.isActive(setting: .auto, now: now, startHour: 22, endHour: 7, calendar: calendar)
            XCTAssertEqual(autoResult, NightModeSchedule.isWithinWindow(hour: hour, startHour: 22, endHour: 7), "hour=\(hour)")
        }
    }

    func testHubSettingsNightModeHoursClampAcrossManyOutOfRangeInputs() async {
        let suite = "ScenarioWidgetsSettingsPremiumTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)
        defaults?.removePersistentDomain(forName: suite)
        defer { defaults?.removePersistentDomain(forName: suite) }
        guard let defaults else { return }

        let inputs: [(start: Int, end: Int, expectedStart: Int, expectedEnd: Int)] = [
            (-5, 99, 0, 23), (-100, -1, 0, 0), (24, 30, 23, 23), (0, 23, 0, 23), (10, 15, 10, 15)
        ]
        await MainActor.run {
            for input in inputs {
                let settings = HubSettings(defaults: defaults)
                settings.setNightModeHours(start: input.start, end: input.end)
                XCTAssertEqual(settings.nightModeStartHour, input.expectedStart, "start=\(input.start) end=\(input.end)")
                XCTAssertEqual(settings.nightModeEndHour, input.expectedEnd, "start=\(input.start) end=\(input.end)")
            }
        }
    }

    // MARK: - 13. Premium entitlements

    @MainActor
    func testResolvedUnlockFullTruthTableAcrossAllEightCombinations() {
        for isPremium in [true, false] {
            for debugForceFreeTier in [true, false] {
                for unlocksEverythingForTesting in [true, false] {
                    let result = EntitlementStore.resolvedUnlock(isPremium: isPremium, debugForceFreeTier: debugForceFreeTier, unlocksEverythingForTesting: unlocksEverythingForTesting)
                    let expected: Bool
                    if debugForceFreeTier { expected = false }
                    else if unlocksEverythingForTesting { expected = true }
                    else { expected = isPremium }
                    XCTAssertEqual(result, expected, "isPremium=\(isPremium) debug=\(debugForceFreeTier) testing=\(unlocksEverythingForTesting)")
                }
            }
        }
    }

    /// Same truth table, with the household-shared-Premium dimension
    /// (g) added: debug force-free still beats everything, the sandbox/
    /// Xcode auto-unlock still beats a real entitlement, and a household
    /// purchase unlocks exactly like this device's own `isPremium`.
    @MainActor
    func testResolvedUnlockFullTruthTableAcrossAllSixteenCombinationsWithHouseholdPremium() {
        for isPremium in [true, false] {
            for debugForceFreeTier in [true, false] {
                for unlocksEverythingForTesting in [true, false] {
                    for householdPremiumActive in [true, false] {
                        let result = EntitlementStore.resolvedUnlock(
                            isPremium: isPremium,
                            debugForceFreeTier: debugForceFreeTier,
                            unlocksEverythingForTesting: unlocksEverythingForTesting,
                            householdPremiumActive: householdPremiumActive
                        )
                        let expected: Bool
                        if debugForceFreeTier { expected = false }
                        else if unlocksEverythingForTesting { expected = true }
                        else { expected = isPremium || householdPremiumActive }
                        XCTAssertEqual(
                            result, expected,
                            "isPremium=\(isPremium) debug=\(debugForceFreeTier) testing=\(unlocksEverythingForTesting) household=\(householdPremiumActive)"
                        )
                    }
                }
            }
        }
    }

    /// Every `Entitlements.Feature` is gated by the exact same
    /// `resolvedUnlock` precedence — there is no per-feature override, so
    /// `debugForceFreeTier` must beat every other input for every feature.
    @MainActor
    func testEveryFeatureIsGatedByTheSameResolvedUnlockPrecedenceAcrossTheTruthTable() {
        for feature in Entitlements.Feature.allCases {
            XCTAssertFalse(feature.title.isEmpty, "feature=\(feature)")
            for isPremium in [true, false] {
                for unlocksEverythingForTesting in [true, false] {
                    let forcedFree = EntitlementStore.resolvedUnlock(isPremium: isPremium, debugForceFreeTier: true, unlocksEverythingForTesting: unlocksEverythingForTesting)
                    XCTAssertFalse(forcedFree, "feature=\(feature) isPremium=\(isPremium) testing=\(unlocksEverythingForTesting)")
                }
            }
        }
    }

    func testEntitlementStoreDebugForceFreeTierPersistsAcrossManyToggles() async {
        let suite = "ScenarioWidgetsSettingsPremiumTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)
        defaults?.removePersistentDomain(forName: suite)
        defer { defaults?.removePersistentDomain(forName: suite) }
        guard let defaults else { return }

        await MainActor.run {
            for value in [true, false, true, true, false] {
                let store = EntitlementStore(defaults: defaults)
                store.debugForceFreeTier = value
                let reloaded = EntitlementStore(defaults: defaults)
                XCTAssertEqual(reloaded.debugForceFreeTier, value, "value=\(value)")
            }
        }
    }

    func testFreeHistoryCutoffIsAlwaysSixDaysBeforeTodayAcrossManyDatesIncludingDSTAndMonthBoundaries() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        let dates: [(Int, Int, Int)] = [
            (2026, 1, 1), (2026, 2, 28), (2024, 2, 29), (2026, 3, 8), (2026, 11, 1), (2026, 12, 31)
        ]
        for (year, month, day) in dates {
            var components = DateComponents()
            components.year = year; components.month = month; components.day = day; components.hour = 12
            guard let now = calendar.date(from: components) else { continue }
            let cutoff = Entitlements.freeHistoryCutoff(calendar: calendar, now: now)
            let expected = calendar.date(byAdding: .day, value: -(Entitlements.freeHistoryDays - 1), to: calendar.startOfDay(for: now))
            XCTAssertEqual(cutoff, expected, "date=\(year)-\(month)-\(day)")
        }
    }
}
