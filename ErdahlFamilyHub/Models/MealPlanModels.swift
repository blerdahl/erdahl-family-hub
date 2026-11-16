import Foundation

/// One planned dinner — a title plus whatever ingredients it needs, either
/// typed by hand or carried over from a `MealIdea`. `sourceName` records
/// which meal idea it came from, if any, purely for display; it has no
/// effect on matching.
struct PlannedDinner: Codable, Equatable, Sendable {
    var title: String = ""
    var ingredients: [String] = []
    var sourceName: String? = nil
}

/// One day of a `MealPlanWeek`. `dinner` is nil until a day is planned.
struct MealPlanDay: Codable, Equatable, Identifiable, Sendable {
    var date: Date
    var dinner: PlannedDinner?

    var id: TimeInterval { date.timeIntervalSinceReferenceDate }
}

/// A week's worth of planned dinners, synced through `FamilySyncStore`
/// (`MealPlanStore`) the same way `FormulaSupplyState` is — `weekStart` is
/// always the locale-aware first day of the week (`WeekCalendar.startOfWeek`
/// in `HubModels.swift`), so both phones agree on which record a given
/// week's plan lives under.
struct MealPlanWeek: Codable, Equatable, Sendable {
    var weekStart: Date
    var days: [MealPlanDay] = []
}
