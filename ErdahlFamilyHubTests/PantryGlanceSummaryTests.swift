import XCTest
@testable import ErdahlFamilyHub

final class PantryGlanceSummaryTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12))!
    }

    func testEmptyPantry() {
        let summary = PantryGlanceSummary.make(from: [], now: now, calendar: calendar)
        XCTAssertEqual(summary.totalCount, 0)
        XCTAssertEqual(summary.lowCount, 0)
        XCTAssertEqual(summary.expiringSoonCount, 0)
        XCTAssertEqual(summary.headline, "Nothing stocked")
        XCTAssertEqual(summary.statusLabel, "Add something to start tracking")
        XCTAssertTrue(summary.bar.isEmpty)
    }

    func testLookingGoodWhenNothingIsLowOrExpiring() {
        let summary = PantryGlanceSummary.make(
            from: [pantry(id: "1", title: "Rice", isLow: false, dueDate: days(30))],
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(summary.totalCount, 1)
        XCTAssertEqual(summary.headline, "1 item")
        XCTAssertEqual(summary.statusLabel, "Pantry looking good")
        XCTAssertEqual(summary.bar.map(\.kind), [.ok])
        XCTAssertEqual(summary.bar.first?.count, 1)
    }

    func testIndependentLowAndExpiringCountsAndCompletedIgnored() {
        let items = [
            pantry(id: "1", title: "Flour", isLow: true, dueDate: nil),
            pantry(id: "2", title: "Milk", isLow: false, dueDate: days(-1)),
            pantry(id: "3", title: "Yogurt", isLow: true, dueDate: days(1)),
            pantry(id: "4", title: "Rice", isLow: false, dueDate: days(30)),
            pantry(id: "5", title: "Old oil", isLow: true, dueDate: days(-2), isCompleted: true)
        ]
        let summary = PantryGlanceSummary.make(from: items, now: now, calendar: calendar)
        XCTAssertEqual(summary.totalCount, 4)
        XCTAssertEqual(summary.lowCount, 2) // flour + yogurt; completed oil ignored
        XCTAssertEqual(summary.expiringSoonCount, 2) // milk expired + yogurt soon
        XCTAssertEqual(summary.headline, "4 items")
        XCTAssertEqual(summary.statusLabel, "2 running low · 2 to use soon")
        // Bar is disjoint: expiring (milk + yogurt), low-only (flour), ok (rice)
        XCTAssertEqual(summary.bar.map(\.kind), [.expiring, .low, .ok])
        XCTAssertEqual(summary.bar.map(\.count), [2, 1, 1])
    }

    func testSingularStatusParts() {
        let summary = PantryGlanceSummary.make(
            from: [pantry(id: "1", title: "Milk", isLow: true, dueDate: days(1))],
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(summary.lowCount, 1)
        XCTAssertEqual(summary.expiringSoonCount, 1)
        XCTAssertEqual(summary.statusLabel, "1 running low · 1 to use soon")
    }

    private func days(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now))!
    }

    private func pantry(id: String, title: String, isLow: Bool, dueDate: Date?, isCompleted: Bool = false) -> ReminderItem {
        ReminderItem(
            id: id,
            title: title,
            notes: isLow ? "Low: true" : "",
            isCompleted: isCompleted,
            dueDate: dueDate,
            dueHasTime: false,
            completionDate: nil,
            createdAt: .distantPast,
            listID: ReminderBucket.pantry.appListID,
            listName: "Pantry",
            bucket: .pantry,
            hasAlarm: false,
            choreFrequency: nil,
            assignee: nil
        )
    }
}
