import Combine
import Foundation
import Observation

/// Each kid's teeth tracker, synced through `FamilySyncStore` so a tooth
/// tapped in on one phone shows as in on the other.
///
/// Each erupted tooth is its own `FamilySyncStore` record, keyed by the
/// kid's id plus the tooth's id (see `FamilySyncKey.tooth`) — the tooth id
/// alone is a fixed catalog id shared by every kid, so the kid id keeps two
/// kids' charts from colliding into one record. Clearing a tooth writes a
/// tombstone payload rather than removing it, since `FamilySyncStore` has
/// no delete.
@MainActor
@Observable
final class JackTeethStore {
    private static let keyPrefix = "tooth:"
    private static let deletedPayload = "deleted"

    private let familySync: FamilySyncStore
    private let familyProfile: FamilyProfileStore
    private var cancellable: AnyCancellable?
    private var didMigrateLegacyRecords = false

    /// Keyed by `"<kidID>:<toothID>"`.
    private(set) var records: [String: ToothEruptionRecord] = [:]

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

    func save(_ record: ToothEruptionRecord, kidID: String) async {
        var record = record
        record.kidID = kidID
        guard let payload = Self.encode(record) else { return }
        await familySync.save(key: FamilySyncKey.tooth(record.toothID, kidID: kidID), payload: payload)
    }

    func clear(toothID: String, kidID: String) async {
        await familySync.save(key: FamilySyncKey.tooth(toothID, kidID: kidID), payload: Self.deletedPayload)
    }

    /// This kid's erupted teeth, keyed by tooth id.
    func records(forKidID kidID: String) -> [String: ToothEruptionRecord] {
        var result: [String: ToothEruptionRecord] = [:]
        let prefix = "\(kidID):"
        for (compoundKey, record) in records where compoundKey.hasPrefix(prefix) {
            result[record.toothID] = record
        }
        return result
    }

    /// Parses every "tooth:" record. A pre-multi-kid key (`"tooth:<toothID>"`,
    /// no kid segment — a tooth id never itself contains ":") is attributed
    /// to the family's first kid immediately, so it shows up correctly while
    /// `migrateLegacyRecordsIfNeeded` rewrites it under a real compound key.
    private static func parseRecords(from records: [String: FamilyExtraRecord], firstKidID: String?) -> [String: ToothEruptionRecord] {
        var result: [String: ToothEruptionRecord] = [:]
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
            result["\(kidID):\(decoded.toothID)"] = decoded
        }
        return result
    }

    /// One-time fixup: rewrites any record still stored under the
    /// pre-multi-kid key (no kid segment) to the family's first kid's
    /// compound key, and tombstones the old key so it isn't picked up again.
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
