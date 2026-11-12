import Foundation

/// Folds Huckleberry-imported events into BrightDoor's native log without
/// duplicating an event that already exists in both places — once when the
/// same record syncs to both (shared id), and once when the same feed,
/// sleep, or diaper gets logged by hand in both apps within a couple of
/// minutes of each other.
enum JackEventMerge {
    static let duplicateWindow: TimeInterval = 120

    /// `huckleberry` entries that don't match a `native` entry are kept
    /// alongside every `native` entry; a matching Huckleberry entry is
    /// dropped in favor of the native one.
    static func merge<Event: Identifiable>(
        huckleberry: [Event],
        native: [Event],
        start: (Event) -> Date,
        sameKind: (Event, Event) -> Bool
    ) -> [Event] {
        let imported = huckleberry.filter { candidate in
            !native.contains { existing in
                existing.id == candidate.id
                    || (sameKind(existing, candidate)
                        && abs(start(existing).timeIntervalSince(start(candidate))) <= duplicateWindow)
            }
        }
        return imported + native
    }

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
            return a.diaper?.kind == b.diaper?.kind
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
}
