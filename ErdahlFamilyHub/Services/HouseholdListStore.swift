import Combine
import Foundation
import Observation

/// How a `HouseholdListRecord` chore repeats — `ChoreFrequency` without the
/// `EKRecurrenceRule` it builds for Reminders, so a chore's schedule can be
/// stored and synced as plain JSON. `ReminderStore` converts between the two.
enum HouseholdRecurrence: Codable, Equatable {
    case daily
    case weekly(weekday: Int)
}

extension HouseholdRecurrence {
    init(_ frequency: ChoreFrequency) {
        switch frequency {
        case .daily:
            self = .daily
        case .weekly(let weekday):
            self = .weekly(weekday: weekday)
        }
    }

    var choreFrequency: ChoreFrequency {
        switch self {
        case .daily:
            return .daily
        case .weekly(let weekday):
            return .weekly(weekday: weekday)
        }
    }
}

/// BrightDoor's own replacement for an `EKReminder`: one Groceries, Pantry,
/// House/Tasks to-do, chore, or Milestones row, synced the same way
/// `JackNativeLogStore` syncs a `NativeLogEntry` — one `FamilyExtraRecord`
/// per item, keyed `houselist:<id>`, through `FamilySyncStore`'s shared
/// "Family" CloudKit zone (see `FamilyCloud`). Deleting an item writes a
/// tombstone payload rather than removing the record, matching
/// `JackNativeLogStore.delete(id:)`.
///
/// `notes` carries the exact same `Assigned:`/`Aisle:`/`Chore-ID:`/`Qty:`/
/// `Milestone:` tag lines `AssigneeTag`/`AisleTag`/`ChoreTag`/`PantryTag`/
/// `MilestoneNote` already parse out of an `EKReminder`'s notes, so
/// `ReminderStore` can keep handing callers the exact same `ReminderItem`
/// shape it always has, built from this record instead of an `EKReminder`.
struct HouseholdListRecord: Codable, Equatable {
    var id: String
    var bucket: ReminderBucket
    var title: String
    var notes: String
    var isCompleted: Bool
    var dueDate: Date?
    var dueHasTime: Bool
    var completionDate: Date?
    var createdAt: Date
    var recurrence: HouseholdRecurrence?

    init(
        id: String = UUID().uuidString,
        bucket: ReminderBucket,
        title: String,
        notes: String = "",
        isCompleted: Bool = false,
        dueDate: Date? = nil,
        dueHasTime: Bool = false,
        completionDate: Date? = nil,
        createdAt: Date = Date(),
        recurrence: HouseholdRecurrence? = nil
    ) {
        self.id = id
        self.bucket = bucket
        self.title = title
        self.notes = notes
        self.isCompleted = isCompleted
        self.dueDate = dueDate
        self.dueHasTime = dueHasTime
        self.completionDate = completionDate
        self.createdAt = createdAt
        self.recurrence = recurrence
    }
}

extension HouseholdListRecord {
    /// Every field decodes with a fallback (declared in an extension so the
    /// memberwise/default initializer above stays available), the same way
    /// `BrightDoorWidgetSnapshot` does — so a record written by an older or
    /// newer build of this app, missing a field this version doesn't know
    /// about yet or added since, still decodes instead of losing the whole
    /// item.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        let bucketRaw = try container.decodeIfPresent(String.self, forKey: .bucket)
        bucket = bucketRaw.flatMap(ReminderBucket.init(rawValue:)) ?? .house
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        isCompleted = try container.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? false
        dueDate = try container.decodeIfPresent(Date.self, forKey: .dueDate)
        dueHasTime = try container.decodeIfPresent(Bool.self, forKey: .dueHasTime) ?? false
        completionDate = try container.decodeIfPresent(Date.self, forKey: .completionDate)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        recurrence = try container.decodeIfPresent(HouseholdRecurrence.self, forKey: .recurrence)
    }
}

/// Groceries, Pantry, House/Tasks to-dos (including chores), and Milestones
/// — every list `ReminderStore` used to keep in Apple Reminders, now synced
/// through the household's own CloudKit share via `FamilySyncStore`, the
/// same substrate `JackNativeLogStore` already syncs the feed/sleep/diaper
/// log through. No EventKit, no Reminders permission, and no per-list setup:
/// every bucket just exists.
///
/// `familySync` already keeps its own on-disk cache and offline-safe
/// best-effort CloudKit push (see `FamilySyncStore`), so this store adds
/// nothing beyond parsing `familySync.records` into `[HouseholdListRecord]`
/// and encoding writes back the same way.
@MainActor
@Observable
final class HouseholdListStore {
    private static let keyPrefix = "houselist:"
    private static let deletedPayload = "deleted"
    private static let migrationRecordKey = "houselist-migration-recorded"

    private let familySync: FamilySyncStore
    private var cancellable: AnyCancellable?

    private(set) var items: [HouseholdListRecord] = []

    init(familySync: FamilySyncStore) {
        self.familySync = familySync
        items = Self.parseItems(from: familySync.records)
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                #if DEBUG
                if DemoSeed.isActive { return }
                #endif
                self?.items = Self.parseItems(from: records)
            }
    }

    func fetchAll() async {
        await familySync.fetchAll()
    }

    /// Looks the record up in `freshItems` rather than the cached `items`
    /// array, so two edits to the same item in quick succession (two taps
    /// before the first one's `items` refresh has caught up) both start
    /// from the latest write instead of the second one clobbering the
    /// first. See `freshItems`.
    func item(id: String) -> HouseholdListRecord? {
        freshItems.first { $0.id == id }
    }

    /// `items`, recomputed directly from `familySync.records` rather than
    /// returning the cached array — which the `$records` sink above updates
    /// asynchronously (`.receive(on: DispatchQueue.main)` always hops, even
    /// when already on the main queue), so it can still read one run-loop
    /// turn stale immediately after a `save`/`delete` this same call stack
    /// just made. `FamilySyncStore.save` applies its write to
    /// `familySync.records` synchronously, so this is always current.
    /// Mirrors `JackNativeLogStore.refreshWidgetSnapshots()`'s identical
    /// workaround for the same lag.
    var freshItems: [HouseholdListRecord] {
        Self.parseItems(from: familySync.records)
    }

    func save(_ record: HouseholdListRecord) async {
        guard let payload = Self.encode(record) else { return }
        await familySync.save(key: Self.key(record.id), payload: payload)
    }

    /// Saves every record, pushing to CloudKit concurrently rather than one
    /// round trip at a time — used by batch writes like `addGroceries` and
    /// pantry stock changes. Each local write still applies synchronously
    /// (see `FamilySyncStore.save`), so `items` reflects the whole batch
    /// immediately regardless of network latency.
    func saveAll(_ records: [HouseholdListRecord]) async {
        await withTaskGroup(of: Void.self) { group in
            for record in records {
                group.addTask { @MainActor in await self.save(record) }
            }
        }
    }

    func delete(id: String) async {
        await familySync.save(key: Self.key(id), payload: Self.deletedPayload)
    }

    func deleteAll(ids: [String]) async {
        await withTaskGroup(of: Void.self) { group in
            for id in ids {
                group.addTask { @MainActor in await self.delete(id: id) }
            }
        }
    }

    /// Whether any device has already recorded a completed Reminders
    /// migration in the shared store — informational only; migration
    /// itself is gated per-device (see `ReminderStore`) since each phone
    /// may have had different Reminders access or list contents.
    var migrationRecordedRemotely: Bool {
        familySync.value(for: Self.migrationRecordKey) != nil
    }

    func recordMigrationDone(importedCount: Int) async {
        await familySync.save(key: Self.migrationRecordKey, payload: String(importedCount))
    }

    static func key(_ id: String) -> String { keyPrefix + id }

    private static func parseItems(from records: [String: FamilyExtraRecord]) -> [HouseholdListRecord] {
        records.values.compactMap { record -> HouseholdListRecord? in
            guard record.key.hasPrefix(keyPrefix), record.payload != deletedPayload else { return nil }
            return decode(record.payload)
        }
    }

    private static func encode(_ record: HouseholdListRecord) -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(record) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decode(_ payload: String) -> HouseholdListRecord? {
        guard let data = payload.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(HouseholdListRecord.self, from: data)
    }
}

/// Pure, synchronous planning for the one-time move off Apple Reminders —
/// no EventKit or CloudKit types, so it is directly unit-testable.
/// `ReminderStore` does the actual (read-only) Reminders fetch and hands the
/// results here as plain `Candidate` values.
enum HouseholdListMigration {
    /// One Reminders item under consideration for import — just the fields
    /// migration needs, not a full `EKReminder`.
    struct Candidate {
        var externalID: String
        var bucket: ReminderBucket
        var title: String
        var notes: String
        var isCompleted: Bool
        var dueDate: Date?
        var dueHasTime: Bool
        var completionDate: Date?
        var createdAt: Date
        var recurrence: HouseholdRecurrence?
    }

    /// The deterministic `HouseholdListRecord.id` a migrated item keeps —
    /// derived from the Reminders identifier so importing the same item on
    /// a second phone lands on the same id instead of creating a duplicate.
    static func stableID(for externalID: String) -> String {
        "migrated:\(externalID)"
    }

    /// Records to import, given what the shared store already has.
    ///
    /// Skipped when:
    /// - this candidate's deterministic id is already in the store (this
    ///   exact Reminders item was already migrated, by this phone or the
    ///   other one), or
    /// - it's a completed grocery or to-do (closed todos and bought
    ///   groceries aren't worth carrying forward; pantry has no "complete"
    ///   concept worth filtering, and every Milestones reminder is always
    ///   stored completed — see `ReminderStore.addMilestone` — so filtering
    ///   completed there would drop every milestone), or
    /// - an *incomplete* item already in the store shares its bucket and
    ///   normalized title — so groceries/todos added independently on each
    ///   phone before either one's migration ran don't double up.
    static func plan(candidates: [Candidate], existing: [HouseholdListRecord]) -> [HouseholdListRecord] {
        var existingIDs = Set(existing.map(\.id))
        var openKeys = Set(existing.filter { !$0.isCompleted }.map { openKey(bucket: $0.bucket, title: $0.title) })
        var result: [HouseholdListRecord] = []
        for candidate in candidates {
            let title = candidate.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let skipsCompleted = candidate.bucket == .groceries || candidate.bucket == .house || candidate.bucket == .tasks
            if skipsCompleted, candidate.isCompleted {
                continue
            }
            let id = stableID(for: candidate.externalID)
            guard !existingIDs.contains(id) else { continue }
            if !candidate.isCompleted {
                let key = openKey(bucket: candidate.bucket, title: title)
                guard !openKeys.contains(key) else { continue }
                openKeys.insert(key)
            }
            existingIDs.insert(id)
            result.append(HouseholdListRecord(
                id: id,
                bucket: candidate.bucket,
                title: title,
                notes: candidate.notes,
                isCompleted: candidate.isCompleted,
                dueDate: candidate.dueDate,
                dueHasTime: candidate.dueHasTime,
                completionDate: candidate.completionDate,
                createdAt: candidate.createdAt,
                recurrence: candidate.recurrence
            ))
        }
        return result
    }

    private static func openKey(bucket: ReminderBucket, title: String) -> String {
        "\(bucket.rawValue):\(IngredientLineParser.matchKey(title))"
    }
}
