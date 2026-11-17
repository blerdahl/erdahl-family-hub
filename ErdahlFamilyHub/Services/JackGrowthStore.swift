import Combine
import Foundation
import Observation

/// The baby's weight, length, and head-circumference entries, synced through
/// `FamilySyncStore` so both phones see the same growth history.
///
/// Each entry is its own `FamilySyncStore` record, keyed by the entry's id,
/// rather than one record holding the whole list — so an entry one parent adds and
/// one the other parent adds around the same time don't clobber each other.
/// `FamilySyncStore.fetchAll()` already queries every record regardless of
/// key, so no separate index of known ids is needed; `records` is filtered
/// by key prefix instead. Deleting an entry writes a tombstone payload
/// rather than removing the record, since `FamilySyncStore` has no delete.
@MainActor
@Observable
final class JackGrowthStore {
    private static let keyPrefix = "growth:"
    private static let deletedPayload = "deleted"

    private let familySync: FamilySyncStore
    private let familyProfile: FamilyProfileStore
    private var cancellable: AnyCancellable?
    private var didMigrateLegacyEntries = false

    private(set) var entries: [GrowthEntry] = []

    init(familySync: FamilySyncStore, familyProfile: FamilyProfileStore) {
        self.familySync = familySync
        self.familyProfile = familyProfile
        entries = Self.parseEntries(from: familySync.records)
        migrateLegacyEntriesIfNeeded()
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                #if DEBUG
                if DemoSeed.isActive { return }
                #endif
                self?.entries = Self.parseEntries(from: records)
                self?.migrateLegacyEntriesIfNeeded()
            }
    }

    func fetchAll() async {
        await familySync.fetchAll()
    }

    func save(_ entry: GrowthEntry) async {
        guard let payload = Self.encode(entry) else { return }
        await familySync.save(key: FamilySyncKey.growth(entry.id), payload: payload)
    }

    func delete(id: String) async {
        await familySync.save(key: FamilySyncKey.growth(id), payload: Self.deletedPayload)
    }

    /// This kid's entries, newest last (same order as `entries`). An entry
    /// logged before multi-kid support (`kidID == nil`) counts toward the
    /// family's first kid as a defensive fallback while
    /// `migrateLegacyEntriesIfNeeded` catches up and rewrites it for real.
    func entries(forKidID kidID: String) -> [GrowthEntry] {
        let firstKidID = familyProfile.profile?.kids.first?.id
        return entries.filter { $0.kidID == kidID || ($0.kidID == nil && kidID == firstKidID) }
    }

    /// One-time fixup for entries saved before `GrowthEntry.kidID` existed:
    /// attaches them to the family's first kid so they don't read as
    /// belonging to nobody once a second kid is added.
    private func migrateLegacyEntriesIfNeeded() {
        guard !didMigrateLegacyEntries else { return }
        guard let firstKidID = familyProfile.profile?.kids.first?.id else { return }
        let legacy = entries.filter { $0.kidID == nil }
        didMigrateLegacyEntries = true
        guard !legacy.isEmpty else { return }
        Task {
            for entry in legacy {
                var fixed = entry
                fixed.kidID = firstKidID
                await save(fixed)
            }
        }
    }

    private static func parseEntries(from records: [String: FamilyExtraRecord]) -> [GrowthEntry] {
        records.values
            .compactMap { record -> GrowthEntry? in
                guard record.key.hasPrefix(keyPrefix), record.payload != deletedPayload else { return nil }
                return decode(record.payload)
            }
            .sorted { $0.date < $1.date }
    }

    private static func encode(_ entry: GrowthEntry) -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(entry) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decode(_ payload: String) -> GrowthEntry? {
        guard let data = payload.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(GrowthEntry.self, from: data)
    }
}


#if DEBUG
extension JackGrowthStore {
    func applyDemoEntries(_ entries: [GrowthEntry]) {
        self.entries = entries
    }
}
#endif
