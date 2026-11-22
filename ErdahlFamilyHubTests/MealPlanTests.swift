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

    /// `key(for:calendar:)` caches its `DateFormatter`, so the formatter must
    /// pick up each call's injected calendar's time zone rather than
    /// whichever time zone it happened to have from an earlier call —
    /// otherwise the same instant reads as a different calendar day than
    /// the one `calendar.startOfDay(for:)` actually resolved.
    func testKeyReflectsEachCallsInjectedTimeZoneNotAStaleCachedOne() {
        var kiritimati = Calendar(identifier: .gregorian)
        kiritimati.timeZone = TimeZone(identifier: "Pacific/Kiritimati")! // UTC+14
        var niue = Calendar(identifier: .gregorian)
        niue.timeZone = TimeZone(identifier: "Pacific/Niue")! // UTC-11
        // 2026-06-15 12:00 UTC: June 16 in Kiritimati, June 15 in Niue.
        let moment = Date(timeIntervalSince1970: 1_781_524_800)

        let kiritimatiKey = MealPlanWeekKey.key(for: moment, calendar: kiritimati)
        let kiritimatiComponents = kiritimati.dateComponents([.year, .month, .day], from: kiritimati.startOfDay(for: moment))
        let expectedKiritimatiKey = String(format: "%04d-%02d-%02d", kiritimatiComponents.year ?? 0, kiritimatiComponents.month ?? 0, kiritimatiComponents.day ?? 0)
        XCTAssertEqual(kiritimatiKey, expectedKiritimatiKey)

        // Calling with a very different time zone afterward must not leave
        // the first call's result (or a cached zone) behind.
        let niueKey = MealPlanWeekKey.key(for: moment, calendar: niue)
        XCTAssertNotEqual(kiritimatiKey, niueKey, "Kiritimati and Niue read the same instant as different calendar days")
        XCTAssertEqual(MealPlanWeekKey.key(for: moment, calendar: kiritimati), expectedKiritimatiKey, "a later call with a different zone must not stick")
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
