import CloudKit
import Combine
import Foundation

/// A generic key/value record shared between Ben and Jordyn's devices.
/// `payload` holds caller-defined JSON so this store can carry ad-hoc data
/// without needing a new CloudKit record type for every feature.
struct FamilyExtraRecord: Codable, Equatable {
    var key: String
    var payload: String
    var updatedAt: Date
}

/// Shared CloudKit on/off check used by every store that mirrors local data
/// to the public database (`FamilySyncStore`, `MilestonePhotoStore`, ...).
/// CloudKit is only touched when both `EFHCloudKitEnabled` is true in
/// Info.plist and the device has an active iCloud account.
enum EFHCloudKit {
    static let containerIdentifier = "iCloud.com.erdahl.familyhub"

    static var isAvailable: Bool {
        let enabled = Bundle.main.object(forInfoDictionaryKey: "EFHCloudKitEnabled") as? Bool ?? false
        return enabled && FileManager.default.ubiquityIdentityToken != nil
    }

    static var publicDatabase: CKDatabase? {
        guard isAvailable else { return nil }
        return CKContainer(identifier: containerIdentifier).publicCloudDatabase
    }
}

/// Syncs small key/value JSON blobs between family members' devices.
///
/// CloudKit's private database is per-Apple-ID, so it can't be used to share
/// data between Ben and Jordyn's separate accounts. This store uses the
/// **public** database under one fixed container instead, keyed by `key` so
/// every device reads and writes the same record.
///
/// CloudKit is only touched when both `EFHCloudKitEnabled` is true in
/// Info.plist and the device has an active iCloud account; otherwise every
/// operation falls back to a local JSON cache so the app keeps working
/// offline or without the entitlement.
@MainActor
final class FamilySyncStore: ObservableObject, HubErrorReporting {
    private static let recordType = "FamilyExtra"

    fileprivate enum Field {
        static let key = "key"
        static let payload = "payload"
        static let updatedAt = "updatedAt"
    }

    @Published private(set) var records: [String: FamilyExtraRecord] = [:]
    @Published var errorMessage: String?

    private let cacheURL: URL

    init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        cacheURL = directory.appendingPathComponent("FamilyExtras.json")
        records = Self.loadCache(from: cacheURL)
    }

    private var publicDatabase: CKDatabase? {
        EFHCloudKit.publicDatabase
    }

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

    /// Writes the key locally right away, then tries to push it to CloudKit.
    /// The local write always succeeds; the cloud push is best-effort.
    func save(key: String, payload: String) async {
        let record = FamilyExtraRecord(key: key, payload: payload, updatedAt: Date())
        applyLocally(record)

        guard let database = publicDatabase else { return }
        do {
            try await push(record, to: database)
        } catch {
            report(error)
        }
    }

    /// Fetches the latest value for `key` from CloudKit and merges it in
    /// with last-writer-wins semantics, then returns whatever is cached
    /// locally (which is the remote value unless the local one is newer).
    @discardableResult
    func fetch(key: String) async -> FamilyExtraRecord? {
        guard let database = publicDatabase else { return records[key] }
        do {
            let ckRecord = try await database.record(for: CKRecord.ID(recordName: key))
            if let remote = FamilyExtraRecord(ckRecord: ckRecord) {
                applyLocally(remote)
            }
        } catch let error as CKError where error.code == .unknownItem {
            // No remote record yet; keep whatever is cached locally.
        } catch {
            report(error)
        }
        return records[key]
    }

    /// Pulls every `FamilyExtra` record from CloudKit and merges each one in
    /// with last-writer-wins semantics.
    func fetchAll() async {
        guard let database = publicDatabase else { return }
        do {
            let query = CKQuery(recordType: Self.recordType, predicate: NSPredicate(value: true))
            let (matches, _) = try await database.records(matching: query)
            for (_, result) in matches {
                if case .success(let ckRecord) = result, let remote = FamilyExtraRecord(ckRecord: ckRecord) {
                    applyLocally(remote)
                }
            }
        } catch {
            report(error)
        }
    }

    private func push(_ record: FamilyExtraRecord, to database: CKDatabase) async throws {
        let recordID = CKRecord.ID(recordName: record.key)
        let ckRecord: CKRecord
        if let existing = try? await database.record(for: recordID) {
            ckRecord = existing
        } else {
            ckRecord = CKRecord(recordType: Self.recordType, recordID: recordID)
        }
        ckRecord[Field.key] = record.key
        ckRecord[Field.payload] = record.payload
        ckRecord[Field.updatedAt] = record.updatedAt
        _ = try await database.save(ckRecord)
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
    static func vaccine(_ itemID: String) -> String { "vaccine:\(itemID)" }
    static func medicineDose(_ doseID: String) -> String { "medicinedose:\(doseID)" }
    static func temperature(_ readingID: String) -> String { "temperature:\(readingID)" }
    static func medicineInterval(_ medicineKey: String) -> String { "medicineinterval:\(medicineKey)" }
    static func tooth(_ toothID: String) -> String { "tooth:\(toothID)" }
    static func memory(_ memoryID: String) -> String { "memory:\(memoryID)" }
    static func sectionPin(_ kind: String) -> String { "sectionpin:\(kind)" }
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
