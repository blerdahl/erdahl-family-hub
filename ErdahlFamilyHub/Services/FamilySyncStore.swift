import CloudKit
import Combine
import Foundation

/// A generic key/value record shared between the family's devices.
/// `payload` holds caller-defined JSON so this store can carry ad-hoc data
/// without needing a new CloudKit record type for every feature.
struct FamilyExtraRecord: Codable, Equatable {
    var key: String
    var payload: String
    var updatedAt: Date
}

/// Shared CloudKit on/off check used by `FamilyCloud` and by the legacy
/// public-database fallback in `FamilySyncStore` and `MilestonePhotoStore`.
/// CloudKit is only touched when both `EFHCloudKitEnabled` is true in
/// Info.plist and the device has an active iCloud account.
enum EFHCloudKit {
    static let containerIdentifier = "iCloud.com.erdahl.familyhub"

    /// `EFHCloudKitEnabled` alone, without the `ubiquityIdentityToken` check
    /// `isAvailable` also does — lets `FamilyCloud` tell an entitlement
    /// that's off in this build apart from a device that's just signed out.
    static var isEntitlementEnabled: Bool {
        Bundle.main.object(forInfoDictionaryKey: "EFHCloudKitEnabled") as? Bool ?? false
    }

    static var isAvailable: Bool {
        isEntitlementEnabled && FileManager.default.ubiquityIdentityToken != nil
    }

    static var publicDatabase: CKDatabase? {
        guard isAvailable else { return nil }
        return CKContainer(identifier: containerIdentifier).publicCloudDatabase
    }
}

/// Syncs small key/value JSON blobs between family members' devices.
///
/// Reads and writes go through `FamilyCloud`'s private "Family" zone,
/// shared zone-wide with a `CKShare` between the two parents' own Apple
/// IDs, rather than a database visible to every install of the app — see
/// `FamilyCloud` and differentiation.md's "Private and on-device" principle.
/// An install that predates zone sharing also reads the old shared
/// **public** database as a fallback until `FamilyCloud` finishes copying
/// its records into the zone (`FamilyCloud.migratePublicRecordsIfNeeded`);
/// a new family's install never has anything there and never writes to it.
///
/// CloudKit is only touched when both `EFHCloudKitEnabled` is true in
/// Info.plist and the device has an active iCloud account; otherwise every
/// operation falls back to a local JSON cache so the app keeps working
/// offline or without the entitlement.
@MainActor
final class FamilySyncStore: ObservableObject, HubErrorReporting {
    static let recordType = "FamilyExtra"

    /// Internal (not `fileprivate`) so `FamilyCloudRecordCopy` can read these
    /// same key names when migrating a public-database record into the
    /// private zone, rather than duplicating the string literals.
    enum Field {
        static let key = "key"
        static let payload = "payload"
        static let updatedAt = "updatedAt"
    }

    @Published private(set) var records: [String: FamilyExtraRecord] = [:]
    @Published var errorMessage: String?
    /// True while `fetchAll()` is running. Foreground catch-up, Reminders
    /// reloads, and the 60-second foreground poll (8801) can all ask for a
    /// fetch at once; overlapping fetches raced on `zoneChangeToken` and
    /// re-ran the public-record migration in parallel, so a second caller
    /// now just skips while one is in flight.
    private var isFetching = false

    private let familyCloud: FamilyCloud
    private let defaults: UserDefaults
    private let cacheURL: URL

    /// `cacheURL` defaults to `FamilyExtras.json` in Application Support;
    /// tests that need an isolated on-disk cache (rather than this shared
    /// file every other `FamilySyncStore` instance also reads/writes) pass
    /// their own temp file instead.
    init(familyCloud: FamilyCloud, defaults: UserDefaults = .standard, cacheURL: URL? = nil) {
        self.familyCloud = familyCloud
        self.defaults = defaults
        if let cacheURL {
            self.cacheURL = cacheURL
        } else {
            let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            self.cacheURL = directory.appendingPathComponent("FamilyExtras.json")
        }
        records = Self.loadCache(from: self.cacheURL)
    }

    /// The change token from the last successful zone delta fetch, so the
    /// next one only pulls what changed since then.
    private var zoneChangeToken: CKServerChangeToken? {
        get {
            guard let data = defaults.data(forKey: Self.zoneChangeTokenKey) else { return nil }
            return try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: data)
        }
        set {
            guard let newValue, let data = try? NSKeyedArchiver.archivedData(withRootObject: newValue, requiringSecureCoding: true) else {
                defaults.removeObject(forKey: Self.zoneChangeTokenKey)
                return
            }
            defaults.set(data, forKey: Self.zoneChangeTokenKey)
        }
    }

    private static let zoneChangeTokenKey = "familySync.zoneChangeToken"

    func value(for key: String) -> String? {
        records[key]?.payload
    }

    /// The most recent `updatedAt` among cached records whose key starts
    /// with `keyPrefix`, or `nil` if none exist. Used to derive "last
    /// logged" activity for a feature without a bespoke date field, since
    /// every `FamilyExtraRecord` already carries its own write time.
    func latestUpdate(keyPrefix: String) -> Date? {
        records.latestUpdate(keyPrefix: keyPrefix)
    }

    /// Writes the key locally right away, then tries to push it to the
    /// family zone. The local write always succeeds; the cloud push is
    /// best-effort, and never touches the legacy public database.
    func save(key: String, payload: String) async {
        // Before `applyLocally` publishes it, so partner heads-ups know this
        // device wrote it.
        PartnerHeadsUpMonitor.shared.noteLocalSave(key: key)
        let record = FamilyExtraRecord(key: key, payload: payload, updatedAt: Date())
        applyLocally(record)

        guard await familyCloud.ensureZoneReady(), let database = familyCloud.database, let zoneID = familyCloud.zoneID else {
            // Offline or CloudKit not ready yet: remember to push this later
            // instead of leaving it only on this phone.
            if EFHCloudKit.isAvailable { markPendingPush(key) }
            return
        }
        do {
            try await push(record, to: database, zoneID: zoneID)
            clearPendingPush(key)
        } catch {
            markPendingPush(key)
            report(error)
        }
    }

    // MARK: - Pending pushes

    /// Keys whose last cloud push failed (offline, a CloudKit hiccup, or a
    /// conflict), persisted so a log made with no signal still reaches the
    /// partner on a later sync instead of staying only on this phone.
    private static let pendingPushKeysKey = "familySync.pendingPushKeys"

    private var pendingPushKeys: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.pendingPushKeysKey) ?? []) }
        set { defaults.set(Array(newValue), forKey: Self.pendingPushKeysKey) }
    }

    private func markPendingPush(_ key: String) {
        var keys = pendingPushKeys
        guard keys.insert(key).inserted else { return }
        pendingPushKeys = keys
    }

    private func clearPendingPush(_ key: String) {
        var keys = pendingPushKeys
        guard keys.remove(key) != nil else { return }
        pendingPushKeys = keys
    }

    /// Re-pushes anything a previous save couldn't, oldest key order not
    /// guaranteed. Stops at the first failure (most likely still offline)
    /// and stays quiet about it — the original save already reported.
    private func retryPendingPushes(database: CKDatabase, zoneID: CKRecordZone.ID) async {
        let keys = pendingPushKeys
        guard !keys.isEmpty else { return }
        for key in keys.sorted() {
            guard let record = records[key] else {
                clearPendingPush(key)
                continue
            }
            do {
                try await push(record, to: database, zoneID: zoneID)
                clearPendingPush(key)
            } catch {
                break
            }
        }
    }

    /// Fetches the latest value for `key` from the family zone (and, until
    /// this device's migration finishes, the legacy public database too)
    /// and merges it in with last-writer-wins semantics, then returns
    /// whatever is cached locally.
    @discardableResult
    func fetch(key: String) async -> FamilyExtraRecord? {
        if await familyCloud.ensureZoneReady(), let database = familyCloud.database, let zoneID = familyCloud.zoneID {
            do {
                let ckRecord = try await database.record(for: CKRecord.ID(recordName: key, zoneID: zoneID))
                if let remote = FamilyExtraRecord(ckRecord: ckRecord) {
                    applyLocally(remote)
                }
            } catch let error as CKError where error.code == .unknownItem {
                // No remote record yet in the zone; keep whatever is cached locally.
            } catch {
                report(error)
            }
        }
        if !familyCloud.hasMigratedPublicRecords, let legacyDatabase = EFHCloudKit.publicDatabase {
            do {
                let ckRecord = try await legacyDatabase.record(for: CKRecord.ID(recordName: key))
                if let remote = FamilyExtraRecord(ckRecord: ckRecord) {
                    applyLocally(remote)
                }
            } catch let error as CKError where error.code == .unknownItem {
                // No legacy record either.
            } catch {
                report(error)
            }
        }
        return records[key]
    }

    /// Pulls everything that changed in the family zone since the last
    /// sync and merges each one in with last-writer-wins semantics. Until
    /// this device's one-time migration out of the legacy public database
    /// finishes, also pulls everything from there the same way, so an
    /// existing install keeps seeing both sides while it catches up.
    ///
    /// `migratePublicRecordsIfNeeded()` only *starts* that migration (in
    /// its own `Task`) rather than running it here, so a slow or failing
    /// copy out of the public database can never delay this fetch — and,
    /// through `ReminderStore.performReload()`, reminders loading on
    /// launch.
    func fetchAll() async {
        #if DEBUG
        if DemoSeed.isActive { return }
        #endif
        guard !isFetching else { return }
        isFetching = true
        defer { isFetching = false }
        familyCloud.migratePublicRecordsIfNeeded()

        if await familyCloud.ensureZoneReady(), let changes = await familyCloud.fetchZoneChanges(since: zoneChangeToken) {
            for ckRecord in changes.changed where ckRecord.recordType == Self.recordType {
                if let remote = FamilyExtraRecord(ckRecord: ckRecord) {
                    applyLocally(remote)
                }
            }
            for deletedID in changes.deletedIDs {
                removeLocally(key: deletedID.recordName)
            }
            zoneChangeToken = changes.token
            if let database = familyCloud.database, let zoneID = familyCloud.zoneID {
                await retryPendingPushes(database: database, zoneID: zoneID)
            }
        }

        guard !familyCloud.hasMigratedPublicRecords, let legacyDatabase = EFHCloudKit.publicDatabase else { return }
        do {
            let query = CKQuery(recordType: Self.recordType, predicate: NSPredicate(value: true))
            let (matches, _) = try await legacyDatabase.records(matching: query)
            for (_, result) in matches {
                if case .success(let ckRecord) = result, let remote = FamilyExtraRecord(ckRecord: ckRecord) {
                    applyLocally(remote)
                }
            }
        } catch {
            report(error)
        }
    }

    private func push(_ record: FamilyExtraRecord, to database: CKDatabase, zoneID: CKRecordZone.ID) async throws {
        let recordID = CKRecord.ID(recordName: record.key, zoneID: zoneID)
        let ckRecord: CKRecord
        if let existing = try? await database.record(for: recordID) {
            if keepsNewerRemote(existing, over: record) { return }
            ckRecord = existing
        } else {
            ckRecord = CKRecord(recordType: Self.recordType, recordID: recordID)
        }
        ckRecord[Field.key] = record.key
        ckRecord[Field.payload] = record.payload
        ckRecord[Field.updatedAt] = record.updatedAt
        do {
            _ = try await database.save(ckRecord)
        } catch let error as CKError where error.code == .serverRecordChanged {
            // Another device saved this key in between: last writer (by
            // `updatedAt`) wins, retried once on top of the server's copy.
            guard let server = error.serverRecord else { throw error }
            if keepsNewerRemote(server, over: record) { return }
            server[Field.key] = record.key
            server[Field.payload] = record.payload
            server[Field.updatedAt] = record.updatedAt
            _ = try await database.save(server)
        }
    }

    /// When the cloud already holds a newer write for this key, adopts it
    /// locally and skips the push instead of overwriting it.
    private func keepsNewerRemote(_ ckRecord: CKRecord, over record: FamilyExtraRecord) -> Bool {
        guard let remote = FamilyExtraRecord(ckRecord: ckRecord), remote.updatedAt > record.updatedAt else { return false }
        applyLocally(remote)
        return true
    }

    /// Last-writer-wins: only replaces the cached record if the incoming one
    /// is newer (or there is nothing cached yet).
    private func applyLocally(_ record: FamilyExtraRecord) {
        if let existing = records[record.key], existing.updatedAt > record.updatedAt {
            return
        }
        records[record.key] = record
        saveCache()
    }

    /// Drops a record the family zone no longer has, reported through
    /// `CKFetchRecordZoneChangesOperation`'s deleted-record ids.
    private func removeLocally(key: String) {
        guard records.removeValue(forKey: key) != nil else { return }
        saveCache()
    }

    /// Called from Settings' "Delete all my data": drops every cached
    /// record and the on-disk cache, and forgets the zone change token so a
    /// future sync starts from scratch rather than replaying old deletes.
    /// `FamilyCloud.deleteFamilyData()` handles the CloudKit side.
    func deleteAllLocalData() {
        records = [:]
        zoneChangeToken = nil
        pendingPushKeys = []
        try? FileManager.default.removeItem(at: cacheURL)
    }

    private func saveCache() {
        do {
            let data = try JSONEncoder().encode(records)
            try data.write(to: cacheURL, options: .atomic)
        } catch {
            report(error)
        }
    }

    private static func loadCache(from url: URL) -> [String: FamilyExtraRecord] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: FamilyExtraRecord].self, from: data)) ?? [:]
    }
}

#if DEBUG
extension FamilySyncStore {
    /// Writes `payload` straight into the local cache, with none of
    /// `save(_:)`'s CloudKit push — used only by
    /// `FamilyProfileStore.applyDemoProfile` so a later `records` publish
    /// (from `DemoSeed` seeding native log/growth/memory entries) decodes
    /// back to the same profile instead of finding the key missing.
    func seedRecordForDemo(key: String, payload: String) {
        records[key] = FamilyExtraRecord(key: key, payload: payload, updatedAt: Date())
    }
}
#endif

/// Keys for the record types this app currently syncs through `FamilySyncStore`.
/// Each reminder's own assignment or use-by date gets its own record, named by
/// the Reminders identifier, so a stale cached record never applies to a
/// reminder that was deleted and recreated with a new identifier.
enum FamilySyncKey {
    static func assignee(_ reminderID: String) -> String { "assignee:\(reminderID)" }
    static func useBy(_ reminderID: String) -> String { "useby:\(reminderID)" }
    static func choreAssignee(_ choreID: String) -> String { "chore:\(choreID)" }
    static func aisle(_ reminderID: String) -> String { "aisle:\(reminderID)" }
    static func milestone(_ reminderID: String) -> String { "milestone:\(reminderID)" }
    static func growth(_ entryID: String) -> String { "growth:\(entryID)" }
    static func solidFood(_ entryID: String) -> String { "solidfood:\(entryID)" }
    static let solidsUnlocked = "solidsUnlocked"
    /// `kidID` disambiguates a dose record keyed by a vaccine schedule item
    /// id that's shared, unchanged, across every kid in the family — so two
    /// kids' doses of the same vaccine item don't collide into one record.
    static func vaccine(_ itemID: String, kidID: String) -> String { "vaccine:\(kidID):\(itemID)" }
    static func medicineDose(_ doseID: String) -> String { "medicinedose:\(doseID)" }
    static func temperature(_ readingID: String) -> String { "temperature:\(readingID)" }
    static func medicineInterval(_ medicineKey: String) -> String { "medicineinterval:\(medicineKey)" }
    /// Same `kidID` disambiguation as `vaccine(_:kidID:)`, since a tooth id
    /// is also a fixed catalog id shared by every kid.
    static func tooth(_ toothID: String, kidID: String) -> String { "tooth:\(kidID):\(toothID)" }
    static func memory(_ memoryID: String) -> String { "memory:\(memoryID)" }
    static func sectionPin(_ kind: String) -> String { "sectionpin:\(kind)" }
    static func nativeLog(_ entryID: String) -> String { "nativelog:\(entryID)" }
    /// Single family-wide record for whoever's declared themselves on duty
    /// right now — see `OnDutyShiftStore`.
    static let onDuty = "onDuty"
    /// Single family-wide record carrying whichever adult's real Premium
    /// purchase currently covers the household — see
    /// `EntitlementStore.observeHouseholdPremium`.
    static let householdPremium = "householdPremium"
    private static let formulaSupplyPrefix = "formulasupply:"
    /// Single per-kid record of formula on hand — see `FormulaSupplyStore`.
    static func formulaSupply(_ kidID: String) -> String { "\(formulaSupplyPrefix)\(kidID)" }
    /// The kid id a `formulaSupply(_:)` key was built from, or nil for any
    /// other key — lets `FormulaSupplyStore` recover which kid each synced
    /// record belongs to without keeping a second mapping of its own.
    static func formulaSupplyKidID(fromKey key: String) -> String? {
        guard key.hasPrefix(formulaSupplyPrefix) else { return nil }
        return String(key.dropFirst(formulaSupplyPrefix.count))
    }
    private static let diaperSupplyPrefix = "diapersupply:"
    /// Single per-kid record of diapers/wipes on hand — see `DiaperSupplyStore`.
    static func diaperSupply(_ kidID: String) -> String { "\(diaperSupplyPrefix)\(kidID)" }
    /// The kid id a `diaperSupply(_:)` key was built from, or nil for any
    /// other key — mirrors `formulaSupplyKidID(fromKey:)`.
    static func diaperSupplyKidID(fromKey key: String) -> String? {
        guard key.hasPrefix(diaperSupplyPrefix) else { return nil }
        return String(key.dropFirst(diaperSupplyPrefix.count))
    }
    private static let choreStarGoalPrefix = "chorestargoal:"
    /// Single per-kid record of a chore-stars reward goal — see `ChoreStarsStore`.
    static func choreStarGoal(_ kidID: String) -> String { "\(choreStarGoalPrefix)\(kidID)" }
    /// The kid id a `choreStarGoal(_:)` key was built from, or nil for any
    /// other key — mirrors `formulaSupplyKidID(fromKey:)`.
    static func choreStarGoalKidID(fromKey key: String) -> String? {
        guard key.hasPrefix(choreStarGoalPrefix) else { return nil }
        return String(key.dropFirst(choreStarGoalPrefix.count))
    }
    private static let mealPlanPrefix = "mealplan:"
    /// Single per-week record of planned dinners — see `MealPlanStore`.
    static func mealPlan(_ weekKey: String) -> String { "\(mealPlanPrefix)\(weekKey)" }
    /// The week key a `mealPlan(_:)` key was built from, or nil for any
    /// other key — mirrors `formulaSupplyKidID(fromKey:)`.
    static func mealPlanWeekKey(fromKey key: String) -> String? {
        guard key.hasPrefix(mealPlanPrefix) else { return nil }
        return String(key.dropFirst(mealPlanPrefix.count))
    }
}

extension [String: FamilyExtraRecord] {
    /// The most recent `updatedAt` among records whose key starts with
    /// `keyPrefix`. Shared by `FamilySyncStore` and anything that keeps its
    /// own `@Observable` mirror of `records` (like `JackSectionOrderStore`),
    /// so both compute "last logged" the same way.
    func latestUpdate(keyPrefix: String) -> Date? {
        values
            .filter { $0.key.hasPrefix(keyPrefix) }
            .map(\.updatedAt)
            .max()
    }
}

private extension FamilyExtraRecord {
    init?(ckRecord: CKRecord) {
        guard let key = ckRecord[FamilySyncStore.Field.key] as? String,
              let payload = ckRecord[FamilySyncStore.Field.payload] as? String,
              let updatedAt = ckRecord[FamilySyncStore.Field.updatedAt] as? Date else {
            return nil
        }
        self.key = key
        self.payload = payload
        self.updatedAt = updatedAt
    }
}
