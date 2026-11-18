import XCTest
@testable import ErdahlFamilyHub

final class GroceryTripSummaryTests: XCTestCase {
    func testEmptyList() {
        let summary = GroceryTripSummary.make(from: [])
        XCTAssertEqual(summary.remainingCount, 0)
        XCTAssertEqual(summary.checkedCount, 0)
        XCTAssertEqual(summary.totalCount, 0)
        XCTAssertEqual(summary.remainingLabel, "Nothing on the list")
        XCTAssertNil(summary.progressLabel)
        XCTAssertEqual(summary.progress, 0)
        XCTAssertTrue(summary.slices.isEmpty)
    }

    func testAllCheckedIsStockedUp() {
        let items = [
            grocery(id: "1", title: "Milk", aisle: .dairy, isCompleted: true),
            grocery(id: "2", title: "Eggs", aisle: .dairy, isCompleted: true)
        ]
        let summary = GroceryTripSummary.make(from: items)
        XCTAssertEqual(summary.remainingCount, 0)
        XCTAssertEqual(summary.checkedCount, 2)
        XCTAssertEqual(summary.totalCount, 2)
        XCTAssertEqual(summary.remainingLabel, "All stocked up")
        XCTAssertEqual(summary.progressLabel, "2 of 2 checked")
        XCTAssertEqual(summary.progress, 1)
        XCTAssertTrue(summary.slices.isEmpty)
    }

    func testRemainingCountsAndAisleSlicesIgnoreCompleted() {
        let items = [
            grocery(id: "1", title: "Milk", aisle: .dairy, isCompleted: false),
            grocery(id: "2", title: "Eggs", aisle: .dairy, isCompleted: true),
            grocery(id: "3", title: "Spinach", aisle: .produce, isCompleted: false),
            grocery(id: "4", title: "Rice", aisle: .pantry, isCompleted: false)
        ]
        let summary = GroceryTripSummary.make(from: items)
        XCTAssertEqual(summary.remainingCount, 3)
        XCTAssertEqual(summary.checkedCount, 1)
        XCTAssertEqual(summary.totalCount, 4)
        XCTAssertEqual(summary.remainingLabel, "3 items to get")
        XCTAssertEqual(summary.progressLabel, "1 of 4 checked")
        XCTAssertEqual(summary.progress, 0.25, accuracy: 0.0001)
        XCTAssertEqual(summary.slices.map(\.aisle), [.produce, .dairy, .pantry])
        XCTAssertEqual(summary.slices.map(\.count), [1, 1, 1])
        XCTAssertEqual(summary.slices.map(\.fraction), [1.0 / 3, 1.0 / 3, 1.0 / 3])
    }

    func testSingularRemainingLabel() {
        let summary = GroceryTripSummary.make(from: [
            grocery(id: "1", title: "Milk", aisle: .dairy, isCompleted: false)
        ])
        XCTAssertEqual(summary.remainingLabel, "1 item to get")
        XCTAssertEqual(summary.progressLabel, "0 of 1 checked")
        XCTAssertEqual(summary.slices.first?.count, 1)
        XCTAssertEqual(summary.slices.first?.fraction, 1)
    }

    private func grocery(id: String, title: String, aisle: GroceryAisle, isCompleted: Bool) -> ReminderItem {
        ReminderItem(
            id: id,
            title: title,
            notes: "Aisle: \(aisle.title)",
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
