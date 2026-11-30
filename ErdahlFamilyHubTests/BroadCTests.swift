import XCTest
@testable import ErdahlFamilyHub

/// Broad pre-launch pass (Nov 30, 2026): Groceries, Pantry, meal planning.
final class BroadCTests: XCTestCase {
    private func chicago() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }

    private func date(_ calendar: Calendar, _ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    // MARK: - Typed grocery adds skip an item already on the list

    func testTypedGroceryMatchesAnOpenItemRegardlessOfCaseAndSpacing() {
        XCTAssertTrue(PantryName.isAlreadyListed("milk", openTitles: ["Milk"]))
        XCTAssertTrue(PantryName.isAlreadyListed("  MILK ", openTitles: ["Bread", "Milk"]))
        XCTAssertFalse(PantryName.isAlreadyListed("Oat milk", openTitles: ["Milk"]))
        XCTAssertFalse(PantryName.isAlreadyListed("Milk", openTitles: []))
        XCTAssertFalse(PantryName.isAlreadyListed("", openTitles: [""]))
    }

    func testTypedGroceryWithAQuantityMatchesTheSameItem() {
        XCTAssertTrue(PantryName.isAlreadyListed("2 eggs", openTitles: ["Eggs"]))
        XCTAssertEqual(PantryName.matchKey("Eggs"), PantryName.matchKey("2 eggs"))
    }

    // MARK: - Quantity parsing edge cases

    func testUnicodeFractionQuantity() {
        let parsed = PantryName.parse("½ cup flour")
        XCTAssertEqual(parsed.quantity, 0.5)
        XCTAssertEqual(parsed.name, "flour")
    }

    func testZeroDenominatorNeverCrashesOrDividesByZero() {
        XCTAssertNil(PantryQuantityText.parse("2/0"))
        let parsed = PantryName.parse("1/0 cup flour")
        XCTAssertFalse(parsed.name.isEmpty)
        if let quantity = parsed.quantity { XCTAssertTrue(quantity.isFinite) }
    }

    func testEmptyAndWhitespaceOnlyNamesParseToEmpty() {
        XCTAssertEqual(PantryName.parse("").name, "")
        XCTAssertEqual(PantryName.parse("   \n ").name, "")
        XCTAssertEqual(PantryName.matchKey("   "), "")
    }

    // MARK: - Use-by status follows the calendar day

    func testUseByFlipsToExpiredRightAfterMidnight() {
        let calendar = chicago()
        let useBy = date(calendar, 2026, 11, 30, 23, 59)
        XCTAssertEqual(UseByStatus.evaluate(useBy, now: date(calendar, 2026, 11, 30, 23, 58), calendar: calendar), .soon)
        XCTAssertEqual(UseByStatus.evaluate(useBy, now: date(calendar, 2026, 12, 1, 0, 1), calendar: calendar), .expired)
    }

    func testUseBySoonWindowIsTwoCalendarDaysAcrossSpringForward() {
        let calendar = chicago()
        let now = date(calendar, 2026, 3, 7, 21)
        XCTAssertEqual(UseByStatus.evaluate(date(calendar, 2026, 3, 9, 8), now: now, calendar: calendar), .soon)
        XCTAssertEqual(UseByStatus.evaluate(date(calendar, 2026, 3, 10, 0, 30), now: now, calendar: calendar), .ok)
    }

    // MARK: - Aisles

    func testEggplantIsProduceNotEggs() {
        XCTAssertEqual(AisleClassifier.classify("eggplant"), .produce)
    }
}
