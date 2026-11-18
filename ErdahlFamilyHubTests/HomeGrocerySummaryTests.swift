import XCTest
@testable import ErdahlFamilyHub

final class HomeGrocerySummaryTests: XCTestCase {
    func testEmptyListIsStockedUp() {
        let summary = HomeGrocerySummary.make(from: [])
        XCTAssertEqual(summary.neededCount, 0)
        XCTAssertEqual(summary.countLabel, "All stocked up")
        XCTAssertNil(summary.previewText)
        XCTAssertEqual(summary.accessibilityLabel, "Groceries and household goods, All stocked up")
    }

    func testCompletedItemsAreIgnoredForCountAndPreview() {
        let items = [
            grocery(id: "c1", title: "Milk", isCompleted: true),
            grocery(id: "c2", title: "Bread", isCompleted: true)
        ]
        let summary = HomeGrocerySummary.make(from: items)
        XCTAssertEqual(summary.neededCount, 0)
        XCTAssertEqual(summary.countLabel, "All stocked up")
        XCTAssertNil(summary.previewText)
    }

    func testOneIncompleteItemHasSingularLabelAndNoPlusSuffix() {
        let items = [
            grocery(id: "c1", title: "Milk", isCompleted: true),
            grocery(id: "o1", title: "Eggs", isCompleted: false)
        ]
        let summary = HomeGrocerySummary.make(from: items)
        XCTAssertEqual(summary.neededCount, 1)
        XCTAssertEqual(summary.countLabel, "1 item needed")
        XCTAssertEqual(summary.previewText, "Need: Eggs")
        XCTAssertEqual(summary.accessibilityLabel, "Groceries and household goods, 1 item needed, Eggs")
    }

    func testExactlyThreeIncompleteItemsHaveNoPlusSuffix() {
        let items = [
            grocery(id: "1", title: "Eggs", isCompleted: false),
            grocery(id: "2", title: "salmon", isCompleted: false),
            grocery(id: "3", title: "butter", isCompleted: false)
        ]
        let summary = HomeGrocerySummary.make(from: items)
        XCTAssertEqual(summary.neededCount, 3)
        XCTAssertEqual(summary.countLabel, "3 items needed")
        XCTAssertEqual(summary.previewText, "Need: Eggs, salmon, butter")
    }

    func testTenIncompleteItemsPreviewFirstThreeAndRemainingCount() {
        let titles = ["Eggs", "salmon", "butter", "Dijon", "lemon", "yogurt", "spinach", "rice", "garlic", "onion"]
        let items = titles.enumerated().map { index, title in
            grocery(id: "\(index)", title: title, isCompleted: false)
        }
        let summary = HomeGrocerySummary.make(from: items)
        XCTAssertEqual(summary.neededCount, 10)
        XCTAssertEqual(summary.countLabel, "10 items needed")
        XCTAssertEqual(summary.previewText, "Need: Eggs, salmon, butter + 7 more")
        XCTAssertEqual(
            summary.accessibilityLabel,
            "Groceries and household goods, 10 items needed, Eggs, salmon, butter + 7 more"
        )
    }

    func testCompletedItemsInterleavedAreSkippedInPreview() {
        let items = [
            grocery(id: "c1", title: "Milk", isCompleted: true),
            grocery(id: "o1", title: "Eggs", isCompleted: false),
            grocery(id: "c2", title: "Bread", isCompleted: true),
            grocery(id: "o2", title: "salmon", isCompleted: false),
            grocery(id: "o3", title: "butter", isCompleted: false),
            grocery(id: "o4", title: "Dijon", isCompleted: false)
        ]
        let summary = HomeGrocerySummary.make(from: items)
        XCTAssertEqual(summary.neededCount, 4)
        XCTAssertEqual(summary.countLabel, "4 items needed")
        XCTAssertEqual(summary.previewText, "Need: Eggs, salmon, butter + 1 more")
    }

    func testBlankTitleUsesDisplayTitle() {
        let summary = HomeGrocerySummary.make(from: [
            grocery(id: "1", title: "   ", isCompleted: false)
        ])
        XCTAssertEqual(summary.neededCount, 1)
        XCTAssertEqual(summary.countLabel, "1 item needed")
        XCTAssertEqual(summary.previewText, "Need: Untitled")
    }

    func testCaseInsensitiveDedupeKeepsFirstSpelling() {
        let items = [
            grocery(id: "1", title: "Formula", isCompleted: false),
            grocery(id: "2", title: "formula", isCompleted: false),
            grocery(id: "3", title: "Butter", isCompleted: false)
        ]
        let summary = HomeGrocerySummary.make(from: items)
        XCTAssertEqual(summary.neededCount, 3)
        XCTAssertEqual(summary.previewText, "Need: Formula, Butter")
    }

    func testDedupeWithOverflowCountsRemainingUniqueNames() {
        let items = [
            grocery(id: "1", title: "Formula", isCompleted: false),
            grocery(id: "2", title: "formula", isCompleted: false),
            grocery(id: "3", title: "Butter", isCompleted: false),
            grocery(id: "4", title: "Eggs", isCompleted: false),
            grocery(id: "5", title: "Milk", isCompleted: false)
        ]
        let summary = HomeGrocerySummary.make(from: items)
        XCTAssertEqual(summary.neededCount, 5)
        XCTAssertEqual(summary.previewText, "Need: Formula, Butter, Eggs + 1 more")
    }

    func testQuantityStrippingProducesCleanPreviewNames() {
        let items = [
            grocery(id: "1", title: "0.25 cup Formula", isCompleted: false),
            grocery(id: "2", title: "2 tablespoons butter", isCompleted: false),
            grocery(id: "3", title: "4 (6 ounce) applesauce", isCompleted: false)
        ]
        let summary = HomeGrocerySummary.make(from: items)
        XCTAssertEqual(summary.neededCount, 3)
        XCTAssertEqual(summary.previewText, "Need: Formula, butter, applesauce")
    }

    func testPercentSignIsNotTreatedAsQuantity() {
        let items = [
            grocery(id: "1", title: "2% milk", isCompleted: false)
        ]
        let summary = HomeGrocerySummary.make(from: items)
        XCTAssertEqual(summary.previewText, "Need: 2% milk")
    }

    private func grocery(id: String, title: String, isCompleted: Bool) -> ReminderItem {
        ReminderItem(
            id: id,
            title: title,
            notes: "",
            isCompleted: isCompleted,
            dueDate: nil,
            dueHasTime: false,
            completionDate: isCompleted ? Date() : nil,
            createdAt: .distantPast,
            listID: ReminderBucket.groceries.appListID,
            listName: "Groceries",
            bucket: .groceries,
            hasAlarm: false,
            choreFrequency: nil,
            assignee: nil
        )
    }
}
