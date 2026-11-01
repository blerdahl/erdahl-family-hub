import Combine
import Foundation
import Observation

/// Tracks which of the Kids tab's section tiles a parent manually pinned to
/// the top, synced through `FamilySyncStore` so a pin set on one phone
/// shows the same way on the other.
///
/// Each pin is its own `FamilySyncStore` record, keyed by the section's
/// kind, the same pattern `JackSolidsStore`'s "unlocked" flag uses.
///
/// `FamilySyncStore` predates this app's move to the `@Observable` macro and
/// is still a plain `ObservableObject`, so SwiftUI's `@Environment(Type.self)`
/// can't fetch it directly. This store mirrors `familySync.records` into its
/// own `@Observable` property so views can read both pins and per-section
/// activity (`latestUpdate`) through one environment object.
@MainActor
@Observable
final class JackSectionOrderStore {
    private let familySync: FamilySyncStore
    private var cancellable: AnyCancellable?

    private(set) var pinned: Set<JackSectionKind> = []
    private(set) var records: [String: FamilyExtraRecord] = [:]

    init(familySync: FamilySyncStore) {
        self.familySync = familySync
        records = familySync.records
        pinned = Self.parsePinned(from: records)
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                self?.records = records
                self?.pinned = Self.parsePinned(from: records)
            }
    }

    func fetchAll() async {
        await familySync.fetchAll()
    }

    func isPinned(_ kind: JackSectionKind) -> Bool {
        pinned.contains(kind)
    }

    func togglePin(_ kind: JackSectionKind) async {
        let payload = isPinned(kind) ? "false" : "true"
        await familySync.save(key: FamilySyncKey.sectionPin(kind.rawValue), payload: payload)
    }

    /// The most recent update among this store's cached records whose key
    /// starts with `keyPrefix`, e.g. `"growth:"` or `"tooth:"`.
    func latestUpdate(keyPrefix: String) -> Date? {
        records.latestUpdate(keyPrefix: keyPrefix)
    }

    private static func parsePinned(from records: [String: FamilyExtraRecord]) -> Set<JackSectionKind> {
        var result: Set<JackSectionKind> = []
        for kind in JackSectionKind.allCases where records[FamilySyncKey.sectionPin(kind.rawValue)]?.payload == "true" {
            result.insert(kind)
        }
        return result
    }
}
