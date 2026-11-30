import XCTest
@testable import ErdahlFamilyHub

/// Broad pre-launch pass (CloudKit conflicts): a delete on one phone racing
/// an edit on the other. Deletes are a "deleted" tombstone payload, which is
/// not JSON, so they must never be field-merged into a half-record.
final class BroadKTests: XCTestCase {
    private let tombstone = "deleted"

    func testNewerDeleteBeatsAnOlderOfflineEdit() throws {
        let base = HouseholdListRecord(bucket: .house, title: "Milk")
        var edited = base
        edited.title = "Oat milk"
        let resolved = FamilyRecordMerge.resolve(
            local: extra(encode(edited), at: 10),
            remote: extra(tombstone, at: 20),
            basePayload: encode(base)
        )
        XCTAssertEqual(resolved.payload, tombstone)
    }

    func testEditMadeAfterTheDeleteKeepsTheItem() throws {
        let base = HouseholdListRecord(bucket: .house, title: "Milk")
        var edited = base
        edited.title = "Oat milk"
        let resolved = FamilyRecordMerge.resolve(
            local: extra(tombstone, at: 10),
            remote: extra(encode(edited), at: 20),
            basePayload: encode(base)
        )
        let item: HouseholdListRecord = try decode(resolved.payload)
        XCTAssertEqual(item.title, "Oat milk")
    }

    func testDeletedSleepIsNotResurrectedByAnOlderStop() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let base = NativeLogEntry.sleep(id: "s1", kidID: "kid", start: start, end: nil)
        var stopped = base
        stopped.sleep = NativeSleepFields(end: start.addingTimeInterval(3600))
        let resolved = FamilyRecordMerge.resolve(
            local: extra(tombstone, at: 30),
            remote: extra(encode(stopped), at: 20),
            basePayload: encode(base)
        )
        XCTAssertEqual(resolved.payload, tombstone)
        XCTAssertEqual(resolved.updatedAt, Date(timeIntervalSince1970: 30))
    }

    func testBothPhonesCheckingTheSameItemStaysChecked() throws {
        let base = HouseholdListRecord(bucket: .house, title: "Milk")
        var a = base
        a.isCompleted = true
        a.completionDate = Date(timeIntervalSince1970: 1_800_000_000)
        var b = base
        b.isCompleted = true
        b.completionDate = Date(timeIntervalSince1970: 1_800_000_060)
        b.notes = "2 gallons"
        let resolved = FamilyRecordMerge.resolve(
            local: extra(encode(a), at: 10),
            remote: extra(encode(b), at: 20),
            basePayload: encode(base)
        )
        let item: HouseholdListRecord = try decode(resolved.payload)
        XCTAssertTrue(item.isCompleted)
        XCTAssertNotNil(item.completionDate)
        XCTAssertEqual(item.notes, "2 gallons")
        XCTAssertEqual(item.title, "Milk")
    }

    func testTombstoneIsNeitherAListItemNorALog() {
        XCTAssertFalse(FamilyRecordMerge.looksLikeHouseholdItem(tombstone))
        XCTAssertFalse(FamilyRecordMerge.looksLikeNativeLog(tombstone))
    }

    private func extra(_ payload: String, at seconds: TimeInterval) -> FamilyExtraRecord {
        FamilyExtraRecord(key: "k", payload: payload, updatedAt: Date(timeIntervalSince1970: seconds))
    }

    private func encode<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return String(data: try! encoder.encode(value), encoding: .utf8)!
    }

    private func decode<T: Decodable>(_ payload: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(T.self, from: Data(payload.utf8))
    }
}
