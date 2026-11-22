import XCTest
@testable import ErdahlFamilyHub

/// Day-1 QA checks for app-target types that need SwiftUI/StoreKit (so they
/// run in Xcode only, not the Linux harness).
final class QADay1AppTests: XCTestCase {
    func testRootSheetPicksFirstRequestInPriorityOrder() {
        XCTAssertNil(RootSheet.next(requests: [:]))
        XCTAssertNil(RootSheet.next(requests: [.ask: false, .trialOffer: false]))
        XCTAssertEqual(RootSheet.next(requests: [.trialOffer: true]), .trialOffer)
        XCTAssertEqual(RootSheet.next(requests: [.trialOffer: true, .sundayReset: true]), .sundayReset)
        XCTAssertEqual(RootSheet.next(requests: [.weeklyReview: true, .ask: true, .trialOffer: true]), .ask)
        XCTAssertEqual(Set(RootSheet.allCases.map(\.id)).count, RootSheet.allCases.count)
    }

    func testHouseholdPremiumRetractsOnlyWhenOwnCoverageEndsEarlier() {
        let shared = Date(timeIntervalSince1970: 1_900_000_000)
        XCTAssertTrue(EntitlementStore.shouldRetract(sharedUntil: shared, ownUntil: nil), "Refund / expiry with nothing left")
        XCTAssertTrue(EntitlementStore.shouldRetract(sharedUntil: .distantFuture, ownUntil: shared), "Lifetime refunded, yearly still active")
        XCTAssertFalse(EntitlementStore.shouldRetract(sharedUntil: shared, ownUntil: shared), "Unchanged")
        XCTAssertFalse(EntitlementStore.shouldRetract(sharedUntil: shared, ownUntil: shared.addingTimeInterval(86_400)), "Renewed further")
        XCTAssertFalse(EntitlementStore.shouldRetract(sharedUntil: shared, ownUntil: shared.addingTimeInterval(-0.5)), "Sub-second rounding")
    }

    func testSectionTileActivityBelongsToTheRightKid() {
        XCTAssertTrue(JackSectionOrderStore.payload(#"{"id":"g1","kidID":"kid-b"}"#, belongsTo: "kid-b", isFirstKid: false))
        XCTAssertFalse(JackSectionOrderStore.payload(#"{"id":"g1","kidID":"kid-a"}"#, belongsTo: "kid-b", isFirstKid: false))
        // Older entries without a kid belong to the first kid only.
        XCTAssertTrue(JackSectionOrderStore.payload(#"{"id":"g1"}"#, belongsTo: "kid-a", isFirstKid: true))
        XCTAssertFalse(JackSectionOrderStore.payload(#"{"id":"g1"}"#, belongsTo: "kid-b", isFirstKid: false))
        XCTAssertFalse(JackSectionOrderStore.payload("deleted", belongsTo: "kid-b", isFirstKid: false))
    }
}
