import XCTest
@testable import ErdahlFamilyHub

final class HouseholdListMigrationTests: XCTestCase {
    private func candidate(
        externalID: String,
        bucket: ReminderBucket,
        title: String,
        notes: String = "",
        isCompleted: Bool = false,
        dueDate: Date? = nil,
        dueHasTime: Bool = false,
        completionDate: Date? = nil,
        createdAt: Date = Date(),
        recurrence: HouseholdRecurrence? = nil
    ) -> HouseholdListMigration.Candidate {
        HouseholdListMigration.Candidate(
            externalID: externalID,
            bucket: bucket,
            title: title,
            notes: notes,
            isCompleted: isCompleted,
            dueDate: dueDate,
            dueHasTime: dueHasTime,
            completionDate: completionDate,
            createdAt: createdAt,
            recurrence: recurrence
        )
    }

    func testStableIDIsDeterministicForTheSameExternalID() {
        XCTAssertEqual(HouseholdListMigration.stableID(for: "abc-123"), HouseholdListMigration.stableID(for: "abc-123"))
        XCTAssertNotEqual(HouseholdListMigration.stableID(for: "abc-123"), HouseholdListMigration.stableID(for: "abc-124"))
    }

    func testImportsIncompleteGroceriesAndTodosOnly() {
        let candidates = [
            candidate(externalID: "g1", bucket: .groceries, title: "Milk", isCompleted: false),
            candidate(externalID: "g2", bucket: .groceries, title: "Eggs", isCompleted: true),
            candidate(externalID: "h1", bucket: .house, title: "Trash", isCompleted: false),
            candidate(externalID: "h2", bucket: .house, title: "Laundry", isCompleted: true)
        ]
        let planned = HouseholdListMigration.plan(candidates: candidates, existing: [])
        XCTAssertEqual(planned.map(\.title).sorted(), ["Milk", "Trash"])
        XCTAssertTrue(planned.allSatisfy { !$0.isCompleted })
    }

    /// Every Milestones reminder is always saved completed (see
    /// `ReminderStore.addMilestone`), so the "skip completed" rule that
    /// protects groceries/todos from importing stale history must not
    /// apply to milestones, or migration would import none of them.
    func testImportsMilestonesEvenThoughTheyAreAlwaysCompleted() {
        let candidates = [
            candidate(externalID: "m1", bucket: .milestones, title: "Weight · 8 lb 6 oz", isCompleted: true),
            candidate(externalID: "m2", bucket: .milestones, title: "First smile", isCompleted: true)
        ]
        let planned = HouseholdListMigration.plan(candidates: candidates, existing: [])
        XCTAssertEqual(planned.count, 2)
    }

    /// Pantry has no "complete" concept worth filtering — every row imports
    /// as-is, matching the live Pantry list.
    func testImportsPantryRegardlessOfCompletedState() {
        let candidates = [
            candidate(externalID: "p1", bucket: .pantry, title: "Flour", isCompleted: false),
            candidate(externalID: "p2", bucket: .pantry, title: "Sugar", isCompleted: true)
        ]
        let planned = HouseholdListMigration.plan(candidates: candidates, existing: [])
        XCTAssertEqual(planned.map(\.title).sorted(), ["Flour", "Sugar"])
    }

    func testSkipsACandidateWhoseDeterministicIDAlreadyExists() {
        let existingID = HouseholdListMigration.stableID(for: "g1")
        let existing = [HouseholdListRecord(id: existingID, bucket: .groceries, title: "Milk")]
        let candidates = [candidate(externalID: "g1", bucket: .groceries, title: "Milk")]
        let planned = HouseholdListMigration.plan(candidates: candidates, existing: existing)
        XCTAssertTrue(planned.isEmpty, "re-running migration (a second phone) must not duplicate an already-imported item")
    }

    /// Two phones migrating the same Reminders list independently, each
    /// having already added "Milk" to the shared store before either one's
    /// migration ran, should not end up with two "Milk" rows.
    func testSkipsAnIncompleteCandidateMatchingAnExistingOpenItemByNormalizedTitle() {
        let existing = [HouseholdListRecord(id: "already-added", bucket: .groceries, title: "milk.")]
        let candidates = [candidate(externalID: "g1", bucket: .groceries, title: "Milk")]
        let planned = HouseholdListMigration.plan(candidates: candidates, existing: existing)
        XCTAssertTrue(planned.isEmpty)
    }

    /// A *completed* existing item sharing the same title must not block
    /// importing an open Reminders item with that title — only open items
    /// are deduped by title.
    func testDoesNotDedupeByTitleAgainstACompletedExistingItem() {
        let existing = [HouseholdListRecord(id: "already-added", bucket: .groceries, title: "Milk", isCompleted: true)]
        let candidates = [candidate(externalID: "g1", bucket: .groceries, title: "Milk")]
        let planned = HouseholdListMigration.plan(candidates: candidates, existing: existing)
        XCTAssertEqual(planned.count, 1)
    }

    /// The same title appearing twice within the Reminders list itself
    /// (candidates, not `existing`) should only import once.
    func testDedupesDuplicateTitlesWithinTheSameMigrationBatch() {
        let candidates = [
            candidate(externalID: "g1", bucket: .groceries, title: "Milk"),
            candidate(externalID: "g2", bucket: .groceries, title: "milk")
        ]
        let planned = HouseholdListMigration.plan(candidates: candidates, existing: [])
        XCTAssertEqual(planned.count, 1)
    }

    func testTitleDedupeIsScopedPerBucket() {
        let existing = [HouseholdListRecord(id: "existing-task", bucket: .tasks, title: "Call dentist")]
        let candidates = [candidate(externalID: "h1", bucket: .house, title: "Call dentist")]
        let planned = HouseholdListMigration.plan(candidates: candidates, existing: existing)
        XCTAssertEqual(planned.count, 1, "the same title in a different bucket is a different item")
    }

    func testSkipsBlankTitles() {
        let candidates = [candidate(externalID: "g1", bucket: .groceries, title: "   ")]
        let planned = HouseholdListMigration.plan(candidates: candidates, existing: [])
        XCTAssertTrue(planned.isEmpty)
    }

    func testMigratedRecordKeepsTheSourceFieldsAndDeterministicID() {
        let due = Date()
        let candidates = [
            candidate(
                externalID: "chore-1",
                bucket: .house,
                title: "Wash bottles",
                notes: "Chore-ID: abc\nAssigned: alex",
                isCompleted: false,
                dueDate: due,
                dueHasTime: true,
                recurrence: .daily
            )
        ]
        let planned = HouseholdListMigration.plan(candidates: candidates, existing: [])
        guard let record = planned.first else {
            return XCTFail("expected one migrated record")
        }
        XCTAssertEqual(record.id, HouseholdListMigration.stableID(for: "chore-1"))
        XCTAssertEqual(record.title, "Wash bottles")
        XCTAssertEqual(record.notes, "Chore-ID: abc\nAssigned: alex")
        XCTAssertEqual(record.dueDate, due)
        XCTAssertTrue(record.dueHasTime)
        XCTAssertEqual(record.recurrence, .daily)
    }
}

final class HouseholdListRecordDecodingTests: XCTestCase {
    /// An old or newer build's JSON, missing a field this version doesn't
    /// know about (or never writing one it still expects), must still
    /// decode — the whole point of giving every field a decoding default.
    func testDecodesWithEveryFieldMissing() {
        let data = Data("{}".utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let record = try? decoder.decode(HouseholdListRecord.self, from: data)
        XCTAssertNotNil(record)
        XCTAssertEqual(record?.bucket, .house)
        XCTAssertEqual(record?.title, "")
        XCTAssertFalse(record?.isCompleted ?? true)
    }

    func testRoundTripsThroughEncodeAndDecode() {
        let original = HouseholdListRecord(
            bucket: .pantry,
            title: "Flour",
            notes: "Qty: 2\nUnit: cups",
            dueDate: Date(),
            recurrence: .weekly(weekday: 3)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? encoder.encode(original),
              let decoded = try? decoder.decode(HouseholdListRecord.self, from: data) else {
            return XCTFail("expected round-trip to succeed")
        }
        XCTAssertEqual(decoded.id, original.id)
        XCTAssertEqual(decoded.bucket, original.bucket)
        XCTAssertEqual(decoded.title, original.title)
        XCTAssertEqual(decoded.notes, original.notes)
        XCTAssertEqual(decoded.recurrence, original.recurrence)
    }
}
