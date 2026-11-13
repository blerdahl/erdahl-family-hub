import XCTest
@testable import ErdahlFamilyHub

@MainActor
final class EntitlementsTests: XCTestCase {
    func testDebugForceFreeTierBeatsEverything() {
        XCTAssertFalse(EntitlementStore.resolvedUnlock(isPremium: true, debugForceFreeTier: true, unlocksEverythingForTesting: true))
    }

    func testSandboxOrXcodeUnlocksWithoutPurchase() {
        XCTAssertTrue(EntitlementStore.resolvedUnlock(isPremium: false, debugForceFreeTier: false, unlocksEverythingForTesting: true))
    }

    func testRealEntitlementUnlocksInProduction() {
        XCTAssertTrue(EntitlementStore.resolvedUnlock(isPremium: true, debugForceFreeTier: false, unlocksEverythingForTesting: false))
        XCTAssertFalse(EntitlementStore.resolvedUnlock(isPremium: false, debugForceFreeTier: false, unlocksEverythingForTesting: false))
    }

    /// The daily habit is never paywalled. Only the Premium additions listed
    /// in `Entitlements.Feature` may be gated — logging, lists, groceries,
    /// the week/month schedule, partner sync, and basic chores have no case
    /// here and so cannot be gated by construction.
    func testGatableFeaturesMatchThePremiumAdditionsOnly() {
        let gatable = Set(Entitlements.Feature.allCases.map(\.rawValue))
        let premiumAdditionsOnly: Set<String> = [
            "lookingAhead", "monthlyRecap", "pediatricianPDF", "babyBookPDF", "tonightPlan",
            "mentalLoadView", "extraCaregivers", "unlimitedAsk", "smartSuggestions", "themes",
            "predictions", "fullHistory"
        ]
        XCTAssertEqual(gatable, premiumAdditionsOnly)
    }

    func testFreeTierConstantsMatchTheApprovedSplit() {
        XCTAssertEqual(Entitlements.freeAskDailyLimit, 3)
        XCTAssertEqual(Entitlements.freeAdultLimit, 2)
        XCTAssertEqual(Entitlements.freeHistoryDays, 7)
        XCTAssertEqual(Entitlements.subscriptionGroupID, "BrightDoor")
    }

    /// (h) The lifetime non-consumable loads and is recognized as Premium
    /// alongside the two subscriptions, but never goes into
    /// `subscriptionProductIDs` — `SubscriptionStoreView` only understands
    /// auto-renewable subscriptions in one group.
    func testProductIDsOrderIncludesLifetimeButSubscriptionProductIDsDoesNot() {
        XCTAssertEqual(Entitlements.productIDs, [
            Entitlements.yearlyProductID, Entitlements.monthlyProductID, Entitlements.lifetimeProductID
        ])
        XCTAssertEqual(Entitlements.subscriptionProductIDs, [
            Entitlements.yearlyProductID, Entitlements.monthlyProductID
        ])
        XCTAssertFalse(Entitlements.subscriptionProductIDs.contains(Entitlements.lifetimeProductID))
    }

    func testFreeHistoryCutoffIsSevenCalendarDaysInclusive() {
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 9))!
        let cutoff = Entitlements.freeHistoryCutoff(calendar: calendar, now: now)
        let expected = calendar.date(from: DateComponents(year: 2026, month: 11, day: 3))!
        XCTAssertEqual(cutoff, expected)
    }

    func testPredictionsAndFullHistoryHaveTitles() {
        XCTAssertEqual(Entitlements.Feature.predictions.title, "Next feed & nap predictions")
        XCTAssertEqual(Entitlements.Feature.fullHistory.title, "Full history")
    }

    // MARK: - Household-shared Premium (g)

    func testHouseholdPremiumActiveOnlyWhenUntilIsSetAndInTheFuture() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertFalse(Entitlements.householdPremiumActive(until: nil, now: now))
        XCTAssertFalse(Entitlements.householdPremiumActive(until: now.addingTimeInterval(-1), now: now))
        XCTAssertFalse(Entitlements.householdPremiumActive(until: now, now: now))
        XCTAssertTrue(Entitlements.householdPremiumActive(until: now.addingTimeInterval(1), now: now))
        XCTAssertTrue(Entitlements.householdPremiumActive(until: .distantFuture, now: now))
    }

    /// Debug force-free still wins over a shared household purchase, same
    /// as it does over the sandbox/Xcode auto-unlock.
    func testDebugForceFreeTierBeatsHouseholdPremiumToo() {
        XCTAssertFalse(EntitlementStore.resolvedUnlock(
            isPremium: false, debugForceFreeTier: true, unlocksEverythingForTesting: false, householdPremiumActive: true
        ))
    }

    func testHouseholdPremiumUnlocksLikeARealEntitlement() {
        XCTAssertTrue(EntitlementStore.resolvedUnlock(
            isPremium: false, debugForceFreeTier: false, unlocksEverythingForTesting: false, householdPremiumActive: true
        ))
        XCTAssertFalse(EntitlementStore.resolvedUnlock(
            isPremium: false, debugForceFreeTier: false, unlocksEverythingForTesting: false, householdPremiumActive: false
        ))
    }

    /// Omitting `householdPremiumActive` entirely (every pre-existing call
    /// site) must behave exactly as before this was added.
    func testResolvedUnlockDefaultsHouseholdPremiumActiveToFalse() {
        XCTAssertFalse(EntitlementStore.resolvedUnlock(isPremium: false, debugForceFreeTier: false, unlocksEverythingForTesting: false))
    }

    func testHouseholdPremiumRecordDecodesMissingFieldsAsNilRatherThanCrashing() {
        XCTAssertNil(HouseholdPremiumRecord.decode(nil))
        XCTAssertNil(HouseholdPremiumRecord.decode(""))
        XCTAssertNil(HouseholdPremiumRecord.decode("not json"))
        let empty = HouseholdPremiumRecord.decode("{}")
        XCTAssertNotNil(empty)
        XCTAssertNil(empty?.premiumUntil)
        XCTAssertNil(empty?.ownerName)
    }

    func testHouseholdPremiumRecordRoundTripsThroughEncodeDecode() {
        let until = Date(timeIntervalSince1970: 1_700_000_000)
        let record = HouseholdPremiumRecord(premiumUntil: until, ownerName: "Jordyn")
        let payload = record.encode()
        XCTAssertNotNil(payload)
        XCTAssertEqual(HouseholdPremiumRecord.decode(payload), record)
    }
}
