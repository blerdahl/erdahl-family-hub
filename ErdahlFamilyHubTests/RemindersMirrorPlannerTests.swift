import XCTest
@testable import ErdahlFamilyHub

final class RemindersMirrorPlannerTests: XCTestCase {
    private func record(id: String = UUID().uuidString, bucket: ReminderBucket, title: String = "Item") -> HouseholdListRecord {
        HouseholdListRecord(id: id, bucket: bucket, title: title)
    }

    private func mapping(appID: String, bucket: ReminderBucket, reminderID: String) -> RemindersMirrorMapping {
        RemindersMirrorMapping(appID: appID, bucket: bucket, reminderID: reminderID)
    }

    func testNoActionsWhenNoBucketsAreEnabled() {
        let records = [record(id: "g1", bucket: .groceries)]
        let actions = RemindersMirrorPlanner.plan(records: records, mappings: [], enabledBuckets: [])
        XCTAssertTrue(actions.isEmpty)
    }

    func testUnmappedItemInAnEnabledBucketCreates() {
        let records = [record(id: "g1", bucket: .groceries, title: "Milk")]
        let actions = RemindersMirrorPlanner.plan(records: records, mappings: [], enabledBuckets: [.groceries])
        XCTAssertEqual(actions, [.init(appID: "g1", bucket: .groceries, kind: .create)])
    }

    func testMappedItemStillPresentSyncsToItsExistingReminder() {
        let records = [record(id: "g1", bucket: .groceries, title: "Milk")]
        let mappings = [mapping(appID: "g1", bucket: .groceries, reminderID: "rem-1")]
        let actions = RemindersMirrorPlanner.plan(records: records, mappings: mappings, enabledBuckets: [.groceries])
        XCTAssertEqual(actions, [.init(appID: "g1", bucket: .groceries, kind: .sync(reminderID: "rem-1"))])
    }

    func testMappedItemNoLongerInRecordsDeletes() {
        let mappings = [mapping(appID: "g1", bucket: .groceries, reminderID: "rem-1")]
        let actions = RemindersMirrorPlanner.plan(records: [], mappings: mappings, enabledBuckets: [.groceries])
        XCTAssertEqual(actions, [.init(appID: "g1", bucket: .groceries, kind: .delete(reminderID: "rem-1"))])
    }

    /// Turning sync off for one list (its bucket drops out of
    /// `enabledBuckets`) must not clean up what's already mirrored there —
    /// no create/sync for its still-open items, and no delete for its
    /// existing mapping either.
    func testDisablingABucketProducesNoActionsForItAtAll() {
        let records = [record(id: "g1", bucket: .groceries, title: "Milk")]
        let mappings = [mapping(appID: "g1", bucket: .groceries, reminderID: "rem-1")]
        let actions = RemindersMirrorPlanner.plan(records: records, mappings: mappings, enabledBuckets: [.house])
        XCTAssertTrue(actions.isEmpty)
    }

    func testOnlyEnabledBucketsAreActedOn() {
        let records = [
            record(id: "g1", bucket: .groceries, title: "Milk"),
            record(id: "h1", bucket: .house, title: "Trash")
        ]
        let actions = RemindersMirrorPlanner.plan(records: records, mappings: [], enabledBuckets: [.groceries])
        XCTAssertEqual(actions, [.init(appID: "g1", bucket: .groceries, kind: .create)])
    }

    func testHandlesCreateSyncAndDeleteTogetherAcrossBuckets() {
        let records = [
            record(id: "g1", bucket: .groceries, title: "Milk"),
            record(id: "h1", bucket: .house, title: "Trash")
        ]
        let mappings = [
            mapping(appID: "h1", bucket: .house, reminderID: "rem-h1"),
            mapping(appID: "p1", bucket: .pantry, reminderID: "rem-p1")
        ]
        let actions = RemindersMirrorPlanner.plan(records: records, mappings: mappings, enabledBuckets: [.groceries, .house, .pantry])
        XCTAssertEqual(Set(actions), Set([
            .init(appID: "g1", bucket: .groceries, kind: .create),
            .init(appID: "h1", bucket: .house, kind: .sync(reminderID: "rem-h1")),
            .init(appID: "p1", bucket: .pantry, kind: .delete(reminderID: "rem-p1"))
        ]))
    }
}

final class HouseholdCustomListMirrorPlannerTests: XCTestCase {
    private func item(id: String = UUID().uuidString, listID: String, title: String = "Item") -> HouseholdCustomListItem {
        HouseholdCustomListItem(id: id, listID: listID, title: title)
    }

    private func mapping(appID: String, listID: String, reminderID: String) -> CustomListMirrorMapping {
        CustomListMirrorMapping(appID: appID, listID: listID, reminderID: reminderID)
    }

    func testNoActionsWhenNoListsAreEnabled() {
        let items = [item(id: "i1", listID: "list-1")]
        let actions = HouseholdCustomListMirrorPlanner.plan(items: items, mappings: [], enabledListIDs: [])
        XCTAssertTrue(actions.isEmpty)
    }

    func testUnmappedItemInAnEnabledListCreates() {
        let items = [item(id: "i1", listID: "list-1", title: "Milk")]
        let actions = HouseholdCustomListMirrorPlanner.plan(items: items, mappings: [], enabledListIDs: ["list-1"])
        XCTAssertEqual(actions, [.init(appID: "i1", listID: "list-1", kind: .create)])
    }

    func testMappedItemStillPresentSyncsToItsExistingReminder() {
        let items = [item(id: "i1", listID: "list-1", title: "Milk")]
        let mappings = [mapping(appID: "i1", listID: "list-1", reminderID: "rem-1")]
        let actions = HouseholdCustomListMirrorPlanner.plan(items: items, mappings: mappings, enabledListIDs: ["list-1"])
        XCTAssertEqual(actions, [.init(appID: "i1", listID: "list-1", kind: .sync(reminderID: "rem-1"))])
    }

    func testMappedItemNoLongerPresentDeletes() {
        let mappings = [mapping(appID: "i1", listID: "list-1", reminderID: "rem-1")]
        let actions = HouseholdCustomListMirrorPlanner.plan(items: [], mappings: mappings, enabledListIDs: ["list-1"])
        XCTAssertEqual(actions, [.init(appID: "i1", listID: "list-1", kind: .delete(reminderID: "rem-1"))])
    }

    /// Turning sync off for one list (its id drops out of `enabledListIDs`)
    /// must not clean up what's already mirrored there — no create/sync
    /// for its still-open items, and no delete for its existing mapping.
    func testDisablingAListProducesNoActionsForItAtAll() {
        let items = [item(id: "i1", listID: "list-1", title: "Milk")]
        let mappings = [mapping(appID: "i1", listID: "list-1", reminderID: "rem-1")]
        let actions = HouseholdCustomListMirrorPlanner.plan(items: items, mappings: mappings, enabledListIDs: ["list-2"])
        XCTAssertTrue(actions.isEmpty)
    }

    func testOnlyEnabledListsAreActedOn() {
        let items = [
            item(id: "i1", listID: "list-1", title: "Milk"),
            item(id: "i2", listID: "list-2", title: "Rope")
        ]
        let actions = HouseholdCustomListMirrorPlanner.plan(items: items, mappings: [], enabledListIDs: ["list-1"])
        XCTAssertEqual(actions, [.init(appID: "i1", listID: "list-1", kind: .create)])
    }
}
