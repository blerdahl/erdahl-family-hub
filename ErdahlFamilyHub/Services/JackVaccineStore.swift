import Combine
import Foundation
import Observation

/// Each kid's vaccine checklist, synced through `FamilySyncStore` so a dose
/// logged on one phone shows as given on the other.
///
/// Each given dose is its own `FamilySyncStore` record, keyed by the kid's
/// id plus the schedule item's id (see `FamilySyncKey.vaccine`) — the
/// schedule item id alone is a fixed catalog id shared by every kid, so the
/// kid id keeps two kids' doses of the same vaccine from colliding into one
/// record. Deleting a record writes a tombstone payload rather than
/// removing it, since `FamilySyncStore` has no delete.
@MainActor
@Observable
final class JackVaccineStore {
    private static let keyPrefix = "vaccine:"
    private static let deletedPayload = "deleted"

    private let familySync: FamilySyncStore
    private let familyProfile: FamilyProfileStore
    private var cancellable: AnyCancellable?
    private var didMigrateLegacyRecords = false

    /// Keyed by `"<kidID>:<itemID>"`.
    private(set) var records: [String: VaccineDoseRecord] = [:]

    init(familySync: FamilySyncStore, familyProfile: FamilyProfileStore) {
        self.familySync = familySync
        self.familyProfile = familyProfile
        records = Self.parseRecords(from: familySync.records, firstKidID: familyProfile.profile?.kids.first?.id)
        migrateLegacyRecordsIfNeeded()
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                guard let self else { return }
                self.records = Self.parseRecords(from: records, firstKidID: self.familyProfile.profile?.kids.first?.id)
                self.migrateLegacyRecordsIfNeeded()
            }
    }

    func fetchAll() async {
        await familySync.fetchAll()
    }

    func save(_ record: VaccineDoseRecord, kidID: String) async {
        var record = record
        record.kidID = kidID
        guard let payload = Self.encode(record) else { return }
        await familySync.save(key: FamilySyncKey.vaccine(record.itemID, kidID: kidID), payload: payload)
    }

    func delete(itemID: String, kidID: String) async {
        await familySync.save(key: FamilySyncKey.vaccine(itemID, kidID: kidID), payload: Self.deletedPayload)
    }

    /// This kid's dose records, keyed by item id — the shape
    /// `JackVaccineSchedule.rows` expects.
    func records(forKidID kidID: String) -> [String: VaccineDoseRecord] {
        var result: [String: VaccineDoseRecord] = [:]
        let prefix = "\(kidID):"
        for (compoundKey, record) in records where compoundKey.hasPrefix(prefix) {
            result[record.itemID] = record
        }
        return result
    }

    /// Parses every "vaccine:" record. A pre-multi-kid key
    /// (`"vaccine:<itemID>"`, no kid segment — a vaccine item id never
    /// itself contains ":") is attributed to the family's first kid
    /// immediately, so it shows up correctly while
    /// `migrateLegacyRecordsIfNeeded` rewrites it under a real compound key.
    private static func parseRecords(from records: [String: FamilyExtraRecord], firstKidID: String?) -> [String: VaccineDoseRecord] {
        var result: [String: VaccineDoseRecord] = [:]
        for record in records.values where record.key.hasPrefix(keyPrefix) {
            guard record.payload != deletedPayload, var decoded = decode(record.payload) else { continue }
            let body = record.key.dropFirst(keyPrefix.count)
            let parts = body.split(separator: ":", maxSplits: 1)
            let kidID: String
            if parts.count == 2 {
                kidID = String(parts[0])
            } else if let firstKidID {
                kidID = firstKidID
            } else {
                continue
            }
            decoded.kidID = kidID
            result["\(kidID):\(decoded.itemID)"] = decoded
        }
        return result
    }

    /// One-time fixup: rewrites any dose still stored under the pre-multi-kid
    /// key (no kid segment) to the family's first kid's compound key, and
    /// tombstones the old key so it isn't picked up again.
    private func migrateLegacyRecordsIfNeeded() {
        guard !didMigrateLegacyRecords else { return }
        guard let firstKidID = familyProfile.profile?.kids.first?.id else { return }
        didMigrateLegacyRecords = true
        let legacyRawKeys = familySync.records.keys.filter { key in
            guard key.hasPrefix(Self.keyPrefix) else { return false }
            return !key.dropFirst(Self.keyPrefix.count).contains(":")
        }
        guard !legacyRawKeys.isEmpty else { return }
        Task {
            for key in legacyRawKeys {
                guard let raw = familySync.records[key], raw.payload != Self.deletedPayload,
                      let decoded = Self.decode(raw.payload) else { continue }
                await save(decoded, kidID: firstKidID)
                await familySync.save(key: key, payload: Self.deletedPayload)
            }
        }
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
