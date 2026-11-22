import Combine
import Foundation
import Observation

/// Formula on hand, per kid, synced through `FamilySyncStore` the same way
/// `JackSolidsStore` mirrors its own records — so a number either parent
/// sets shows up on the other phone. See `FormulaSupply` for the pure
/// days-remaining/low-stock logic this store just persists and syncs.
@MainActor
@Observable
final class FormulaSupplyStore {
    private let familySync: FamilySyncStore
    private var cancellable: AnyCancellable?

    private(set) var statesByKidID: [String: FormulaSupplyState] = [:]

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

    func state(forKidID kidID: String) -> FormulaSupplyState {
        statesByKidID[kidID] ?? .empty
    }

    func save(_ state: FormulaSupplyState, forKidID kidID: String) async {
        statesByKidID[kidID] = state
        guard let payload = Self.encode(state) else { return }
        await familySync.save(key: FamilySyncKey.formulaSupply(kidID), payload: payload)
    }

    private static func parse(_ records: [String: FamilyExtraRecord]) -> [String: FormulaSupplyState] {
        var result: [String: FormulaSupplyState] = [:]
        for (key, record) in records {
            guard let kidID = FamilySyncKey.formulaSupplyKidID(fromKey: key), let state = decode(record.payload) else { continue }
            result[kidID] = state
        }
        return result
    }

    private static func encode(_ state: FormulaSupplyState) -> String? {
        guard let data = try? JSONEncoder().encode(state) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decode(_ payload: String) -> FormulaSupplyState? {
        guard let data = payload.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(FormulaSupplyState.self, from: data)
    }
}

#if DEBUG
extension FormulaSupplyStore {
    func applyDemoStates(_ states: [String: FormulaSupplyState]) {
        statesByKidID = states
    }
}
#endif
