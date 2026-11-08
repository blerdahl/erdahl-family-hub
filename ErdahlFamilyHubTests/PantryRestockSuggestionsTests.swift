import XCTest
@testable import ErdahlFamilyHub

final class PantryRestockBookTests: XCTestCase {
    private let now = Date()

    func testCandidatesSkipsItemsThatAreNeitherLowNorExpiring() {
        let items = [
            pantryItem(id: "1", title: "Flour", isLow: false, dueDate: nil),
            pantryItem(id: "2", title: "Milk", isLow: false, dueDate: daysFromNow(30))
        ]
        XCTAssertTrue(PantryRestockBook.candidates(from: items).isEmpty)
    }

    func testCandidatesSkipCompletedItems() {
        let items = [pantryItem(id: "1", title: "Milk", isLow: true, dueDate: nil, isCompleted: true)]
        XCTAssertTrue(PantryRestockBook.candidates(from: items).isEmpty)
    }

    func testExpiredBeatsExpiringBeatsLow() {
        let items = [
            pantryItem(id: "1", title: "Yogurt", isLow: true, dueDate: nil),
            pantryItem(id: "2", title: "Milk", isLow: false, dueDate: daysFromNow(-1)),
            pantryItem(id: "3", title: "Eggs", isLow: false, dueDate: daysFromNow(1))
        ]
        let candidates = PantryRestockBook.candidates(from: items)
        let ranked = PantryRestockBook.rank(candidates, limit: 10)
        XCTAssertEqual(ranked.map(\.name), ["Milk", "Eggs", "Yogurt"])
        XCTAssertEqual(ranked[0].reason, "Expired")
        XCTAssertEqual(ranked[1].reason, "Use soon")
        XCTAssertEqual(ranked[2].reason, "Running low")
    }

    func testWithinTheSameUrgencySoonestDueDateWinsAndLimitIsRespected() {
        let items = [
            pantryItem(id: "1", title: "Chicken", isLow: false, dueDate: daysFromNow(2)),
            pantryItem(id: "2", title: "Fish", isLow: false, dueDate: daysFromNow(1))
        ]
        let candidates = PantryRestockBook.candidates(from: items)
        let ranked = PantryRestockBook.rank(candidates, limit: 1)
        XCTAssertEqual(ranked.map(\.name), ["Fish"])
    }

    private func daysFromNow(_ days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: now) ?? now
    }

    private func pantryItem(id: String, title: String, isLow: Bool, dueDate: Date?, isCompleted: Bool = false) -> ReminderItem {
        var notes = ""
        if isLow {
            notes = "Low: true"
        }
        return ReminderItem(
            id: id,
            title: title,
            notes: notes,
            isCompleted: isCompleted,
            dueDate: dueDate,
            dueHasTime: false,
            completionDate: nil,
            createdAt: .distantPast,
            listID: "pantry",
            listName: "Pantry",
            bucket: .pantry,
            hasAlarm: false,
            choreFrequency: nil,
            assignee: nil
        )
    }
}
