import Combine
import Foundation
import Observation

/// Diapers and wipes on hand, per kid, synced through `FamilySyncStore` the
/// same way `FormulaSupplyStore` mirrors its own records — so a count
/// either parent sets shows up on the other phone. See `SupplyEstimate` for
/// the pure days-remaining/low-stock logic this store just persists and syncs.
@MainActor
@Observable
final class DiaperSupplyStore {
    private let familySync: FamilySyncStore
    private var cancellable: AnyCancellable?

    private(set) var statesByKidID: [String: DiaperSupplyState] = [:]

    init(familySync: FamilySyncStore) {
        self.familySync = familySync
        statesByKidID = Self.parse(familySync.records)
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                #if DEBUG
                if DemoSeed.isActive { return }
                #endif
                self?.statesByKidID = Self.parse(records)
            }
    }

    func state(forKidID kidID: String) -> DiaperSupplyState {
        statesByKidID[kidID] ?? .empty
    }

    func save(_ state: DiaperSupplyState, forKidID kidID: String) async {
        statesByKidID[kidID] = state
        guard let payload = Self.encode(state) else { return }
        await familySync.save(key: FamilySyncKey.diaperSupply(kidID), payload: payload)
    }

    private static func parse(_ records: [String: FamilyExtraRecord]) -> [String: DiaperSupplyState] {
        var result: [String: DiaperSupplyState] = [:]
        for (key, record) in records {
            guard let kidID = FamilySyncKey.diaperSupplyKidID(fromKey: key), let state = decode(record.payload) else { continue }
            result[kidID] = state
        }
        return result
    }

    private static func encode(_ state: DiaperSupplyState) -> String? {
        guard let data = try? JSONEncoder().encode(state) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decode(_ payload: String) -> DiaperSupplyState? {
        guard let data = payload.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(DiaperSupplyState.self, from: data)
    }
}

#if DEBUG
extension DiaperSupplyStore {
    func applyDemoStates(_ states: [String: DiaperSupplyState]) {
        statesByKidID = states
    }
}
#endif
