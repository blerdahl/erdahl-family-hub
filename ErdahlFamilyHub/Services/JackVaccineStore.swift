import Combine
import Foundation
import Observation

/// Jack's vaccine checklist, synced through `FamilySyncStore` so a dose
/// logged on one phone shows as given on the other.
///
/// Each given dose is its own `FamilySyncStore` record, keyed by the
/// schedule item's id — the same pattern `JackSolidsStore` uses. Deleting a
/// record writes a tombstone payload rather than removing it, since
/// `FamilySyncStore` has no delete.
@MainActor
@Observable
final class JackVaccineStore {
    private static let keyPrefix = "vaccine:"
    private static let deletedPayload = "deleted"

    private let familySync: FamilySyncStore
    private var cancellable: AnyCancellable?

    private(set) var records: [String: VaccineDoseRecord] = [:]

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

    func save(_ record: VaccineDoseRecord) async {
        guard let payload = Self.encode(record) else { return }
        await familySync.save(key: FamilySyncKey.vaccine(record.itemID), payload: payload)
    }

    func delete(itemID: String) async {
        await familySync.save(key: FamilySyncKey.vaccine(itemID), payload: Self.deletedPayload)
    }

    private static func parseRecords(from records: [String: FamilyExtraRecord]) -> [String: VaccineDoseRecord] {
        var result: [String: VaccineDoseRecord] = [:]
        for record in records.values where record.key.hasPrefix(keyPrefix) {
            guard record.payload != deletedPayload, let decoded = decode(record.payload) else { continue }
            result[decoded.itemID] = decoded
        }
        return result
    }

    private static func encode(_ record: VaccineDoseRecord) -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(record) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decode(_ payload: String) -> VaccineDoseRecord? {
        guard let data = payload.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(VaccineDoseRecord.self, from: data)
    }
}
