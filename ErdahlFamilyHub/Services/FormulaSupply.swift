import Foundation

/// One bottle feed's amount, already converted to prepared-oz, with
/// whatever formula-vs-breast-milk signal the source log carries.
/// BrightDoor's native feed log never captures that distinction, so a
/// bottle always carries `nil` here.
struct FormulaBottleSample: Equatable, Sendable {
    var start: Date
    var oz: Double
    var isFormula: Bool?

    init(start: Date, oz: Double, isFormula: Bool? = nil) {
        self.start = start
        self.oz = oz
        self.isFormula = isFormula
    }
}

/// Pure logic behind the Kids tab's formula supply tracker: how much is
/// left, how many days that'll last, and when to nudge the Groceries list.
/// No I/O here — `FormulaSupplyStore` owns persistence, and
/// `FormulaSupplyCard`/`ReminderStore` own the EventKit side.
enum FormulaSupply {
    static let defaultLowStockThresholdDays = 3

    /// Whether `samples` carries any formula/breast-milk signal at all —
    /// true as soon as one sample's `isFormula` is non-nil. When false,
    /// every bottle in `samples` counts toward consumption regardless of
    /// contents, since there's nothing to filter on.
    static func isFormulaSpecific(samples: [FormulaBottleSample]) -> Bool {
        samples.contains { $0.isFormula != nil }
    }

    /// Total oz among `samples` started after `start` and up to and
    /// including `end`. Only formula-tagged samples count when
    /// `formulaOnly` is true; otherwise every sample in range counts.
    static func totalOz(samples: [FormulaBottleSample], formulaOnly: Bool, from start: Date, to end: Date) -> Double {
        let inRange = samples.filter { $0.start > start && $0.start <= end }
        let counted = formulaOnly ? inRange.filter { $0.isFormula == true } : inRange
        return counted.reduce(0) { $0 + $1.oz }
    }

    /// Average oz consumed per day over the trailing `windowDays` ending at
    /// `now` (7 by default, per the days-remaining estimate).
    static func averageDailyOz(
        samples: [FormulaBottleSample],
        formulaOnly: Bool,
        now: Date,
        windowDays: Int = 7,
        calendar: Calendar = .current
    ) -> Double {
        guard windowDays > 0, let windowStart = calendar.date(byAdding: .day, value: -windowDays, to: now) else {
            return 0
        }
        let total = totalOz(samples: samples, formulaOnly: formulaOnly, from: windowStart, to: now)
        return total / Double(windowDays)
    }

    /// What's actually left right now: the last manually-set baseline minus
    /// whatever's been consumed since, never below zero.
    static func currentOnHandOz(baselineOz: Double, consumedSinceOz: Double) -> Double {
        max(0, baselineOz - consumedSinceOz)
    }

    /// Nil when there's no feeding rate to estimate from yet (no bottles in
    /// the averaging window), rather than a misleading "infinite" supply.
    static func daysRemaining(onHandOz: Double, ozPerDay: Double) -> Double? {
        guard ozPerDay > 0 else { return nil }
        return onHandOz / ozPerDay
    }

    /// Below the household's threshold. Nil days-remaining (no feeding rate
    /// to judge by yet) never counts as low, so a brand-new tracker doesn't
    /// open by nagging.
    static func isLow(daysRemaining: Double?, thresholdDays: Double) -> Bool {
        guard let daysRemaining else { return false }
        return daysRemaining < thresholdDays
    }

    /// Whether this is the moment to make sure a Groceries reminder exists:
    /// stock just read as low and no reminder has been queued for this dip
    /// yet. Checking for (and skipping) an already-existing reminder on the
    /// list is the caller's job (`FormulaSupplyCard`), since that needs
    /// `ReminderStore`/EventKit.
    static func shouldCheckGroceryReminder(isLow: Bool, lowStockReminderAdded: Bool) -> Bool {
        isLow && !lowStockReminderAdded
    }

    /// Clears the "already reminded" flag once stock is back above
    /// threshold, so the next dip gets its own reminder.
    static func resetLowStockFlagIfReplenished(_ state: FormulaSupplyState, isLow: Bool) -> FormulaSupplyState {
        guard state.lowStockReminderAdded, !isLow else { return state }
        var updated = state
        updated.lowStockReminderAdded = false
        return updated
    }

    /// Grocery title for a low-stock reminder. When the family has more
    /// than one kid, the child's name is included so two dips on two kids
    /// don't share one "Formula" line (and so one kid's existing reminder
    /// doesn't hide the other's).
    static func groceryReminderTitle(brand: String?, kidName: String?, includeKidName: Bool) -> String {
        let trimmedBrand = brand?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let base = trimmedBrand.isEmpty ? "Formula" : "\(trimmedBrand) Formula"
        let trimmedName = kidName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if includeKidName, !trimmedName.isEmpty {
            return "\(base) for \(trimmedName)"
        }
        return base
    }

    /// Whether the groceries list already has an open item that covers this
    /// kid's formula reminder. A generic "Formula" / brand-only title only
    /// matches when this reminder is also generic (one kid). A title that
    /// names a child only matches that child.
    static func hasExistingGroceryReminder(openTitles: [String], kidName: String?, includeKidName: Bool) -> Bool {
        let trimmedName = kidName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return openTitles.contains { title in
            let folded = title.lowercased()
            guard folded.contains("formula") else { return false }
            if includeKidName, !trimmedName.isEmpty {
                return folded.contains(trimmedName.lowercased())
            }
            return true
        }
    }
}
