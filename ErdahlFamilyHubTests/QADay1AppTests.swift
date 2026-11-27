import CloudKit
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

    func testToDoMergeKeepsTitleAndDueDateFromDifferentDevices() throws {
        let base = HouseholdListRecord(bucket: .house, title: "Milk")
        var local = base
        local.title = "Milk 2%"
        var remote = base
        let due = Date(timeIntervalSince1970: 1_800_000_000)
        remote.dueDate = due
        remote.dueHasTime = true
        let resolved = FamilyRecordMerge.resolve(
            local: extra(payload: encode(local), at: Date(timeIntervalSince1970: 20)),
            remote: extra(payload: encode(remote), at: Date(timeIntervalSince1970: 10)),
            basePayload: encode(base)
        )
        let merged: HouseholdListRecord = try decode(resolved.payload)
        XCTAssertEqual(merged.title, "Milk 2%")
        XCTAssertEqual(merged.dueDate, due)
        XCTAssertTrue(merged.dueHasTime)
    }

    func testToDoMergeSameFieldPrefersTheNewerWrite() throws {
        let base = HouseholdListRecord(bucket: .house, title: "Milk")
        var local = base
        local.title = "Milk local"
        var remote = base
        remote.title = "Milk remote"
        let resolved = FamilyRecordMerge.resolve(
            local: extra(payload: encode(local), at: Date(timeIntervalSince1970: 10)),
            remote: extra(payload: encode(remote), at: Date(timeIntervalSince1970: 20)),
            basePayload: encode(base)
        )
        let merged: HouseholdListRecord = try decode(resolved.payload)
        XCTAssertEqual(merged.title, "Milk remote")
    }

    func testSleepEndMergesOntoTheSameStart() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = start.addingTimeInterval(3600)
        let base = NativeLogEntry.sleep(id: "s1", kidID: "kid", start: start, end: nil)
        var local = base
        local.sleep = NativeSleepFields(end: end)
        let remote = base
        let resolved = FamilyRecordMerge.resolve(
            local: extra(payload: encode(local), at: Date(timeIntervalSince1970: 20)),
            remote: extra(payload: encode(remote), at: Date(timeIntervalSince1970: 10)),
            basePayload: encode(base)
        )
        let merged: NativeLogEntry = try decode(resolved.payload)
        XCTAssertEqual(merged.start, start)
        XCTAssertEqual(merged.sleep?.end, end)
    }

    func testPartnerStoppingASleepSurvivesALocalStartEdit() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let base = NativeLogEntry.sleep(id: "s1", kidID: "kid", start: start, end: nil)
        var local = base
        local.start = start.addingTimeInterval(-600)
        var remote = base
        remote.sleep = NativeSleepFields(end: start.addingTimeInterval(3600))
        let resolved = FamilyRecordMerge.resolve(
            local: extra(payload: encode(local), at: Date(timeIntervalSince1970: 20)),
            remote: extra(payload: encode(remote), at: Date(timeIntervalSince1970: 10)),
            basePayload: encode(base)
        )
        let merged: NativeLogEntry = try decode(resolved.payload)
        XCTAssertEqual(merged.kidID, "kid")
        XCTAssertEqual(merged.start, start.addingTimeInterval(-600))
        XCTAssertEqual(merged.sleep?.end, start.addingTimeInterval(3600))
    }

    func testNonListRecordIsNeverRewrittenAsAToDo() {
        let local = #"{"id":"g1","kidID":"kid","weight":4.2}"#
        let remote = #"{"id":"g1","kidID":"kid","weight":4.5}"#
        let resolved = FamilyRecordMerge.resolve(
            local: extra(payload: local, at: Date(timeIntervalSince1970: 10)),
            remote: extra(payload: remote, at: Date(timeIntervalSince1970: 20)),
            basePayload: nil
        )
        XCTAssertEqual(resolved.payload, remote)
    }

    func testLegacyPublicRecordsOnlyCountWhenThisUserWroteThem() {
        XCTAssertTrue(FamilyCloud.isOwnLegacyCreator(CKCurrentUserDefaultName, ownRecordName: nil))
        XCTAssertTrue(FamilyCloud.isOwnLegacyCreator("_abc", ownRecordName: "_abc"))
        XCTAssertFalse(FamilyCloud.isOwnLegacyCreator("_someoneElse", ownRecordName: "_abc"))
        XCTAssertFalse(FamilyCloud.isOwnLegacyCreator("_someoneElse", ownRecordName: nil), "Unknown user takes nothing")
        XCTAssertFalse(FamilyCloud.isOwnLegacyCreator(nil, ownRecordName: "_abc"))
    }

    private func extra(payload: String, at: Date) -> FamilyExtraRecord {
        FamilyExtraRecord(key: "k", payload: payload, updatedAt: at)
    }

    private func encode<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return String(data: try! encoder.encode(value), encoding: .utf8)!
    }

    /// Throws (instead of `try!`) so a bad merge fails this test rather
    /// than crashing the whole unit-test run.
    private func decode<T: Decodable>(_ payload: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(T.self, from: Data(payload.utf8))
    }
}
