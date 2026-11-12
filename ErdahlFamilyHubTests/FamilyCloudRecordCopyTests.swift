import CloudKit
import XCTest
@testable import ErdahlFamilyHub

/// Exercises `FamilyCloudRecordCopy` against in-memory `CKRecord` /
/// `CKAsset` values — no iCloud account required. This is the helper that
/// replaced the `allKeys()` + untyped subscript loop that trapped with
/// "Index out of range" during public-record migration (TestFlight 8801/3101).
final class FamilyCloudRecordCopyTests: XCTestCase {
    private var temporaryFiles: [URL] = []

    override func tearDown() {
        for url in temporaryFiles {
            try? FileManager.default.removeItem(at: url)
        }
        temporaryFiles.removeAll()
        super.tearDown()
    }

    func testFamilyExtraCopiesKnownStringAndDateFields() {
        let sourceID = CKRecord.ID(recordName: "nativelog:entry-1")
        let source = CKRecord(recordType: FamilySyncStore.recordType, recordID: sourceID)
        let updatedAt = Date(timeIntervalSince1970: 1_700_000_000)
        source[FamilySyncStore.Field.key] = "nativelog:entry-1"
        source[FamilySyncStore.Field.payload] = "{\"kind\":\"sleep\"}"
        source[FamilySyncStore.Field.updatedAt] = updatedAt

        let destID = CKRecord.ID(recordName: sourceID.recordName, zoneID: Self.familyZone)
        let outcome = FamilyCloudRecordCopy.copy(source, to: destID)

        XCTAssertEqual(outcome.temporaryFileURLs, [])
        guard let copy = outcome.record else {
            return XCTFail("Expected a copied FamilyExtra record")
        }
        XCTAssertEqual(copy.recordType, FamilySyncStore.recordType)
        XCTAssertEqual(copy.recordID, destID)
        XCTAssertEqual(copy.object(forKey: FamilySyncStore.Field.key) as? String, "nativelog:entry-1")
        XCTAssertEqual(copy.object(forKey: FamilySyncStore.Field.payload) as? String, "{\"kind\":\"sleep\"}")
        XCTAssertEqual(copy.object(forKey: FamilySyncStore.Field.updatedAt) as? Date, updatedAt)
    }

    func testFamilyExtraDoesNotCopyUnknownKeys() {
        let source = CKRecord(recordType: FamilySyncStore.recordType, recordID: CKRecord.ID(recordName: "extra"))
        source[FamilySyncStore.Field.key] = "k"
        source["unexpected"] = "should-not-be-copied"

        let outcome = FamilyCloudRecordCopy.copy(source, to: CKRecord.ID(recordName: "extra", zoneID: Self.familyZone))

        guard let copy = outcome.record else {
            return XCTFail("Expected a copied FamilyExtra record")
        }
        XCTAssertEqual(copy.object(forKey: FamilySyncStore.Field.key) as? String, "k")
        XCTAssertNil(copy.object(forKey: "unexpected"))
    }

    func testFamilyExtraSkipsMissingKnownKeysAndStillCopiesTheRest() {
        let source = CKRecord(recordType: FamilySyncStore.recordType, recordID: CKRecord.ID(recordName: "partial"))
        source[FamilySyncStore.Field.key] = "only-key"

        let outcome = FamilyCloudRecordCopy.copy(source, to: CKRecord.ID(recordName: "partial", zoneID: Self.familyZone))

        guard let copy = outcome.record else {
            return XCTFail("A partial FamilyExtra should still copy the fields it has")
        }
        XCTAssertEqual(copy.object(forKey: FamilySyncStore.Field.key) as? String, "only-key")
        XCTAssertNil(copy.object(forKey: FamilySyncStore.Field.payload))
        XCTAssertNil(copy.object(forKey: FamilySyncStore.Field.updatedAt))
    }

    func testUnknownRecordTypeProducesAnEmptyOutcome() {
        let source = CKRecord(recordType: "SomethingElse", recordID: CKRecord.ID(recordName: "x"))
        source["key"] = "v"
        let outcome = FamilyCloudRecordCopy.copy(source, to: CKRecord.ID(recordName: "x", zoneID: Self.familyZone))
        XCTAssertNil(outcome.record)
        XCTAssertEqual(outcome.temporaryFileURLs, [])
    }

    func testMilestonePhotoCopiesAssetWhenTheFileIsReadable() throws {
        let bytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A])
        let originalURL = try writeTemporaryFile(named: "photo.png", contents: bytes)
        let source = CKRecord(recordType: MilestonePhotoStore.recordType, recordID: CKRecord.ID(recordName: "photo-1"))
        let updatedAt = Date(timeIntervalSince1970: 1_700_000_100)
        source[MilestonePhotoStore.Field.milestoneKey] = "first-smile"
        source[MilestonePhotoStore.Field.updatedAt] = updatedAt
        source[MilestonePhotoStore.Field.image] = CKAsset(fileURL: originalURL)

        let outcome = FamilyCloudRecordCopy.copy(source, to: CKRecord.ID(recordName: "photo-1", zoneID: Self.familyZone))
        temporaryFiles.append(contentsOf: outcome.temporaryFileURLs)

        guard let copy = outcome.record else {
            return XCTFail("Expected a copied MilestonePhoto record")
        }
        XCTAssertEqual(copy.object(forKey: MilestonePhotoStore.Field.milestoneKey) as? String, "first-smile")
        XCTAssertEqual(copy.object(forKey: MilestonePhotoStore.Field.updatedAt) as? Date, updatedAt)
        guard let asset = copy.object(forKey: MilestonePhotoStore.Field.image) as? CKAsset,
              let copiedURL = asset.fileURL as URL? else {
            return XCTFail("Expected a copied CKAsset with a file URL")
        }
        XCTAssertEqual(outcome.temporaryFileURLs, [copiedURL])
        XCTAssertNotEqual(copiedURL, originalURL)
        XCTAssertTrue(FileManager.default.isReadableFile(atPath: copiedURL.path))
        XCTAssertEqual(try Data(contentsOf: copiedURL), bytes)
    }

    func testMilestonePhotoSkipsMissingAssetFileAndStillCopiesOtherFields() throws {
        // Write a file so CKAsset can be created, then remove it so the
        // helper sees a missing backing file (the "asset not downloaded" case).
        let missingURL = try writeTemporaryFile(named: "gone.jpg", contents: Data([0x00]))
        let source = CKRecord(recordType: MilestonePhotoStore.recordType, recordID: CKRecord.ID(recordName: "photo-missing"))
        source[MilestonePhotoStore.Field.milestoneKey] = "first-step"
        source[MilestonePhotoStore.Field.updatedAt] = Date(timeIntervalSince1970: 1_700_000_200)
        source[MilestonePhotoStore.Field.image] = CKAsset(fileURL: missingURL)
        try FileManager.default.removeItem(at: missingURL)
        temporaryFiles.removeAll { $0 == missingURL }

        let outcome = FamilyCloudRecordCopy.copy(source, to: CKRecord.ID(recordName: "photo-missing", zoneID: Self.familyZone))

        XCTAssertEqual(outcome.temporaryFileURLs, [])
        guard let copy = outcome.record else {
            return XCTFail("Metadata should still migrate when the asset file is missing")
        }
        XCTAssertEqual(copy.object(forKey: MilestonePhotoStore.Field.milestoneKey) as? String, "first-step")
        XCTAssertNotNil(copy.object(forKey: MilestonePhotoStore.Field.updatedAt) as? Date)
        XCTAssertNil(copy.object(forKey: MilestonePhotoStore.Field.image))
    }

    private func writeTemporaryFile(named name: String, contents: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString)-\(name)")
        try contents.write(to: url)
        temporaryFiles.append(url)
        return url
    }

    private static let familyZone = CKRecordZone.ID(zoneName: "Family", ownerName: CKCurrentUserDefaultName)
}
