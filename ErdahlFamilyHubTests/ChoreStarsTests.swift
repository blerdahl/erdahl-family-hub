import XCTest
@testable import ErdahlFamilyHub

final class ChoreStarsTests: XCTestCase {
    private func item(
        kidID: String?,
        completed: Bool,
        starValue: Int = 1,
        completedAt: Date?,
        choreID: String = "chore-1"
    ) -> ReminderItem {
        var notes = "Chore-ID: \(choreID)"
        if let kidID {
            notes += "\nKid-ID: \(kidID)"
        }
        if starValue != 1 {
            notes += "\nStars: \(starValue)"
        }
        return ReminderItem(
            id: UUID().uuidString,
            title: "Feed the dog",
            notes: notes,
            isCompleted: completed,
            dueDate: nil,
            dueHasTime: false,
            completionDate: completedAt,
            createdAt: Date(),
            listID: "house",
            listName: "House",
            bucket: .house,
            hasAlarm: false,
            choreFrequency: nil,
            assignee: nil,
            kidID: kidID,
            starValue: starValue
        )
    }

    func testCompletedChoreAssignedToKidEarnsAStar() {
        let entries = ChoreStars.entries(from: [item(kidID: "kid-1", completed: true, completedAt: Date())])
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].kidID, "kid-1")
        XCTAssertEqual(entries[0].stars, 1)
    }

    func testIncompleteChoreEarnsNothing() {
        let entries = ChoreStars.entries(from: [item(kidID: "kid-1", completed: false, completedAt: nil)])
        XCTAssertTrue(entries.isEmpty)
    }

    func testChoreWithoutKidEarnsNothing() {
        let entries = ChoreStars.entries(from: [item(kidID: nil, completed: true, completedAt: Date())])
        XCTAssertTrue(entries.isEmpty)
    }

    func testUncompletingAChoreRemovesItsStar() {
        let completed = ChoreStars.entries(from: [item(kidID: "kid-1", completed: true, completedAt: Date())])
        XCTAssertEqual(completed.count, 1)
        let uncompleted = ChoreStars.entries(from: [item(kidID: "kid-1", completed: false, completedAt: nil)])
        XCTAssertTrue(uncompleted.isEmpty)
    }

    func testCustomStarValue() {
        let entries = ChoreStars.entries(from: [item(kidID: "kid-1", completed: true, starValue: 3, completedAt: Date())])
        XCTAssertEqual(entries.first?.stars, 3)
    }

    func testWeekTotalOnlyCountsThisWeek() {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date()
        let twoWeeksAgo = calendar.date(byAdding: .day, value: -14, to: now) ?? now
        let items = [
            item(kidID: "kid-1", completed: true, completedAt: now, choreID: "a"),
            item(kidID: "kid-1", completed: true, completedAt: twoWeeksAgo, choreID: "b")
        ]
        let entries = ChoreStars.entries(from: items)
        XCTAssertEqual(ChoreStars.weekTotal(entries, kidID: "kid-1", now: now, calendar: calendar), 1)
        XCTAssertEqual(ChoreStars.allTimeTotal(entries, kidID: "kid-1"), 2)
    }

    func testAllTimeTotalIgnoresOtherKids() {
        let items = [
            item(kidID: "kid-1", completed: true, completedAt: Date(), choreID: "a"),
            item(kidID: "kid-2", completed: true, completedAt: Date(), choreID: "b")
        ]
        let entries = ChoreStars.entries(from: items)
        XCTAssertEqual(ChoreStars.allTimeTotal(entries, kidID: "kid-1"), 1)
        XCTAssertEqual(ChoreStars.allTimeTotal(entries, kidID: "kid-2"), 1)
    }

    func testRedeemResetsAllTimeTotal() {
        let now = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now
        let entries = ChoreStars.entries(from: [item(kidID: "kid-1", completed: true, completedAt: yesterday)])
        XCTAssertEqual(ChoreStars.allTimeTotal(entries, kidID: "kid-1", since: now), 0)
        XCTAssertEqual(ChoreStars.allTimeTotal(entries, kidID: "kid-1", since: nil), 1)
    }
}
