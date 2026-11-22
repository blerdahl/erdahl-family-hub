import Foundation

/// Diapers and wipes on hand for one kid, synced through `FamilySyncStore`
/// (`DiaperSupplyStore`) the same "trip odometer" way `FormulaSupplyState`
/// tracks formula: `diaperPacks`/`wipePacks` (times their per-pack counts)
/// are a baseline set whenever a parent edits them, not a live count —
/// what's actually left right now is that baseline minus logged diaper
/// changes since (`SupplyEstimate.onHand`).
struct DiaperSupplyState: Codable, Equatable, Sendable {
    var diaperPacks: Int
    var diapersPerPack: Int
    var wipePacks: Int
    var wipesPerPack: Int
    /// How many wipes one diaper change typically uses — adjustable in the
    /// same editor as the pack counts; defaults to
    /// `SupplyEstimate.defaultWipesPerChange`.
    var wipesPerChange: Int
    var updatedAt: Date
    /// Same "already reminded for this dip" idea as
    /// `FormulaSupplyState.lowStockReminderAdded`, tracked separately for
    /// diapers and wipes since one can run low without the other.
    var diaperLowStockReminderAdded: Bool
    var wipeLowStockReminderAdded: Bool

    static let empty = DiaperSupplyState(
        diaperPacks: 0,
        diapersPerPack: 0,
        wipePacks: 0,
        wipesPerPack: 0,
        wipesPerChange: SupplyEstimate.defaultWipesPerChange,
        updatedAt: .distantPast,
        diaperLowStockReminderAdded: false,
        wipeLowStockReminderAdded: false
    )

    var diaperBaselineCount: Double { Double(diaperPacks * diapersPerPack) }
    var wipeBaselineCount: Double { Double(wipePacks * wipesPerPack) }

    /// Never judge (or auto-add to Groceries) until a parent has actually
    /// entered a count for this item — mirrors `FormulaSupplyCard`'s own
    /// `isConfigured` guard for formula.
    var isDiaperConfigured: Bool { updatedAt > .distantPast && diapersPerPack > 0 }
    var isWipeConfigured: Bool { updatedAt > .distantPast && wipesPerPack > 0 }
}
