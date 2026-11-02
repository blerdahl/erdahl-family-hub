import XCTest
@testable import ErdahlFamilyHub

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

    /// Per docs/differentiation.md: the daily habit is never paywalled. Only
    /// the Premium additions listed in `Entitlements.Feature` may be gated —
    /// logging, lists, groceries, the week/month schedule, partner sync, and
    /// basic chores have no case here and so cannot be gated by construction.
    func testGatableFeaturesMatchThePremiumAdditionsOnly() {
        let gatable = Set(Entitlements.Feature.allCases.map(\.rawValue))
        let premiumAdditionsOnly: Set<String> = [
            "lookingAhead", "monthlyRecap", "pediatricianPDF", "tonightPlan",
            "mentalLoadView", "extraCaregivers", "unlimitedAsk", "themes"
        ]
        XCTAssertEqual(gatable, premiumAdditionsOnly)
    }
}
