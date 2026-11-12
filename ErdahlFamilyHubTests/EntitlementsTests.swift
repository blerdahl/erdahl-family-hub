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
}
