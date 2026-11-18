import Foundation

/// Pure helpers behind the Grocery Trip detail sheet (store route, meals,
/// essentials, pantry restock ideas, and week-over-week trip history).
/// Value in, value out — no store access — so the view gathers inputs on the
/// main actor and tests can call these directly.
enum GroceryTripDetail {
    // MARK: Store route

    /// A typical walk through the store. `GroceryAisle.allCases` keeps its
    /// own order for the main list; the trip view follows this one.
    static let routeOrder: [GroceryAisle] = [
        .produce, .bakery, .meat, .dairy, .pantry, .frozen, .beverages, .baby, .household, .other
    ]

    struct RouteGroup: Identifiable, Equatable {
        var aisle: GroceryAisle
        /// Open items first, then checked ones.
        var items: [ReminderItem]
        var checkedCount: Int
        var totalCount: Int
        var id: String { aisle.id }
        var remainingCount: Int { totalCount - checkedCount }
        var progress: Double {
            totalCount == 0 ? 0 : Double(checkedCount) / Double(totalCount)
        }
        var isDone: Bool { totalCount > 0 && checkedCount == totalCount }
    }

    static func routeGroups(items: [ReminderItem]) -> [RouteGroup] {
        let grouped = Dictionary(grouping: items, by: \.aisle)
        return routeOrder.compactMap { aisle in
            guard let aisleItems = grouped[aisle], !aisleItems.isEmpty else { return nil }
            let open = aisleItems.filter { !$0.isCompleted }
            let checked = aisleItems.filter(\.isCompleted)
            return RouteGroup(
                aisle: aisle,
                items: open + checked,
                checkedCount: checked.count,
                totalCount: aisleItems.count
            )
        }
    }

    // MARK: Meals

    struct MealGroup: Identifiable, Equatable {
        /// `nil` for items with no `For:` recipe line ("Other items").
        var meal: String?
        var items: [ReminderItem]
        var id: String { meal ?? "__other__" }
    }

    /// The recipe name from a `For: <recipe>` line written by
    /// `RecipeImportSheet`, if any.
    static func mealName(in notes: String) -> String? {
        for rawLine in notes.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.lowercased().hasPrefix("for:") else { continue }
            let name = line.dropFirst(4).trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { return name }
        }
        return nil
    }

    /// Open items grouped by recipe, in first-seen order, with items that
    /// have no recipe last under a `nil` meal.
    static func mealGroups(items: [ReminderItem]) -> [MealGroup] {
        var order: [String] = []
        var byKey: [String: (name: String, items: [ReminderItem])] = [:]
        var other: [ReminderItem] = []
        for item in items where !item.isCompleted {
            guard let name = mealName(in: item.notes) else {
                other.append(item)
                continue
            }
            let key = name.lowercased()
            if byKey[key] == nil {
                order.append(key)
                byKey[key] = (name, [])
            }
            byKey[key]?.items.append(item)
        }
        var groups: [MealGroup] = order.compactMap { key in
            guard let entry = byKey[key] else { return nil }
            return MealGroup(meal: entry.name, items: entry.items)
        }
        if !other.isEmpty {
            groups.append(MealGroup(meal: nil, items: other))
        }
        return groups
    }

    // MARK: Essentials

    struct Essentials: Equatable {
        var baby: [ReminderItem]
        var household: [ReminderItem]
        var isEmpty: Bool { baby.isEmpty && household.isEmpty }
    }

    static func essentials(items: [ReminderItem]) -> Essentials {
        let open = items.filter { !$0.isCompleted }
        return Essentials(
            baby: open.filter { $0.aisle == .baby },
            household: open.filter { $0.aisle == .household }
        )
    }

    // MARK: Pantry restock ideas

    struct LowStockSuggestion: Identifiable, Equatable {
        enum Reason: String, Equatable {
            case expired = "Expired"
            case useSoon = "Use soon"
            case low = "Running low"
        }
        var id: String
        var title: String
        var reason: Reason
    }

    /// Open pantry items flagged low or near/past their use-by date that
    /// aren't already on the open grocery list (matched with
    /// `PantryName.matchKey`, so "2 cups Milk" matches "milk").
    static func lowStockSuggestions(
        pantry: [ReminderItem],
        groceries: [ReminderItem],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [LowStockSuggestion] {
        let listed = Set(groceries.filter { !$0.isCompleted }.map { key(for: $0.displayTitle) })
        var seen = Set<String>()
        var results: [LowStockSuggestion] = []
        for item in pantry where !item.isCompleted {
            let reason: LowStockSuggestion.Reason?
            switch item.dueDate.map({ UseByStatus.evaluate($0, now: now, calendar: calendar) }) {
            case .expired?: reason = .expired
            case .soon?: reason = .useSoon
            default: reason = PantryTag.isLow(in: item.notes) ? .low : nil
            }
            guard let reason else { continue }
            let itemKey = key(for: item.displayTitle)
            guard !itemKey.isEmpty, !listed.contains(itemKey), !seen.contains(itemKey) else { continue }
            seen.insert(itemKey)
            results.append(LowStockSuggestion(id: item.id, title: item.displayTitle, reason: reason))
        }
        return results
    }

    static func key(for title: String) -> String {
        let matched = PantryName.matchKey(title)
        if !matched.isEmpty { return matched }
        return title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    // MARK: Trip history

    struct WeekBucket: Identifiable, Equatable {
        var start: Date
        var count: Int
        var id: Date { start }
    }

    /// Purchase counts per calendar week, oldest first, ending with the
    /// week containing `now`.
    static func weeklyHistory(
        dates: [Date],
        now: Date = Date(),
        calendar: Calendar = .current,
        weeks: Int = 6
    ) -> [WeekBucket] {
        guard weeks > 0,
              let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        let starts: [Date] = (0..<weeks).reversed().compactMap { offset in
            calendar.date(byAdding: .weekOfYear, value: -offset, to: thisWeek)
        }
        var counts = [Date: Int]()
        for date in dates {
            guard date <= now, let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start else { continue }
            counts[start, default: 0] += 1
        }
        return starts.map { WeekBucket(start: $0, count: counts[$0] ?? 0) }
    }

    struct MostBought: Identifiable, Equatable {
        var key: String
        var name: String
        var count: Int
        var id: String { key }
    }

    /// Most frequently bought items, highest count first, ties by name.
    static func mostBought(records: [GroceryPurchaseRecord], since: Date? = nil, limit: Int = 5) -> [MostBought] {
        var counts: [String: Int] = [:]
        var names: [String: String] = [:]
        for record in records {
            if let since, record.date < since { continue }
            let recordKey = record.key.isEmpty ? key(for: record.displayName) : record.key
            guard !recordKey.isEmpty else { continue }
            counts[recordKey, default: 0] += 1
            // Most recent spelling wins for display.
            names[recordKey] = record.displayName
        }
        let sorted = counts.map { MostBought(key: $0.key, name: names[$0.key] ?? $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        return Array(sorted.prefix(max(limit, 0)))
    }

    /// "+3 vs last week" style caption, or nil when there's nothing to compare.
    static func weekDeltaCaption(thisWeek: Int, lastWeek: Int) -> String? {
        guard thisWeek > 0 || lastWeek > 0 else { return nil }
        let delta = thisWeek - lastWeek
        if delta == 0 { return "Same as last week" }
        let noun = abs(delta) == 1 ? "item" : "items"
        return delta > 0 ? "\(delta) more \(noun) than last week" : "\(abs(delta)) fewer \(noun) than last week"
    }
}
