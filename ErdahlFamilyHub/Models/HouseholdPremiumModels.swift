import Foundation

/// Synced through `FamilySyncStore`'s `householdPremium` record (see
/// `FamilySyncKey.householdPremium`) so one adult's verified Premium
/// purchase covers every device on the same family share —
/// `EntitlementStore.observeHouseholdPremium` reads and writes this.
/// `premiumUntil` is the purchase's expiration date, or `.distantFuture`
/// for a one-time lifetime purchase. Both fields decode to `nil` — never a
/// crash — for a record written before this existed or missing a field.
struct HouseholdPremiumRecord: Codable, Equatable, Sendable {
    var premiumUntil: Date?
    var ownerName: String?

    func encode() -> String? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func decode(_ payload: String?) -> HouseholdPremiumRecord? {
        guard let payload, let data = payload.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(HouseholdPremiumRecord.self, from: data)
    }
}
