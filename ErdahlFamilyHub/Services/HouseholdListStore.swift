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
    enum CodingKeys: String, CodingKey {
        case id, bucket, title, notes, isCompleted, dueDate, dueHasTime, completionDate, createdAt, recurrence
        /// "yyyy-MM-dd" of a date-only due date. See `DateOnlyDue`.
        case dueDay
    }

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
        dueHasTime = try container.decodeIfPresent(Bool.self, forKey: .dueHasTime) ?? false
        let storedDue = try container.decodeIfPresent(Date.self, forKey: .dueDate)
        if let storedDue, !dueHasTime {
            dueDate = DateOnlyDue.inMemory(stored: storedDue, dueDay: try? container.decodeIfPresent(String.self, forKey: .dueDay))
        } else {
            dueDate = storedDue
        }
        completionDate = try container.decodeIfPresent(Date.self, forKey: .completionDate)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        recurrence = try container.decodeIfPresent(HouseholdRecurrence.self, forKey: .recurrence)
    }
    /// Writes date-only due dates in the floating-day format (noon UTC plus
    /// `dueDay`); see `DateOnlyDue`.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(bucket, forKey: .bucket)
        try container.encode(title, forKey: .title)
        try container.encode(notes, forKey: .notes)
        try container.encode(isCompleted, forKey: .isCompleted)
        try container.encode(dueHasTime, forKey: .dueHasTime)
        if let dueDate, !dueHasTime {
            let floating = DateOnlyDue.stored(inMemory: dueDate)
            try container.encode(floating.date, forKey: .dueDate)
            try container.encode(floating.dueDay, forKey: .dueDay)
        } else {
            try container.encodeIfPresent(dueDate, forKey: .dueDate)
        }
        try container.encodeIfPresent(completionDate, forKey: .completionDate)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(recurrence, forKey: .recurrence)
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
    private static let customListDefinitionPrefix = "customlist-def:"
    private static let customListItemPrefix = "customlist-item:"
    private static let builtInListMetaPrefix = "todolist-meta:"

    private let familySync: FamilySyncStore
    private var cancellable: AnyCancellable?

    private(set) var items: [HouseholdListRecord] = []
    /// User-created lists on top of the five built-in buckets — see
    /// `HouseholdListDefinition`. Kept separate from `items` since these
    /// never belong to a `ReminderBucket`.
    private(set) var customListDefinitions: [HouseholdListDefinition] = []
    private(set) var customListItems: [HouseholdCustomListItem] = []
    private(set) var houseMeta: BuiltInListMeta = BuiltInListMeta(name: BuiltInListDefaults.name(for: .house), icon: BuiltInListDefaults.icon(for: .house))
    private(set) var tasksMeta: BuiltInListMeta = BuiltInListMeta(name: BuiltInListDefaults.name(for: .tasks), icon: BuiltInListDefaults.icon(for: .tasks))

    init(familySync: FamilySyncStore) {
        self.familySync = familySync
        items = Self.parseItems(from: familySync.records)
        customListDefinitions = Self.parseCustomListDefinitions(from: familySync.records)
        customListItems = Self.parseCustomListItems(from: familySync.records)
        houseMeta = Self.parseBuiltInListMeta(from: familySync.records, bucket: .house)
        tasksMeta = Self.parseBuiltInListMeta(from: familySync.records, bucket: .tasks)
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                #if DEBUG
                if DemoSeed.isActive { return }
                #endif
                self?.items = Self.parseItems(from: records)
                self?.customListDefinitions = Self.parseCustomListDefinitions(from: records)
                self?.customListItems = Self.parseCustomListItems(from: records)
                self?.houseMeta = Self.parseBuiltInListMeta(from: records, bucket: .house)
                self?.tasksMeta = Self.parseBuiltInListMeta(from: records, bucket: .tasks)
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

    /// Saves every record the same way `save(_:)` saves one typed item:
    /// one write, and its CloudKit push, after another. Batch adds used to
    /// push concurrently, which is the one storage difference between a
    /// typed add and a recipe/meal/Ask batch add.
    func saveAll(_ records: [HouseholdListRecord]) async {
        for record in records {
            await save(record)
        }
    }

    /// True when this item's key is gone from the synced store entirely.
    /// A normal delete leaves a `deleted` tombstone, so a missing key means
    /// something removed the record rather than the user deleting it.
    func isMissingFromStore(id: String) -> Bool {
        familySync.records[Self.key(id)] == nil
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

    // MARK: - Custom lists

    /// Looks the definition up in `freshCustomListDefinitions` rather than
    /// the cached array, for the same back-to-back-edit reason as `item(id:)`.
    func customListDefinition(id: String) -> HouseholdListDefinition? {
        freshCustomListDefinitions.first { $0.id == id }
    }

    /// Mirrors `freshItems` — recomputed directly from `familySync.records`
    /// rather than the cached `customListDefinitions`, which the `$records`
    /// sink above updates one run-loop turn later.
    var freshCustomListDefinitions: [HouseholdListDefinition] {
        Self.parseCustomListDefinitions(from: familySync.records)
    }

    var freshCustomListItems: [HouseholdCustomListItem] {
        Self.parseCustomListItems(from: familySync.records)
    }

    func saveCustomListDefinition(_ definition: HouseholdListDefinition) async {
        guard let payload = Self.encodeDefinition(definition) else { return }
        await familySync.save(key: Self.customListDefinitionKey(definition.id), payload: payload)
    }

    func deleteCustomListDefinition(id: String) async {
        await familySync.save(key: Self.customListDefinitionKey(id), payload: Self.deletedPayload)
    }

    func saveCustomListItem(_ item: HouseholdCustomListItem) async {
        guard let payload = Self.encodeItem(item) else { return }
        await familySync.save(key: Self.customListItemKey(item.id), payload: payload)
    }

    func deleteCustomListItem(id: String) async {
        await familySync.save(key: Self.customListItemKey(id), payload: Self.deletedPayload)
    }

    func deleteCustomListItems(ids: [String]) async {
        await withTaskGroup(of: Void.self) { group in
            for id in ids {
                group.addTask { @MainActor in await self.deleteCustomListItem(id: id) }
            }
        }
    }

    static func customListDefinitionKey(_ id: String) -> String { customListDefinitionPrefix + id }
    static func customListItemKey(_ id: String) -> String { customListItemPrefix + id }

    // MARK: - Built-in list metadata (House/Tasks name, icon, hidden)

    /// `houseMeta`/`tasksMeta`, recomputed directly from `familySync.records`
    /// for the same back-to-back-edit reason as `freshItems`.
    func freshBuiltInListMeta(bucket: ReminderBucket) -> BuiltInListMeta {
        Self.parseBuiltInListMeta(from: familySync.records, bucket: bucket)
    }

    func saveBuiltInListMeta(_ meta: BuiltInListMeta, bucket: ReminderBucket) async {
        guard let payload = Self.encodeBuiltInListMeta(meta) else { return }
        await familySync.save(key: Self.builtInListMetaKey(bucket), payload: payload)
    }

    static func builtInListMetaKey(_ bucket: ReminderBucket) -> String { builtInListMetaPrefix + bucket.rawValue }

    private static func parseBuiltInListMeta(from records: [String: FamilyExtraRecord], bucket: ReminderBucket) -> BuiltInListMeta {
        let key = builtInListMetaKey(bucket)
        guard let payload = records[key]?.payload, payload != deletedPayload, let decoded = decodeBuiltInListMeta(payload) else {
            return BuiltInListMeta(name: BuiltInListDefaults.name(for: bucket), icon: BuiltInListDefaults.icon(for: bucket))
        }
        var meta = decoded
        if meta.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            meta.name = BuiltInListDefaults.name(for: bucket)
        }
        return meta
    }

    private static func encodeBuiltInListMeta(_ meta: BuiltInListMeta) -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(meta) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decodeBuiltInListMeta(_ payload: String) -> BuiltInListMeta? {
        guard let data = payload.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(BuiltInListMeta.self, from: data)
    }

    private static func parseCustomListDefinitions(from records: [String: FamilyExtraRecord]) -> [HouseholdListDefinition] {
        records.values.compactMap { record -> HouseholdListDefinition? in
            guard record.key.hasPrefix(customListDefinitionPrefix), record.payload != deletedPayload else { return nil }
            return decodeDefinition(record.payload)
        }
    }

    private static func parseCustomListItems(from records: [String: FamilyExtraRecord]) -> [HouseholdCustomListItem] {
        records.values.compactMap { record -> HouseholdCustomListItem? in
            guard record.key.hasPrefix(customListItemPrefix), record.payload != deletedPayload else { return nil }
            return decodeItem(record.payload)
        }
    }

    private static func encodeDefinition(_ definition: HouseholdListDefinition) -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(definition) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decodeDefinition(_ payload: String) -> HouseholdListDefinition? {
        guard let data = payload.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(HouseholdListDefinition.self, from: data)
    }

    private static func encodeItem(_ item: HouseholdCustomListItem) -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(item) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decodeItem(_ payload: String) -> HouseholdCustomListItem? {
        guard let data = payload.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(HouseholdCustomListItem.self, from: data)
    }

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

/// A user-created list on top of the five built-in buckets — "Costco",
/// "Packing", etc. Stored through `FamilySyncStore` the same way
/// `HouseholdListRecord` is, under its own key prefix
/// (`HouseholdListStore.customListDefinitionPrefix`) so older builds that
/// don't know about custom lists simply never see these keys. Deliberately
/// not a `ReminderBucket` case — an older build decodes an unknown bucket
/// raw value as `.house` (see `HouseholdListRecord.init(from:)`), which
/// would leak custom-list items into House to-dos, grocery alerts, and the
/// digest on a phone still running that build.
struct HouseholdListDefinition: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var icon: String
    var createdAt: Date
    var updatedAt: Date

    init(
        id: String = UUID().uuidString,
        name: String,
        icon: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

extension HouseholdListDefinition {
    /// Same decode-with-defaults pattern as `HouseholdListRecord.init(from:)`
    /// — every field falls back rather than failing the whole decode, so a
    /// payload from an older or newer build still loads. An unrecognized
    /// icon name falls back to `HouseholdCustomListIcon.defaultSymbolName`
    /// rather than failing or storing an arbitrary string Siri/SwiftUI might
    /// not render.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        icon = HouseholdCustomListIcon.sanitized(try container.decodeIfPresent(String.self, forKey: .icon))
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
    }
}

/// One checklist row on a `HouseholdListDefinition` — just a title and
/// completion state, no aisles/assignees/due dates/pantry fields, matching
/// the "just title + checked state" scope of custom lists. Stored under its
/// own prefix (`HouseholdListStore.customListItemPrefix`), distinct from
/// both `houselist:` and the definition prefix.
struct HouseholdCustomListItem: Codable, Equatable, Identifiable {
    var id: String
    var listID: String
    var title: String
    var isCompleted: Bool
    var createdAt: Date
    var completionDate: Date?
    /// Plain note text plus an `Assigned:` tag line, parsed/written the same
    /// way `AssigneeTag` already does for `HouseholdListRecord.notes` — lets
    /// a custom list's rows carry an assignee like House/Tasks do.
    var notes: String
    var dueDate: Date?
    var dueHasTime: Bool

    init(
        id: String = UUID().uuidString,
        listID: String,
        title: String,
        isCompleted: Bool = false,
        createdAt: Date = Date(),
        completionDate: Date? = nil,
        notes: String = "",
        dueDate: Date? = nil,
        dueHasTime: Bool = false
    ) {
        self.id = id
        self.listID = listID
        self.title = title
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.completionDate = completionDate
        self.notes = notes
        self.dueDate = dueDate
        self.dueHasTime = dueHasTime
    }
}

extension HouseholdCustomListItem {
    enum CodingKeys: String, CodingKey {
        case id, listID, title, isCompleted, createdAt, completionDate, notes, dueDate, dueHasTime
        /// "yyyy-MM-dd" of a date-only due date. See `DateOnlyDue`.
        case dueDay
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        listID = try container.decodeIfPresent(String.self, forKey: .listID) ?? ""
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        isCompleted = try container.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? false
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        completionDate = try container.decodeIfPresent(Date.self, forKey: .completionDate)
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        dueHasTime = try container.decodeIfPresent(Bool.self, forKey: .dueHasTime) ?? false
        let storedDue = try container.decodeIfPresent(Date.self, forKey: .dueDate)
        if let storedDue, !dueHasTime {
            dueDate = DateOnlyDue.inMemory(stored: storedDue, dueDay: try? container.decodeIfPresent(String.self, forKey: .dueDay))
        } else {
            dueDate = storedDue
        }
    }
    /// Writes date-only due dates in the floating-day format (noon UTC plus
    /// `dueDay`); see `DateOnlyDue`.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(listID, forKey: .listID)
        try container.encode(title, forKey: .title)
        try container.encode(isCompleted, forKey: .isCompleted)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(completionDate, forKey: .completionDate)
        try container.encode(notes, forKey: .notes)
        try container.encode(dueHasTime, forKey: .dueHasTime)
        if let dueDate, !dueHasTime {
            let floating = DateOnlyDue.stored(inMemory: dueDate)
            try container.encode(floating.date, forKey: .dueDate)
            try container.encode(floating.dueDay, forKey: .dueDay)
        } else {
            try container.encodeIfPresent(dueDate, forKey: .dueDate)
        }
    }

}


/// Display name/icon/hidden flag for House and Tasks, letting a family
/// rename, re-icon, or hide BrightDoor's two built-in to-do lists the same
/// way they manage a list of their own, without disturbing
/// `HubSettings.houseListName`/`tasksListName` (which stay the names used
/// to find/mirror into an Apple Reminders list). Stored under its own key
/// prefix (`HouseholdListStore.builtInListMetaPrefix`), decode-with-defaults
/// like `HouseholdListDefinition`, so an older build that doesn't know
/// about this record just ignores it.
struct BuiltInListMeta: Codable, Equatable {
    var name: String
    var icon: String
    var isHidden: Bool
    var updatedAt: Date

    init(name: String, icon: String, isHidden: Bool = false, updatedAt: Date = Date()) {
        self.name = name
        self.icon = icon
        self.isHidden = isHidden
        self.updatedAt = updatedAt
    }
}

extension BuiltInListMeta {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        icon = HouseholdCustomListIcon.sanitized(try container.decodeIfPresent(String.self, forKey: .icon))
        isHidden = try container.decodeIfPresent(Bool.self, forKey: .isHidden) ?? false
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }
}

/// `House`/`Tasks` before a family ever customizes them — generic wording
/// rather than the old Reminders-era default in `ListDefaults.legacyHouse`
/// (`ListDefaults.house` stays only for Reminders list matching/mirroring).
enum BuiltInListDefaults {
    static func name(for bucket: ReminderBucket) -> String {
        switch bucket {
        case .house: return "House"
        case .tasks: return "Tasks"
        case .groceries, .milestones, .pantry: return bucket.rawValue.capitalized
        }
    }

    static func icon(for bucket: ReminderBucket) -> String {
        switch bucket {
        case .house: return HouseholdCustomListIcon.house.rawValue
        case .tasks: return HouseholdCustomListIcon.checklist.rawValue
        case .groceries, .milestones, .pantry: return HouseholdCustomListIcon.defaultSymbolName
        }
    }
}

/// Pure visibility rule for a built-in list a family has hidden: it still
/// shows back up on its own once something (Siri "Add a task", a chore)
/// gives it an open item again, rather than staying hidden with no way to
/// see what got added to it.
enum BuiltInListVisibility {
    static func isVisible(isHidden: Bool, hasOpenItems: Bool) -> Bool {
        !isHidden || hasOpenItems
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
