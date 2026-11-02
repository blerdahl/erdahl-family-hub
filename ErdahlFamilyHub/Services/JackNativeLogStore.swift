import Combine
import Foundation
import Observation

/// BrightDoor's own feed/sleep/diaper log, synced through `FamilySyncStore` so
/// both phones see the same entries without depending on the unofficial
/// Huckleberry API. One record per entry, keyed by the entry's id, the same
/// pattern `JackSolidsStore` uses — so a feed Ben logs and one Jordyn logs
/// around the same time don't clobber each other. Deleting an entry writes a
/// tombstone payload rather than removing the record, since
/// `FamilySyncStore` has no delete.
@MainActor
@Observable
final class JackNativeLogStore {
    private static let keyPrefix = "nativelog:"
    private static let deletedPayload = "deleted"

    private let familySync: FamilySyncStore
    private var cancellable: AnyCancellable?

    private(set) var entries: [NativeLogEntry] = []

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

    func save(_ entry: NativeLogEntry) async {
        guard let payload = Self.encode(entry) else { return }
        await familySync.save(key: FamilySyncKey.nativeLog(entry.id), payload: payload)
    }

    func delete(id: String) async {
        await familySync.save(key: FamilySyncKey.nativeLog(id), payload: Self.deletedPayload)
    }

    /// Feed events for `kidID`, converted to `JackFeedEvent` for merging
    /// into the Huckleberry-sourced charts, insights, and next-feed estimate.
    func feedEvents(forKidID kidID: String) -> [JackFeedEvent] {
        entries.feedEvents(forKidID: kidID)
    }

    /// Completed sleep events for `kidID`, converted to `JackSleepEvent` for
    /// merging into the Huckleberry-sourced sleep charts and insights.
    func sleepEvents(forKidID kidID: String) -> [JackSleepEvent] {
        entries.sleepEvents(forKidID: kidID)
    }

    /// Diaper events for `kidID`, converted to `JackDiaperEvent` for merging
    /// into the Huckleberry-sourced diaper chart and insights.
    func diaperEvents(forKidID kidID: String) -> [JackDiaperEvent] {
        entries.diaperEvents(forKidID: kidID)
    }

    /// The sleep currently running for `kidID` (started but not stopped), if any.
    func activeSleep(forKidID kidID: String) -> NativeLogEntry? {
        entries.activeSleep(forKidID: kidID)
    }

    private static func parseEntries(from records: [String: FamilyExtraRecord]) -> [NativeLogEntry] {
        records.values
            .compactMap { record -> NativeLogEntry? in
                guard record.key.hasPrefix(keyPrefix), record.payload != deletedPayload else { return nil }
                return decode(record.payload)
            }
            .sorted { $0.start < $1.start }
    }

    private static func encode(_ entry: NativeLogEntry) -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(entry) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decode(_ payload: String) -> NativeLogEntry? {
        guard let data = payload.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(NativeLogEntry.self, from: data)
    }
}
