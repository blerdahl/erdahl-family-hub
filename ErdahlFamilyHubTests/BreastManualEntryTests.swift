import XCTest
@testable import ErdahlFamilyHub

final class BreastManualEntryTests: XCTestCase {
    func testBothSidesConvertMinutesToSeconds() {
        let start = Date(timeIntervalSince1970: 2_000)
        let entry = BreastManualEntry(leftMinutes: 8, rightMinutes: 6, start: start)

        XCTAssertEqual(entry.leftSeconds, 480)
        XCTAssertEqual(entry.rightSeconds, 360)
        XCTAssertEqual(entry.start, start)
        XCTAssertTrue(entry.isSavable)
        XCTAssertEqual(entry.fields?.leftSeconds, 480)
        XCTAssertEqual(entry.fields?.rightSeconds, 360)
        XCTAssertEqual(entry.fields?.feedKind, .breast)
    }

    func testOneSideOnlyLeavesTheOtherNil() {
        let leftOnly = BreastManualEntry(leftMinutes: 10, rightMinutes: 0, start: .now)
        XCTAssertEqual(leftOnly.leftSeconds, 600)
        XCTAssertNil(leftOnly.rightSeconds)
        XCTAssertTrue(leftOnly.isSavable)

        let rightOnly = BreastManualEntry(leftMinutes: 0, rightMinutes: 4, start: .now)
        XCTAssertNil(rightOnly.leftSeconds)
        XCTAssertEqual(rightOnly.rightSeconds, 240)
        XCTAssertTrue(rightOnly.isSavable)
    }

    func testBothSidesZeroIsUnsavable() {
        let entry = BreastManualEntry(leftMinutes: 0, rightMinutes: 0, start: .now)
        XCTAssertFalse(entry.isSavable)
        XCTAssertNil(entry.fields)
    }

    /// Whole minutes only — a fractional, empty, or negative typed string is
    /// rejected to 0 rather than rounded, so the Save button can't be
    /// nudged into logging a value the parent never actually typed.
    func testMinutesFromTextRejectsNonWholeOrInvalidInput() {
        XCTAssertEqual(BreastManualEntry.minutes(fromText: "8"), 8)
        XCTAssertEqual(BreastManualEntry.minutes(fromText: "8.5"), 0)
        XCTAssertEqual(BreastManualEntry.minutes(fromText: ""), 0)
        XCTAssertEqual(BreastManualEntry.minutes(fromText: "-3"), 0)
        XCTAssertEqual(BreastManualEntry.minutes(fromText: "abc"), 0)
    }

    func testEditingReplacesTheSameEntryIDWithUpdatedFields() {
        let original = NativeLogEntry.feed(
            kidID: "kid-1",
            start: Date(timeIntervalSince1970: 1_000),
            fields: NativeFeedFields(feedKind: .breast)
        )

        let edited = BreastManualEntry(leftMinutes: 5, rightMinutes: 0, start: Date(timeIntervalSince1970: 2_000))
        guard let fields = edited.fields else {
            return XCTFail("Expected savable fields")
        }
        let replacement = NativeLogEntry.feed(id: original.id, kidID: original.kidID, start: edited.start, fields: fields)

        XCTAssertEqual(replacement.id, original.id)
        XCTAssertEqual(replacement.start, edited.start)
        XCTAssertNotEqual(replacement.start, original.start)
        XCTAssertEqual(replacement.feed?.leftSeconds, 300)
        XCTAssertNil(replacement.feed?.rightSeconds)
    }
}
