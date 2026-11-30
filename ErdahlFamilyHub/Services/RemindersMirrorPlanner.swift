import Foundation

/// A locally persisted link between one `HouseholdListRecord.id` and the
/// `EKReminder.calendarItemIdentifier` this device created for it in the
/// Reminders list Settings has chosen for that bucket's optional sync — see
/// `ReminderStore`'s mirror reconcile. Kept as plain, EventKit-free data so
/// the matching logic below (`RemindersMirrorPlanner`) is testable without
/// EventKit, the same way `HouseholdListMigration.Candidate` keeps the
/// read-only Reminders import testable.
struct RemindersMirrorMapping: Codable, Equatable {
    var appID: String
    var bucket: ReminderBucket
    var reminderID: String
}

/// Pure, synchronous planning for the optional one-way app -> Reminders
/// mirror (Settings > Lists > "Sync with Apple Reminders"). `ReminderStore`
/// does the actual EventKit reads/writes for whatever this returns; nothing
/// here touches `EKReminder` or `EKEventStore`, so it's directly
/// unit-testable, mirroring `HouseholdListMigration`.
enum RemindersMirrorPlanner {
    struct Action: Hashable {
        enum Kind: Hashable {
            /// No Reminders item exists yet for this app item — create one.
            case create
            /// Push this app item's latest fields into the Reminders item
            /// already mapped to it (also moving it to the bucket's
            /// currently chosen list, in case that changed).
            case sync(reminderID: String)
            /// This app item no longer exists, but a Reminders item this
            /// device created for it still does — remove it.
            case delete(reminderID: String)
        }
        var appID: String
        var bucket: ReminderBucket
        var kind: Kind
    }

    /// `records` should already exclude deleted/tombstoned items (what
    /// `HouseholdListStore.freshItems` already returns). A bucket missing
    /// from `enabledBuckets` is "sync off for this list": its items produce
    /// no create/sync actions, and any mapping already recorded for it
    /// produces no delete action either — so turning a single list's sync
    /// off (or the whole toggle off) leaves whatever is already in
    /// Reminders alone instead of cleaning it up.
    static func plan(
        records: [HouseholdListRecord],
        mappings: [RemindersMirrorMapping],
        enabledBuckets: Set<ReminderBucket>
    ) -> [Action] {
        guard !enabledBuckets.isEmpty else { return [] }
        let mappingByAppID = Dictionary(mappings.map { ($0.appID, $0) }, uniquingKeysWith: { first, _ in first })
        let activeRecords = records.filter { enabledBuckets.contains($0.bucket) }
        let activeIDs = Set(activeRecords.map(\.id))

        var actions: [Action] = []
        for record in activeRecords {
            if let mapping = mappingByAppID[record.id] {
                actions.append(Action(appID: record.id, bucket: record.bucket, kind: .sync(reminderID: mapping.reminderID)))
            } else {
                actions.append(Action(appID: record.id, bucket: record.bucket, kind: .create))
            }
        }
        for mapping in mappings where enabledBuckets.contains(mapping.bucket) && !activeIDs.contains(mapping.appID) {
            actions.append(Action(appID: mapping.appID, bucket: mapping.bucket, kind: .delete(reminderID: mapping.reminderID)))
        }
        return actions
    }
}

/// Same idea as `RemindersMirrorMapping`, keyed by
/// `HouseholdCustomListItem.listID` instead of `ReminderBucket` — a custom
/// list has no bucket to key off of, and `ReminderBucket` stays a closed
/// five-case enum on purpose (see `HouseholdListDefinition`'s doc comment),
/// so this is a sibling type rather than a case added to
/// `RemindersMirrorMapping`.
struct CustomListMirrorMapping: Codable, Equatable {
    var appID: String
    var listID: String
    var reminderID: String
}

/// Pure, synchronous planning for the optional one-way app -> Reminders
/// mirror of custom-list items — the same create/sync/delete shape as
/// `RemindersMirrorPlanner`, just keyed by `listID` (a custom list's own id)
/// rather than `ReminderBucket`. `ReminderStore` does the actual EventKit
/// work for whatever this returns.
enum HouseholdCustomListMirrorPlanner {
    struct Action: Hashable {
        enum Kind: Hashable {
            case create
            case sync(reminderID: String)
            case delete(reminderID: String)
        }
        var appID: String
        var listID: String
        var kind: Kind
    }

    /// `items` should already exclude deleted/tombstoned rows (what
    /// `HouseholdListStore.freshCustomListItems` already returns). A list
    /// missing from `enabledListIDs` is "sync off for this list": its items
    /// produce no create/sync actions, and any mapping already recorded for
    /// it produces no delete action either — turning a single list's sync
    /// off (or the whole toggle off) leaves whatever is already in
    /// Reminders alone instead of cleaning it up.
    static func plan(
        items: [HouseholdCustomListItem],
        mappings: [CustomListMirrorMapping],
        enabledListIDs: Set<String>
    ) -> [Action] {
        guard !enabledListIDs.isEmpty else { return [] }
        let mappingByAppID = Dictionary(mappings.map { ($0.appID, $0) }, uniquingKeysWith: { first, _ in first })
        let activeItems = items.filter { enabledListIDs.contains($0.listID) }
        let activeIDs = Set(activeItems.map(\.id))

        var actions: [Action] = []
        for item in activeItems {
            if let mapping = mappingByAppID[item.id] {
                actions.append(Action(appID: item.id, listID: item.listID, kind: .sync(reminderID: mapping.reminderID)))
            } else {
                actions.append(Action(appID: item.id, listID: item.listID, kind: .create))
            }
        }
        for mapping in mappings where enabledListIDs.contains(mapping.listID) && !activeIDs.contains(mapping.appID) {
            actions.append(Action(appID: mapping.appID, listID: mapping.listID, kind: .delete(reminderID: mapping.reminderID)))
        }
        return actions
    }
}
