import XCTest
@testable import ErdahlFamilyHub

final class GroceryPurchaseHistoryTests: XCTestCase {
    func testRecordsRoundTripAndIgnoreBlankTitles() {
        let suite = "GroceryPurchaseHistoryTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)
        XCTAssertNotNil(defaults)
        defaults?.removePersistentDomain(forName: suite)
        defer { defaults?.removePersistentDomain(forName: suite) }
        guard let defaults else { return }

        let day1 = Date(timeIntervalSince1970: 1_000_000)
        GroceryPurchaseHistory.record(titles: ["Milk", "  ", "Eggs."], date: day1, defaults: defaults)
        let records = GroceryPurchaseHistory.records(defaults: defaults)
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records[0].displayName, "Milk")
        XCTAssertEqual(records[0].key, PantryName.matchKey("milk"))
        XCTAssertEqual(records[1].displayName, "Eggs.")
    }

    func testOldestRecordsAreTrimmedPastTheCap() {
        let suite = "GroceryPurchaseHistoryTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)
        defaults?.removePersistentDomain(forName: suite)
        defer { defaults?.removePersistentDomain(forName: suite) }
        guard let defaults else { return }

        for day in 0..<(GroceryPurchaseHistory.maxRecords + 10) {
            GroceryPurchaseHistory.record(titles: ["Item \(day)"], date: Date(timeIntervalSince1970: Double(day)), defaults: defaults)
        }
        let records = GroceryPurchaseHistory.records(defaults: defaults)
        XCTAssertEqual(records.count, GroceryPurchaseHistory.maxRecords)
        XCTAssertEqual(records.first?.displayName, "Item 10")
    }
}

final class GrocerySuggestionEngineTests: XCTestCase {
    private let dayInterval: TimeInterval = 86400

    func testRunningLowPantryItemIsSuggestedUnlessAlreadyOnTheList() {
        let suggestions = GrocerySuggestionEngine.suggestions(
            history: [],
            openGroceryTitles: ["Bread"],
            pantryNames: ["Milk", "Bread"],
            lowPantryNames: ["Milk", "Bread"]
        )
        XCTAssertEqual(suggestions.count, 1)
        XCTAssertEqual(suggestions[0].displayName, "Milk")
        XCTAssertEqual(suggestions[0].reason, "Running low")
    }

    func testRebuyPatternSurfacesOnceDueButNotBeforehand() {
        let now = Date(timeIntervalSince1970: 100 * 86400)
        // Bought every ~7 days; last purchase was 7 days ago, so it's due now.
        let dueHistory = [
            GroceryPurchaseRecord(key: "milk", displayName: "Milk", date: now.addingTimeInterval(-14 * dayInterval)),
            GroceryPurchaseRecord(key: "milk", displayName: "Milk", date: now.addingTimeInterval(-7 * dayInterval))
        ]
        let due = GrocerySuggestionEngine.suggestions(
            history: dueHistory,
            openGroceryTitles: [],
            pantryNames: [],
            lowPantryNames: [],
            now: now
        )
        XCTAssertEqual(due.count, 1)
        XCTAssertEqual(due[0].displayName, "Milk")
        XCTAssertTrue(due[0].reason.contains("rebuy"))

        // Only 2 days since the last buy out of a 7-day pattern: not due yet.
        let notDueHistory = [
            GroceryPurchaseRecord(key: "milk", displayName: "Milk", date: now.addingTimeInterval(-9 * dayInterval)),
            GroceryPurchaseRecord(key: "milk", displayName: "Milk", date: now.addingTimeInterval(-2 * dayInterval))
        ]
        let notDue = GrocerySuggestionEngine.suggestions(
            history: notDueHistory,
            openGroceryTitles: [],
            pantryNames: [],
            lowPantryNames: [],
            now: now
        )
        XCTAssertTrue(notDue.isEmpty)
    }

    func testASingleHistoricalPurchaseIsNotEnoughToEstimateAPattern() {
        let now = Date(timeIntervalSince1970: 100 * 86400)
        let history = [GroceryPurchaseRecord(key: "milk", displayName: "Milk", date: now.addingTimeInterval(-30 * dayInterval))]
        let suggestions = GrocerySuggestionEngine.suggestions(
            history: history,
            openGroceryTitles: [],
            pantryNames: [],
            lowPantryNames: [],
            now: now
        )
        XCTAssertTrue(suggestions.isEmpty)
    }

    func testADueItemAlreadyWellStockedInThePantryIsSkipped() {
        let now = Date(timeIntervalSince1970: 100 * 86400)
        let history = [
            GroceryPurchaseRecord(key: "milk", displayName: "Milk", date: now.addingTimeInterval(-14 * dayInterval)),
            GroceryPurchaseRecord(key: "milk", displayName: "Milk", date: now.addingTimeInterval(-7 * dayInterval))
        ]
        let suggestions = GrocerySuggestionEngine.suggestions(
            history: history,
            openGroceryTitles: [],
            pantryNames: ["Milk"],
            lowPantryNames: [],
            now: now
        )
        XCTAssertTrue(suggestions.isEmpty)
    }

    func testLimitCapsTheTotalSuggestions() {
        let suggestions = GrocerySuggestionEngine.suggestions(
            history: [],
            openGroceryTitles: [],
            pantryNames: [],
            lowPantryNames: ["Milk", "Eggs", "Bread", "Butter"],
            limit: 2
        )
        XCTAssertEqual(suggestions.count, 2)
    }
}
