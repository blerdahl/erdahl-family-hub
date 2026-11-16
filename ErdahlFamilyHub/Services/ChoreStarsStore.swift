import Combine
import Foundation
import Observation

/// Per-kid chore-stars reward goal, synced through `FamilySyncStore` the
/// same way `FormulaSupplyStore` mirrors its own records. Star *totals*
/// themselves are not stored here — see `ChoreStars` — only the optional
/// goal a parent sets and the "redeemed" marker "Reset" writes.
@MainActor
@Observable
final class ChoreStarsStore {
    private let familySync: FamilySyncStore
    private var cancellable: AnyCancellable?

    private(set) var goalsByKidID: [String: KidStarGoal] = [:]

    init(familySync: FamilySyncStore) {
        self.familySync = familySync
        goalsByKidID = Self.parse(familySync.records)
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                self?.goalsByKidID = Self.parse(records)
            }
    }

    func goal(forKidID kidID: String) -> KidStarGoal {
        goalsByKidID[kidID] ?? .empty
    }

    func save(_ goal: KidStarGoal, forKidID kidID: String) async {
        goalsByKidID[kidID] = goal
        guard let payload = Self.encode(goal) else { return }
        await familySync.save(key: FamilySyncKey.choreStarGoal(kidID), payload: payload)
    }

    /// "Redeem": stars earned before now stop counting toward the running
    /// total, without touching any chore's completion state.
    func redeem(forKidID kidID: String) async {
        var goal = goal(forKidID: kidID)
        goal.redeemedAt = Date()
        await save(goal, forKidID: kidID)
    }

    private static func parse(_ records: [String: FamilyExtraRecord]) -> [String: KidStarGoal] {
        var result: [String: KidStarGoal] = [:]
        for (key, record) in records {
            guard let kidID = FamilySyncKey.choreStarGoalKidID(fromKey: key), let goal = decode(record.payload) else { continue }
            result[kidID] = goal
        }
        return result
    }

    private static func encode(_ goal: KidStarGoal) -> String? {
        guard let data = try? JSONEncoder().encode(goal) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decode(_ payload: String) -> KidStarGoal? {
        guard let data = payload.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(KidStarGoal.self, from: data)
    }
}
