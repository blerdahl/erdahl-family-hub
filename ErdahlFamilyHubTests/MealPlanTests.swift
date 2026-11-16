import XCTest
@testable import ErdahlFamilyHub

final class MealPlanWeekKeyTests: XCTestCase {
    private func mondayFirstCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2 // Monday
        return calendar
    }

    func testKeyIsStableForDifferentTimesOnTheSameCalendarDay() {
        let calendar = mondayFirstCalendar()
        let morning = calendar.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 1))!
        let night = calendar.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 23))!
        XCTAssertEqual(MealPlanWeekKey.key(for: morning, calendar: calendar), MealPlanWeekKey.key(for: night, calendar: calendar))
    }

    func testKeyDiffersAcrossDifferentWeeks() {
        let calendar = mondayFirstCalendar()
        let weekOne = calendar.date(from: DateComponents(year: 2026, month: 11, day: 16))!
        let weekTwo = calendar.date(from: DateComponents(year: 2026, month: 11, day: 23))!
        XCTAssertNotEqual(MealPlanWeekKey.key(for: weekOne, calendar: calendar), MealPlanWeekKey.key(for: weekTwo, calendar: calendar))
    }
}

final class MealPlanGroceriesTests: XCTestCase {
    private func day(_ offset: Int, dinner: PlannedDinner?) -> MealPlanDay {
        MealPlanDay(date: Date(timeIntervalSince1970: Double(offset) * 86400), dinner: dinner)
    }

    func testDistinctIngredientsDedupesAcrossDinnersByMatchKey() {
        let week = MealPlanWeek(weekStart: Date(timeIntervalSince1970: 0), days: [
            day(0, dinner: PlannedDinner(title: "Pasta", ingredients: ["2 cups milk", "Eggs."])),
            day(1, dinner: PlannedDinner(title: "Omelet", ingredients: ["eggs", "Cheese"])),
            day(2, dinner: nil)
        ])

        let distinct = MealPlanGroceries.distinctIngredients(in: week)
        XCTAssertEqual(distinct, ["2 cups milk", "Eggs.", "Cheese"])
    }

    func testDistinctIngredientsDropsBlankLines() {
        let week = MealPlanWeek(weekStart: Date(timeIntervalSince1970: 0), days: [
            day(0, dinner: PlannedDinner(title: "Soup", ingredients: ["  ", "Carrots", ""]))
        ])

        XCTAssertEqual(MealPlanGroceries.distinctIngredients(in: week), ["Carrots"])
    }

    func testGroceryPlanFlagsPantryAndListCoverage() {
        let week = MealPlanWeek(weekStart: Date(timeIntervalSince1970: 0), days: [
            day(0, dinner: PlannedDinner(title: "Tacos", ingredients: ["Tortillas", "Cheese", "Salsa"]))
        ])

        let lines = MealPlanGroceries.groceryPlan(
            for: week,
            openGroceryTitles: ["Salsa"],
            pantryNames: ["Cheese"]
        )

        XCTAssertEqual(lines.count, 3)
        XCTAssertFalse(lines[0].inPantry)
        XCTAssertFalse(lines[0].alreadyOnList)
        XCTAssertTrue(lines[1].inPantry)
        XCTAssertFalse(lines[2].inPantry)
        XCTAssertTrue(lines[2].alreadyOnList)
    }

    func testGroceryPlanIsEmptyWhenNoDinnersHaveIngredients() {
        let week = MealPlanWeek(weekStart: Date(timeIntervalSince1970: 0), days: [
            day(0, dinner: PlannedDinner(title: "Takeout", ingredients: [])),
            day(1, dinner: nil)
        ])

        let lines = MealPlanGroceries.groceryPlan(for: week, openGroceryTitles: [], pantryNames: [])
        XCTAssertTrue(lines.isEmpty)
    }
}
