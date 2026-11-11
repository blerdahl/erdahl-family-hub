import Foundation

/// Formula on hand for one kid, in prepared-oz equivalent, synced through
/// `FamilySyncStore` (`FormulaSupplyStore`) so both parents see the same
/// number. `onHandOz`/`updatedAt` are a baseline, not a live count — what's
/// actually left right now is that baseline minus whatever's been logged
/// since (`FormulaSupply.currentOnHandOz`), the same way a car's
/// "miles since fill-up" trip odometer works.
struct FormulaSupplyState: Codable, Equatable, Sendable {
    var onHandOz: Double
    /// How many prepared-oz one container makes — the optional helper
    /// behind the "+1 container" quick-add button. Nil until a parent sets
    /// it once in the editor.
    var containerYieldOz: Double?
    var updatedAt: Date
    /// Set once a low-stock Groceries reminder has been queued for the
    /// current dip below threshold, so the same dip never queues a second
    /// one. Reset by `FormulaSupply.resetLowStockFlagIfReplenished` once
    /// stock is back above threshold.
    var lowStockReminderAdded: Bool

    static let empty = FormulaSupplyState(onHandOz: 0, containerYieldOz: nil, updatedAt: .distantPast, lowStockReminderAdded: false)
}
