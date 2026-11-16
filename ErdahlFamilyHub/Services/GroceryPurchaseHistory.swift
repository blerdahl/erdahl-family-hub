import Foundation

/// One grocery item checked off, remembered locally so repeat-purchase
/// timing survives `clearCompletedGroceries` wiping the Reminders items
/// themselves. `key` is the same `PantryName.matchKey` used to compare
/// grocery and pantry lines elsewhere.
struct GroceryPurchaseRecord: Codable, Equatable {
    var key: String
    var displayName: String
    var date: Date
}

/// Local, on-device log of completed grocery items, used only to notice
/// repeat-purchase patterns for `GrocerySuggestionEngine`. `HouseholdListStore`
/// stays the source of truth for the grocery list itself; nothing here
/// leaves the device or changes what's on that list.
enum GroceryPurchaseHistory {
    private static let defaultsKey = "groceryPurchaseHistory"
    /// Keeps the log bounded on a phone that's used for years.
    static let maxRecords = 500

    static func record(titles: [String], date: Date = Date(), defaults: UserDefaults = .standard) {
        let additions: [GroceryPurchaseRecord] = titles.compactMap { title in
            let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            let key = PantryName.matchKey(name)
            guard !key.isEmpty else { return nil }
            return GroceryPurchaseRecord(key: key, displayName: name, date: date)
        }
        guard !additions.isEmpty else { return }
        var records = load(defaults: defaults)
        records.append(contentsOf: additions)
        if records.count > maxRecords {
            records.removeFirst(records.count - maxRecords)
        }
        save(records, defaults: defaults)
    }

    static func records(defaults: UserDefaults = .standard) -> [GroceryPurchaseRecord] {
        load(defaults: defaults)
    }

    private static func load(defaults: UserDefaults) -> [GroceryPurchaseRecord] {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode([GroceryPurchaseRecord].self, from: data) else {
            return []
        }
        return decoded
    }

    private static func save(_ records: [GroceryPurchaseRecord], defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(data, forKey: defaultsKey)
    }
}

/// Pure set-reconciliation logic for noticing groceries that were completed
/// outside the app's own checkbox (Siri, the Reminders app, Apple Watch,
/// another device) so `ReminderStore` can feed them into
/// `GroceryPurchaseHistory` too, without double-counting completions that
/// `ReminderStore.setCompleted` already recorded itself. Kept separate from
/// the pantry-restock "already stocked" id set so the two features can't
/// interfere with each other.
enum GroceryPurchaseHistorySeeder {
    struct Completion: Equatable {
        var id: String
        var title: String
        var date: Date
    }

    /// Given everything currently completed and the ids already recorded
    /// into history, returns the ones that are newly completed since the
    /// last check, plus the id set to persist. Ids that are no longer
    /// completed (unchecked, then checked off again later) drop out of
    /// `recorded` so a genuine repeat purchase gets recorded again.
    static func pending(completions: [Completion], recorded: Set<String>) -> (pending: [Completion], recorded: Set<String>) {
        let completedIDs = Set(completions.map(\.id))
        var next = recorded.intersection(completedIDs)
        let pending = completions.filter { next.contains($0.id) == false }
        for item in pending {
            next.insert(item.id)
        }
        return (pending, next)
    }
}
