import Combine
import Foundation
import Observation

/// Who's on duty right now, synced through `FamilySyncStore`'s single
/// `onDuty` record the same way `FamilyProfileStore` mirrors its own
/// record — so one phone starting or ending a shift shows up on the
/// partner's phone too.
@MainActor
@Observable
final class OnDutyShiftStore {
    private let familySync: FamilySyncStore
    private var cancellable: AnyCancellable?

    private(set) var shift: OnDutyShift?

    init(familySync: FamilySyncStore) {
        self.familySync = familySync
        shift = Self.decode(familySync.records[FamilySyncKey.onDuty]?.payload)
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                self?.shift = Self.decode(records[FamilySyncKey.onDuty]?.payload)
            }
    }

    /// The shift in effect at `date` (now, by default), or nil while none
    /// is set, hasn't started yet, or has already ended.
    func activeShift(at date: Date = Date()) -> OnDutyShift? {
        guard let shift, shift.isActive(at: date) else { return nil }
        return shift
    }

    func start(personID: String, start: Date, end: Date) async {
        let shift = OnDutyShift(personID: personID, start: start, end: end)
        self.shift = shift
        guard let payload = Self.encode(shift) else { return }
        await familySync.save(key: FamilySyncKey.onDuty, payload: payload)
    }

    /// Ends the active shift right away by pulling its end back to now
    /// rather than erasing it (`FamilySyncStore` has no delete) — a no-op
    /// if nothing is currently active.
    func endNow() async {
        guard let current = shift, current.isActive(at: Date()) else { return }
        var ended = current
        ended.end = Date()
        shift = ended
        guard let payload = Self.encode(ended) else { return }
        await familySync.save(key: FamilySyncKey.onDuty, payload: payload)
    }

    private static func encode(_ shift: OnDutyShift) -> String? {
        guard let data = try? JSONEncoder().encode(shift) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decode(_ payload: String?) -> OnDutyShift? {
        guard let payload, let data = payload.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(OnDutyShift.self, from: data)
    }
}
