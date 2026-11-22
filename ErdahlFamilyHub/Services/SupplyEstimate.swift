import Foundation

/// Pure logic behind the diaper/wipes supply nudge: the same days-remaining,
/// low-stock, and "remind once per dip" idea as `FormulaSupply`, generalized
/// to "a logged event each worth some fixed amount" instead of "oz per
/// bottle" — a diaper change (1 diaper, `wipesPerChange` wipes) fits that
/// shape without duplicating `FormulaSupply`'s own oz math. No I/O here —
/// `DiaperSupplyStore` owns persistence, `DiaperSupplyCard`/`ReminderStore`
/// own the EventKit side, and `SupplyLowStockNotifier` owns the local
/// notification.
enum SupplyEstimate {
    static let defaultLowStockThresholdDays = 3.0
    static let defaultWipesPerChange = 3

    /// Count of `changeDates` after `baseline` and up to and including
    /// `now`, each worth `perChange` — the diaper/wipe equivalent of
    /// `FormulaSupply.totalOz`. A change logged exactly at `baseline`
    /// doesn't count, matching the "trip odometer" reset semantics
    /// `FormulaSupplyState.updatedAt` already uses.
    static func usedSince(baseline: Date, changeDates: [Date], perChange: Double, now: Date) -> Double {
        let count = changeDates.filter { $0 > baseline && $0 <= now }.count
        return Double(count) * perChange
    }

    /// Average amount used per day over the trailing `windowDays` ending at
    /// `now`, independent of when the baseline was set — the usage-rate
    /// half of the days-remaining estimate.
    static func averageDailyUse(
        changeDates: [Date],
        perChange: Double,
        now: Date,
        windowDays: Int = 7,
        calendar: Calendar = .current
    ) -> Double {
        guard windowDays > 0, let windowStart = calendar.date(byAdding: .day, value: -windowDays, to: now) else {
            return 0
        }
        let count = changeDates.filter { $0 > windowStart && $0 <= now }.count
        return Double(count) * perChange / Double(windowDays)
    }

    /// What's actually left right now: `baseline` minus `used`, never below zero.
    static func onHand(baseline: Double, used: Double) -> Double {
        max(0, baseline - used)
    }

    /// Nil when there's no usage rate to estimate from yet, rather than a
    /// misleading "infinite" supply.
    static func daysRemaining(onHand: Double, perDay: Double) -> Double? {
        guard perDay > 0 else { return nil }
        return onHand / perDay
    }

    /// Below the household's threshold. Nil days-remaining never counts as
    /// low, so a brand-new tracker doesn't open by nagging.
    static func isLow(daysRemaining: Double?, thresholdDays: Double) -> Bool {
        guard let daysRemaining else { return false }
        return daysRemaining < thresholdDays
    }

    /// Whether this is the moment to make sure a Groceries reminder exists:
    /// stock just read as low and no reminder has been queued for this dip
    /// yet. Checking for (and skipping) an already-existing reminder on the
    /// list is the caller's job, since that needs `ReminderStore`/EventKit.
    static func shouldCheckGroceryReminder(isLow: Bool, lowStockReminderAdded: Bool) -> Bool {
        isLow && !lowStockReminderAdded
    }

    /// Clears the "already reminded" flag once stock is back above
    /// threshold, so the next dip gets its own reminder — mirrors
    /// `FormulaSupply.resetLowStockFlagIfReplenished`.
    static func resetLowStockReminder(isLow: Bool, lowStockReminderAdded: Bool) -> Bool {
        guard lowStockReminderAdded, !isLow else { return lowStockReminderAdded }
        return false
    }

    /// Lets a caller treat formula's own oz-based days-remaining
    /// (`FormulaSupply.daysRemaining`) the same way as diapers/wipes,
    /// without duplicating that math here.
    static func formulaDaysRemaining(onHandOz: Double, ozPerDay: Double) -> Double? {
        FormulaSupply.daysRemaining(onHandOz: onHandOz, ozPerDay: ozPerDay)
    }
}
