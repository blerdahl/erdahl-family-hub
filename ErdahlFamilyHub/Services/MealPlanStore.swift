import Combine
import Foundation
import Observation

/// This week's dinner plan, synced through `FamilySyncStore` the same way
/// `FormulaSupplyStore` mirrors its own per-kid records — one record per
/// week (keyed by `MealPlanWeekKey.key`), so a plan either parent edits
/// shows up on the other phone.
@MainActor
@Observable
final class MealPlanStore {
    private let familySync: FamilySyncStore
    private var cancellable: AnyCancellable?

    private(set) var weeksByKey: [String: MealPlanWeek] = [:]

    init(familySync: FamilySyncStore) {
        self.familySync = familySync
        weeksByKey = Self.parse(familySync.records)
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                #if DEBUG
                if DemoSeed.isActive { return }
                #endif
                self?.weeksByKey = Self.parse(records)
            }
    }

    /// The week containing `date` (this week, by default) — a blank day for
    /// every date that has no stored dinner yet. Uses `WeekCalendar`
    /// (`HubModels.swift`), the same locale-aware week start the Schedule
    /// tab's own week view already uses.
    func week(containing date: Date = Date(), calendar: Calendar = .current) -> MealPlanWeek {
        let weekStart = WeekCalendar.startOfWeek(containing: date, calendar: calendar)
        let key = MealPlanWeekKey.key(for: weekStart, calendar: calendar)
        if let stored = weeksByKey[key] {
            return stored
        }
        let days = WeekCalendar.days(containing: weekStart, calendar: calendar).map { MealPlanDay(date: $0, dinner: nil) }
        return MealPlanWeek(weekStart: weekStart, days: days)
    }

    func save(_ week: MealPlanWeek) async {
        let key = MealPlanWeekKey.key(for: week.weekStart)
        weeksByKey[key] = week
        guard let payload = Self.encode(week) else { return }
        await familySync.save(key: FamilySyncKey.mealPlan(key), payload: payload)
    }

    private static func parse(_ records: [String: FamilyExtraRecord]) -> [String: MealPlanWeek] {
        var result: [String: MealPlanWeek] = [:]
        for (key, record) in records {
            guard let weekKey = FamilySyncKey.mealPlanWeekKey(fromKey: key), let week = decode(record.payload) else { continue }
            result[weekKey] = week
        }
        return result
    }

    private static func encode(_ week: MealPlanWeek) -> String? {
        guard let data = try? JSONEncoder().encode(week) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decode(_ payload: String) -> MealPlanWeek? {
        guard let data = payload.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(MealPlanWeek.self, from: data)
    }
}

#if DEBUG
extension MealPlanStore {
    func applyDemoWeeks(_ weeks: [String: MealPlanWeek]) {
        weeksByKey = weeks
    }
}
#endif
