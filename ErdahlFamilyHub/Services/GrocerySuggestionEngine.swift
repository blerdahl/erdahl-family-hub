import Foundation

/// One smart suggestion for the Groceries list: either a pantry item marked
/// running low, or something bought regularly that looks about due again.
struct GrocerySuggestion: Identifiable, Equatable {
    var id: String { key }
    var key: String
    var displayName: String
    var reason: String
}

/// Suggests what to add to the Groceries list from two on-device signals:
/// pantry items marked low, and repeat-purchase timing from
/// `GroceryPurchaseHistory`. `HouseholdListStore` stays the source of truth
/// for the list — this only decides what to offer; adding still goes
/// through the normal `ReminderStore` methods.
enum GrocerySuggestionEngine {
    /// A key needs at least this many purchases to estimate a rebuy interval.
    static let minimumPurchasesForPattern = 2
    /// How far through the usual gap since the last buy today needs to be
    /// before it's suggested again, so one early rebuy doesn't make every
    /// later day "due."
    static let dueFraction = 0.7
    /// Caps how long a rebuy pattern can make someone wait, even when the
    /// observed gap between purchases is large, so an infrequently-bought
    /// item still surfaces in a reasonable time instead of scaling the wait
    /// purely off that gap.
    static let maxWaitDays: Double = 21

    static func suggestions(
        history: [GroceryPurchaseRecord],
        openGroceryTitles: [String],
        pantryNames: [String],
        lowPantryNames: [String],
        now: Date = Date(),
        limit: Int = 6
    ) -> [GrocerySuggestion] {
        let openKeys = Set(openGroceryTitles.compactMap(key(for:)))
        let pantryKeys = Set(pantryNames.compactMap(key(for:)))

        var suggestions: [GrocerySuggestion] = []
        var seen = Set<String>()

        for name in lowPantryNames {
            guard suggestions.count < limit else { break }
            guard let itemKey = key(for: name), !openKeys.contains(itemKey), !seen.contains(itemKey) else { continue }
            seen.insert(itemKey)
            suggestions.append(GrocerySuggestion(key: itemKey, displayName: name, reason: "Running low"))
        }

        for pattern in rebuyPatterns(history: history, now: now) {
            guard suggestions.count < limit else { break }
            guard !openKeys.contains(pattern.key), !seen.contains(pattern.key) else { continue }
            // A pantry item that isn't low is already stocked, even if it's "due."
            if pantryKeys.contains(pattern.key) { continue }
            seen.insert(pattern.key)
            suggestions.append(GrocerySuggestion(key: pattern.key, displayName: pattern.displayName, reason: pattern.reason))
        }

        return suggestions
    }

    struct RebuyPattern: Equatable {
        var key: String
        var displayName: String
        var reason: String
        var daysOverdue: Double
    }

    /// One pattern per item key, most-overdue first. Needs at least
    /// `minimumPurchasesForPattern` purchases to estimate a gap, and only
    /// surfaces once today is at least `dueFraction` of the way through the
    /// average gap since the last buy.
    static func rebuyPatterns(history: [GroceryPurchaseRecord], now: Date = Date()) -> [RebuyPattern] {
        let grouped = Dictionary(grouping: history, by: \.key)
        var patterns: [RebuyPattern] = []
        for (key, records) in grouped {
            let sorted = records.sorted { $0.date < $1.date }
            guard sorted.count >= minimumPurchasesForPattern, let last = sorted.last else { continue }
            let gaps = zip(sorted, sorted.dropFirst()).map { $1.date.timeIntervalSince($0.date) }
            guard !gaps.isEmpty else { continue }
            let averageGap = gaps.reduce(0, +) / Double(gaps.count)
            guard averageGap > 0 else { continue }
            let wait = min(averageGap * dueFraction, maxWaitDays * 86400)
            let sinceLast = now.timeIntervalSince(last.date)
            guard sinceLast >= wait else { continue }
            let everyDays = max(1, Int((averageGap / 86400).rounded()))
            patterns.append(
                RebuyPattern(
                    key: key,
                    displayName: last.displayName,
                    reason: "You usually rebuy every ~\(everyDays) day\(everyDays == 1 ? "" : "s")",
                    daysOverdue: (sinceLast - averageGap) / 86400
                )
            )
        }
        return patterns.sorted { $0.daysOverdue > $1.daysOverdue }
    }

    private static func key(for title: String) -> String? {
        let key = PantryName.matchKey(title)
        return key.isEmpty ? nil : key
    }
}
