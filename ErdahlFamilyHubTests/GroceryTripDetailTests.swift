import XCTest
@testable import ErdahlFamilyHub

final class GroceryTripDetailTests: XCTestCase {
    // MARK: Store route

    func testRouteGroupsFollowWalkingOrderAndCountProgress() {
        let items = [
            grocery(id: "1", title: "Milk", aisle: .dairy),
            grocery(id: "2", title: "Bread", aisle: .bakery, isCompleted: true),
            grocery(id: "3", title: "Spinach", aisle: .produce),
            grocery(id: "4", title: "Eggs", aisle: .dairy, isCompleted: true),
            grocery(id: "5", title: "Wipes", aisle: .baby)
        ]
        let groups = GroceryTripDetail.routeGroups(items: items)
        XCTAssertEqual(groups.map(\.aisle), [.produce, .bakery, .dairy, .baby])

        let dairy = groups[2]
        XCTAssertEqual(dairy.checkedCount, 1)
        XCTAssertEqual(dairy.totalCount, 2)
        XCTAssertEqual(dairy.remainingCount, 1)
        XCTAssertEqual(dairy.progress, 0.5, accuracy: 0.0001)
        XCTAssertEqual(dairy.items.map(\.id), ["1", "4"], "open items come before checked ones")

        XCTAssertTrue(groups[1].isDone)
        XCTAssertFalse(groups[0].isDone)
    }

    func testRouteOrderCoversEveryAisleOnce() {
        XCTAssertEqual(Set(GroceryTripDetail.routeOrder), Set(GroceryAisle.allCases))
        XCTAssertEqual(GroceryTripDetail.routeOrder.count, GroceryAisle.allCases.count)
    }

    // MARK: Meals

    func testMealNameParsing() {
        XCTAssertEqual(GroceryTripDetail.mealName(in: "For: Pistachio-Crusted Salmon\nAisle: Meat & Seafood"), "Pistachio-Crusted Salmon")
        XCTAssertEqual(GroceryTripDetail.mealName(in: "Aisle: Produce\n  for:  Soup "), "Soup")
        XCTAssertNil(GroceryTripDetail.mealName(in: "Aisle: Produce"))
        XCTAssertNil(GroceryTripDetail.mealName(in: "For:   "))
    }

    func testMealGroupsKeepOrderAndPutUnmatchedLast() {
        let items = [
            grocery(id: "1", title: "Salmon", aisle: .meat, body: "For: Salmon Night"),
            grocery(id: "2", title: "Milk", aisle: .dairy),
            grocery(id: "3", title: "Pistachios", aisle: .pantry, body: "For: salmon night"),
            grocery(id: "4", title: "Tortillas", aisle: .bakery, body: "For: Tacos"),
            grocery(id: "5", title: "Lemon", aisle: .produce, body: "For: Tacos", isCompleted: true)
        ]
        let groups = GroceryTripDetail.mealGroups(items: items)
        XCTAssertEqual(groups.map(\.meal), ["Salmon Night", "Tacos", nil])
        XCTAssertEqual(groups[0].items.map(\.id), ["1", "3"])
        XCTAssertEqual(groups[1].items.map(\.id), ["4"], "checked items are left out")
        XCTAssertEqual(groups[2].items.map(\.id), ["2"])
    }

    // MARK: Essentials

    func testEssentialsDetectsOpenBabyAndHouseholdItems() {
        let items = [
            grocery(id: "1", title: "Formula", aisle: .baby),
            grocery(id: "2", title: "Paper towels", aisle: .household),
            grocery(id: "3", title: "Diapers", aisle: .baby, isCompleted: true),
            grocery(id: "4", title: "Milk", aisle: .dairy)
        ]
        let essentials = GroceryTripDetail.essentials(items: items)
        XCTAssertEqual(essentials.baby.map(\.id), ["1"])
        XCTAssertEqual(essentials.household.map(\.id), ["2"])
        XCTAssertFalse(essentials.isEmpty)
        XCTAssertTrue(GroceryTripDetail.essentials(items: [items[3]]).isEmpty)
    }

    // MARK: Pantry restock ideas

    func testLowStockSuggestionsSkipItemsAlreadyListed() {
        let now = date(2026, 11, 18, 12)
        let pantry = [
            pantryItem(id: "p1", title: "Milk", low: true),
            pantryItem(id: "p2", title: "Rice", low: true),
            pantryItem(id: "p3", title: "Yogurt", dueDate: date(2026, 11, 19, 9)),
            pantryItem(id: "p4", title: "Cheese", dueDate: date(2026, 11, 10, 9)),
            pantryItem(id: "p5", title: "Flour"),
            pantryItem(id: "p6", title: "Beans", low: true, isCompleted: true)
        ]
        let groceries = [
            grocery(id: "g1", title: "  MILK ", aisle: .dairy),
            grocery(id: "g2", title: "Rice", aisle: .pantry, isCompleted: true)
        ]
        let ideas = GroceryTripDetail.lowStockSuggestions(pantry: pantry, groceries: groceries, now: now, calendar: chicago)
        XCTAssertEqual(ideas.map(\.title), ["Rice", "Yogurt", "Cheese"])
        XCTAssertEqual(ideas.map(\.reason), [.low, .useSoon, .expired])
    }

    // MARK: Trip history

    func testWeeklyHistoryBucketsAroundWeekBoundary() {
        // Sunday-first weeks: Sun Nov 15 2026 starts "this week".
        let now = date(2026, 11, 18, 12)
        let dates = [
            date(2026, 11, 15, 0, 30),  // this week (just after boundary)
            date(2026, 11, 17, 10),     // this week
            date(2026, 11, 14, 23, 30), // last week (just before boundary)
            date(2026, 11, 9, 8),       // last week
            date(2026, 11, 3, 8),       // two weeks ago
            date(2026, 9, 1, 8),        // outside the window
            date(2026, 11, 20, 8)       // future, ignored
        ]
        let buckets = GroceryTripDetail.weeklyHistory(dates: dates, now: now, calendar: chicago, weeks: 6)
        XCTAssertEqual(buckets.count, 6)
        XCTAssertEqual(buckets.last?.start, date(2026, 11, 15, 0))
        XCTAssertEqual(buckets.map(\.count), [0, 0, 0, 1, 2, 2])
        XCTAssertTrue(zip(buckets, buckets.dropFirst()).allSatisfy { $0.start < $1.start })
    }

    func testWeekDeltaCaption() {
        XCTAssertNil(GroceryTripDetail.weekDeltaCaption(thisWeek: 0, lastWeek: 0))
        XCTAssertEqual(GroceryTripDetail.weekDeltaCaption(thisWeek: 5, lastWeek: 5), "Same as last week")
        XCTAssertEqual(GroceryTripDetail.weekDeltaCaption(thisWeek: 6, lastWeek: 5), "1 more item than last week")
        XCTAssertEqual(GroceryTripDetail.weekDeltaCaption(thisWeek: 2, lastWeek: 5), "3 fewer items than last week")
    }

    func testMostBoughtOrdersByCountThenName() {
        let day = date(2026, 11, 10, 8)
        let records = [
            GroceryPurchaseRecord(key: "milk", displayName: "milk", date: day),
            GroceryPurchaseRecord(key: "milk", displayName: "Milk", date: day),
            GroceryPurchaseRecord(key: "eggs", displayName: "Eggs", date: day),
            GroceryPurchaseRecord(key: "bananas", displayName: "Bananas", date: day),
            GroceryPurchaseRecord(key: "eggs", displayName: "Eggs", date: day),
            GroceryPurchaseRecord(key: "milk", displayName: "Milk", date: day),
            GroceryPurchaseRecord(key: "apples", displayName: "Apples", date: day)
        ]
        let top = GroceryTripDetail.mostBought(records: records, limit: 3)
        XCTAssertEqual(top.map(\.name), ["Milk", "Eggs", "Apples"])
        XCTAssertEqual(top.map(\.count), [3, 2, 1])
    }

    // MARK: Fixtures

    private var chicago: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago") ?? .current
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.firstWeekday = 1
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        chicago.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? Date()
    }

    private func grocery(id: String, title: String, aisle: GroceryAisle, body: String = "", isCompleted: Bool = false) -> ReminderItem {
        let notes = body.isEmpty ? "Aisle: \(aisle.title)" : "\(body)\nAisle: \(aisle.title)"
        return ReminderItem(
            id: id,
            title: title,
            notes: notes,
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

    private func pantryItem(id: String, title: String, low: Bool = false, dueDate: Date? = nil, isCompleted: Bool = false) -> ReminderItem {
        ReminderItem(
            id: id,
            title: title,
            notes: PantryTag.notes(quantity: nil, unit: nil, category: nil, low: low, body: ""),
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
