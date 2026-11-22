import Foundation

/// Stable sync key for one week's dinner plan — the week's start date
/// (locale-aware first weekday, see `WeekCalendar.startOfWeek` in
/// `HubModels.swift`, which the Schedule week view already uses), formatted
/// so re-deriving it from "now" on either phone always lands on the same
/// `FamilySyncStore` record.
enum MealPlanWeekKey {
    static func key(for weekStart: Date, calendar: Calendar = .current) -> String {
        formatter.timeZone = calendar.timeZone
        return formatter.string(from: calendar.startOfDay(for: weekStart))
    }

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()
}

/// Turns a week's planned dinners into a grocery confirm list — what's
/// missing, and what's already covered by the pantry or the list.
enum MealPlanGroceries {
    /// Every distinct ingredient named by the week's planned dinners, in the
    /// order each first appears. Blank lines are dropped; ones that differ
    /// only by quantity, case, or spacing collapse to the first one seen
    /// (`PantryName.matchKey`, the same key `GroceryIntake` matches with) —
    /// so two dinners both calling for "eggs" don't produce two confirm rows.
    static func distinctIngredients(in week: MealPlanWeek) -> [String] {
        var seenKeys = Set<String>()
        var result: [String] = []
        for day in week.days {
            guard let dinner = day.dinner else { continue }
            for ingredient in dinner.ingredients {
                let title = ingredient.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { continue }
                let key = PantryName.matchKey(title)
                guard !key.isEmpty, !seenKeys.contains(key) else { continue }
                seenKeys.insert(key)
                result.append(title)
            }
        }
        return result
    }

    /// The "Add missing ingredients" confirm list: one line per distinct
    /// planned ingredient, flagged with whether it's already covered by the
    /// pantry or already on the grocery list. Reuses `GroceryIntake.plan`,
    /// the same matching `RecipeImportSheet` uses for a single recipe.
    static func groceryPlan(
        for week: MealPlanWeek,
        openGroceryTitles: [String],
        pantryNames: [String]
    ) -> [GroceryIntakeLine] {
        let additions = distinctIngredients(in: week).map { GroceryAddition(title: $0, notes: "") }
        return GroceryIntake.plan(additions: additions, openGroceryTitles: openGroceryTitles, pantryNames: pantryNames)
    }
}
