import Foundation

/// Collapses native log entries that two caregivers' phones both logged for
/// the same real-world event.
enum JackEventMerge {
    static let duplicateWindow: TimeInterval = 120

    /// Bottle amounts within this many mL of each other count as "the same
    /// amount" for cross-device dedup — small enough that two parents
    /// independently rounding the same feed to the nearest whole unit still
    /// match, not so large that two genuinely different feeds collapse.
    private static let bottleAmountToleranceML: Double = 15

    /// Collapses native log entries that two parents logged independently
    /// on their own phones for the same real-world event — same kid, same
    /// kind of event, matching details, started within `duplicateWindow` of
    /// each other, but attributed to a different person (`loggedBy`) than
    /// an entry already kept. Conservative by design: only entries with a
    /// known, *different* `loggedBy` are ever folded together, so a missing
    /// attribution (nil, e.g. no on-duty shift was active) never causes a
    /// drop. Display-only — this never deletes a `FamilySyncStore` record,
    /// it just hides the extra entry wherever merged native events are read
    /// for display (dashboards, charts, insights, widgets).
    static func dedupedAcrossDevices(_ entries: [NativeLogEntry]) -> [NativeLogEntry] {
        var kept: [NativeLogEntry] = []
        kept.reserveCapacity(entries.count)
        for entry in entries.sorted(by: { $0.start < $1.start }) {
            // `kept` is in ascending start order, so only its tail can be
            // inside the duplicate window. Walking back from the end and
            // stopping at the first entry outside the window keeps this
            // linear instead of rescanning a kid's whole history for every
            // entry (8801 ran this O(n²) on every render).
            var isDuplicate = false
            var index = kept.count - 1
            while index >= 0 {
                let existing = kept[index]
                if entry.start.timeIntervalSince(existing.start) > duplicateWindow {
                    break
                }
                if existing.kidID == entry.kidID
                    && existing.kind == entry.kind
                    && existing.id != entry.id
                    && loggedByDiffers(existing, entry)
                    && sameNativeDetails(existing, entry) {
                    isDuplicate = true
                    // For diapers, keep whichever of the two has more
                    // filled-in optional details — a one-tap quick log from
                    // one phone shouldn't win over a detailed log of the
                    // same change from the other. Tied (including the
                    // all-nil case both quick logs hit), keep the earlier
                    // one already in `kept`, as before.
                    if entry.kind == .diaper, diaperDetailScore(entry.diaper) > diaperDetailScore(existing.diaper) {
                        // `entry` is the latest start seen so far: move it to
                        // the tail so `kept` stays in start order for the
                        // early-exit scan above.
                        kept.remove(at: index)
                        kept.append(entry)
                    }
                    break
                }
                index -= 1
            }
            if !isDuplicate {
                kept.append(entry)
            }
        }
        return kept
    }

    private static func loggedByDiffers(_ a: NativeLogEntry, _ b: NativeLogEntry) -> Bool {
        guard let aBy = a.loggedBy, let bBy = b.loggedBy else { return false }
        return aBy != bBy
    }

    private static func sameNativeDetails(_ a: NativeLogEntry, _ b: NativeLogEntry) -> Bool {
        switch (a.kind, b.kind) {
        case (.diaper, .diaper):
            guard let aDiaper = a.diaper, let bDiaper = b.diaper, aDiaper.kind == bDiaper.kind else { return false }
            return diaperDetailsCompatible(aDiaper, bDiaper)
        case (.sleep, .sleep):
            return true
        case (.feed, .feed):
            guard let aFeed = a.feed, let bFeed = b.feed, aFeed.feedKind == bFeed.feedKind else { return false }
            guard aFeed.feedKind == .bottle else { return true }
            guard let aAmount = aFeed.bottleAmount, let aUnit = aFeed.bottleUnit,
                  let bAmount = bFeed.bottleAmount, let bUnit = bFeed.bottleUnit else {
                return aFeed.bottleAmount == nil && bFeed.bottleAmount == nil
            }
            let aML = VolumeUnit.ml.amount(aAmount, convertedFrom: aUnit)
            let bML = VolumeUnit.ml.amount(bAmount, convertedFrom: bUnit)
            return abs(aML - bML) <= bottleAmountToleranceML
        default:
            return false
        }
    }

    /// Two diaper logs of the same kind are compatible — and so can still
    /// collapse as one cross-device duplicate — as long as no optional
    /// detail they both set disagrees. A detail set on only one side (nil
    /// on the other, e.g. a plain quick log alongside a detailed log of the
    /// same change) is compatible; two different non-nil values for the
    /// same detail (e.g. different stool colors) are not.
    private static func diaperDetailsCompatible(_ a: NativeDiaperFields, _ b: NativeDiaperFields) -> Bool {
        fieldsCompatible(a.stoolColor, b.stoolColor)
            && fieldsCompatible(a.consistency, b.consistency)
            && fieldsCompatible(a.wetAmount, b.wetAmount)
            && fieldsCompatible(a.dirtyAmount, b.dirtyAmount)
            && fieldsCompatible(a.hasRash, b.hasRash)
            && fieldsCompatible(a.note, b.note)
    }

    private static func fieldsCompatible<T: Equatable>(_ a: T?, _ b: T?) -> Bool {
        guard let a, let b else { return true }
        return a == b
    }

    /// How many optional diaper details are filled in — used to pick which
    /// of two colliding cross-device diaper logs to keep.
    private static func diaperDetailScore(_ fields: NativeDiaperFields?) -> Int {
        guard let fields else { return 0 }
        var score = 0
        if fields.stoolColor != nil { score += 1 }
        if fields.consistency != nil { score += 1 }
        if fields.wetAmount != nil { score += 1 }
        if fields.dirtyAmount != nil { score += 1 }
        if fields.hasRash != nil { score += 1 }
        if let note = fields.note, !note.isEmpty { score += 1 }
        return score
    }
}
