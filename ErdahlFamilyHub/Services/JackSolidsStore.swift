import Combine
import Foundation
import Observation

/// The baby's solid foods log, synced through `FamilySyncStore` so both phones
/// see the same list. Also carries the "Starting solids" card's manual
/// unlock, so once either parent opens it early, both phones stop hiding it.
///
/// Each food is its own `FamilySyncStore` record, keyed by the food's id, the
/// same pattern `JackGrowthStore` uses — so a food one parent logs and one the
/// other parent logs around the same time don't clobber each other. Deleting a food
/// writes a tombstone payload rather than removing the record, since
/// `FamilySyncStore` has no delete.
@MainActor
@Observable
final class JackSolidsStore {
    private static let keyPrefix = "solidfood:"
    private static let deletedPayload = "deleted"

    private let familySync: FamilySyncStore
    private let familyProfile: FamilyProfileStore
    private var cancellable: AnyCancellable?
    private var didMigrateLegacyFoods = false

    private(set) var foods: [SolidFoodEntry] = []
    private(set) var isUnlockedManually = false

    init(familySync: FamilySyncStore, familyProfile: FamilyProfileStore) {
        self.familySync = familySync
        self.familyProfile = familyProfile
        foods = Self.parseFoods(from: familySync.records)
        isUnlockedManually = Self.parseUnlocked(from: familySync.records)
        migrateLegacyFoodsIfNeeded()
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                #if DEBUG
                if DemoSeed.isActive { return }
                #endif
                self?.foods = Self.parseFoods(from: records)
                self?.isUnlockedManually = Self.parseUnlocked(from: records)
                self?.migrateLegacyFoodsIfNeeded()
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

    /// This kid's foods, same order as `foods`. A food logged before
    /// multi-kid support (`kidID == nil`) counts toward the family's first
    /// kid as a defensive fallback while `migrateLegacyFoodsIfNeeded`
    /// catches up and rewrites it for real.
    func foods(forKidID kidID: String) -> [SolidFoodEntry] {
        let firstKidID = familyProfile.profile?.kids.first?.id
        return foods.filter { $0.kidID == kidID || ($0.kidID == nil && kidID == firstKidID) }
    }

    /// One-time fixup for foods saved before `SolidFoodEntry.kidID` existed.
    private func migrateLegacyFoodsIfNeeded() {
        guard !didMigrateLegacyFoods else { return }
        guard let firstKidID = familyProfile.profile?.kids.first?.id else { return }
        let legacy = foods.filter { $0.kidID == nil }
        didMigrateLegacyFoods = true
        guard !legacy.isEmpty else { return }
        Task {
            for entry in legacy {
                var fixed = entry
                fixed.kidID = firstKidID
                await save(fixed)
            }
        }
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


#if DEBUG
extension JackSolidsStore {
    func applyDemoFoods(_ foods: [SolidFoodEntry]) {
        self.foods = foods
        if !foods.isEmpty {
            isUnlockedManually = true
        }
    }
}
#endif
