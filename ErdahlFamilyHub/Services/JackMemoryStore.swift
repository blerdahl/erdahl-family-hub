import Combine
import Foundation
import Observation

/// A child's "firsts and memories" photo journal, synced through
/// `FamilySyncStore` so a first logged on one phone shows up on the other.
/// Each memory is its own `FamilySyncStore` record, keyed by the memory's
/// id, the same pattern `JackTeethStore` uses. Deleting a memory writes a
/// tombstone payload rather than removing it, since `FamilySyncStore` has
/// no delete. Photos are stored separately in `MilestonePhotoStore`, keyed
/// by `JackMemoryPhotoKey.make(for:)`.
@MainActor
@Observable
final class JackMemoryStore {
    private static let keyPrefix = "memory:"
    private static let deletedPayload = "deleted"

    private let familySync: FamilySyncStore
    private let familyProfile: FamilyProfileStore
    private var cancellable: AnyCancellable?
    private var didMigrateLegacyEntries = false

    private(set) var entries: [MemoryEntry] = []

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

    func save(_ entry: MemoryEntry) async {
        guard let payload = Self.encode(entry) else { return }
        await familySync.save(key: FamilySyncKey.memory(entry.id), payload: payload)
    }

    func delete(id: String) async {
        await familySync.save(key: FamilySyncKey.memory(id), payload: Self.deletedPayload)
    }

    /// This kid's memories, newest first (same order as `entries`). A
    /// memory logged before multi-kid support (`kidID == nil`) counts
    /// toward the family's first kid as a defensive fallback while
    /// `migrateLegacyEntriesIfNeeded` catches up and rewrites it for real.
    func entries(forKidID kidID: String) -> [MemoryEntry] {
        let firstKidID = familyProfile.profile?.kids.first?.id
        return entries.filter { $0.kidID == kidID || ($0.kidID == nil && kidID == firstKidID) }
    }

    /// One-time fixup for memories saved before `MemoryEntry.kidID` existed.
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

    private static func parseEntries(from records: [String: FamilyExtraRecord]) -> [MemoryEntry] {
        records.values
            .compactMap { record -> MemoryEntry? in
                guard record.key.hasPrefix(keyPrefix), record.payload != deletedPayload else { return nil }
                return decode(record.payload)
            }
            .sorted { lhs, rhs in
                if lhs.date != rhs.date { return lhs.date > rhs.date }
                return lhs.id < rhs.id
            }
    }

    private static func encode(_ entry: MemoryEntry) -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(entry) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decode(_ payload: String) -> MemoryEntry? {
        guard let data = payload.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(MemoryEntry.self, from: data)
    }
}


#if DEBUG
extension JackMemoryStore {
    func applyDemoEntries(_ entries: [MemoryEntry]) {
        self.entries = entries
    }
}
#endif
