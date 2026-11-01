import Combine
import Foundation
import Observation

/// Jack's teeth tracker, synced through `FamilySyncStore` so a tooth tapped
/// in on one phone shows as in on the other.
///
/// Each erupted tooth is its own `FamilySyncStore` record, keyed by the
/// tooth's id — the same pattern `JackVaccineStore` uses. Clearing a tooth
/// writes a tombstone payload rather than removing it, since `FamilySyncStore`
/// has no delete.
@MainActor
@Observable
final class JackTeethStore {
    private static let keyPrefix = "tooth:"
    private static let deletedPayload = "deleted"

    private let familySync: FamilySyncStore
    private var cancellable: AnyCancellable?

    private(set) var records: [String: ToothEruptionRecord] = [:]

    init(familySync: FamilySyncStore) {
        self.familySync = familySync
        records = Self.parseRecords(from: familySync.records)
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                self?.records = Self.parseRecords(from: records)
            }
    }

    func fetchAll() async {
        await familySync.fetchAll()
    }

    func save(_ record: ToothEruptionRecord) async {
        guard let payload = Self.encode(record) else { return }
        await familySync.save(key: FamilySyncKey.tooth(record.toothID), payload: payload)
    }

    func clear(toothID: String) async {
        await familySync.save(key: FamilySyncKey.tooth(toothID), payload: Self.deletedPayload)
    }

    private static func parseRecords(from records: [String: FamilyExtraRecord]) -> [String: ToothEruptionRecord] {
        var result: [String: ToothEruptionRecord] = [:]
        for record in records.values where record.key.hasPrefix(keyPrefix) {
            guard record.payload != deletedPayload, let decoded = decode(record.payload) else { continue }
            result[decoded.toothID] = decoded
        }
        return result
    }

    private static func encode(_ record: ToothEruptionRecord) -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(record) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decode(_ payload: String) -> ToothEruptionRecord? {
        guard let data = payload.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(ToothEruptionRecord.self, from: data)
    }
}
