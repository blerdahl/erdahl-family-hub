import Combine
import Foundation
import Observation

/// Jack's "firsts and memories" photo journal, synced through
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
    private var cancellable: AnyCancellable?

    private(set) var entries: [MemoryEntry] = []

    init(familySync: FamilySyncStore) {
        self.familySync = familySync
        entries = Self.parseEntries(from: familySync.records)
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                self?.entries = Self.parseEntries(from: records)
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
