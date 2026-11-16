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
        let mappingByAppID = Dictionary(uniqueKeysWithValues: mappings.map { ($0.appID, $0) })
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
