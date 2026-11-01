import Combine
import Foundation
import Observation

/// Jack's solid foods log, synced through `FamilySyncStore` so both phones
/// see the same list. Also carries the "Starting solids" card's manual
/// unlock, so once either parent opens it early, both phones stop hiding it.
///
/// Each food is its own `FamilySyncStore` record, keyed by the food's id, the
/// same pattern `JackGrowthStore` uses — so a food Ben logs and one Jordyn
/// logs around the same time don't clobber each other. Deleting a food
/// writes a tombstone payload rather than removing the record, since
/// `FamilySyncStore` has no delete.
@MainActor
@Observable
final class JackSolidsStore {
    private static let keyPrefix = "solidfood:"
    private static let deletedPayload = "deleted"

    private let familySync: FamilySyncStore
    private var cancellable: AnyCancellable?

    private(set) var foods: [SolidFoodEntry] = []
    private(set) var isUnlockedManually = false

    init(familySync: FamilySyncStore) {
        self.familySync = familySync
        foods = Self.parseFoods(from: familySync.records)
        isUnlockedManually = Self.parseUnlocked(from: familySync.records)
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                self?.foods = Self.parseFoods(from: records)
                self?.isUnlockedManually = Self.parseUnlocked(from: records)
            }
    }

    func fetchAll() async {
        await familySync.fetchAll()
    }

    func save(_ entry: SolidFoodEntry) async {
        guard let payload = Self.encode(entry) else { return }
        await familySync.save(key: FamilySyncKey.solidFood(entry.id), payload: payload)
    }

    func delete(id: String) async {
        await familySync.save(key: FamilySyncKey.solidFood(id), payload: Self.deletedPayload)
    }

    func unlock() async {
        await familySync.save(key: FamilySyncKey.solidsUnlocked, payload: "true")
    }

    private static func parseFoods(from records: [String: FamilyExtraRecord]) -> [SolidFoodEntry] {
        records.values
            .compactMap { record -> SolidFoodEntry? in
                guard record.key.hasPrefix(keyPrefix), record.payload != deletedPayload else { return nil }
                return decode(record.payload)
            }
            .sorted { $0.firstTriedDate < $1.firstTriedDate }
    }

    private static func parseUnlocked(from records: [String: FamilyExtraRecord]) -> Bool {
        records[FamilySyncKey.solidsUnlocked]?.payload == "true"
    }

    private static func encode(_ entry: SolidFoodEntry) -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(entry) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decode(_ payload: String) -> SolidFoodEntry? {
        guard let data = payload.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(SolidFoodEntry.self, from: data)
    }
}
