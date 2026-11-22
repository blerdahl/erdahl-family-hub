import XCTest
@testable import ErdahlFamilyHub

final class SundayResetTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago") ?? .current
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 0)
    }

    private func todo(_ id: String, due: Date?, completed: Bool = false) -> ReminderItem {
        ReminderItem(
            id: id,
            title: id,
            notes: "",
            isCompleted: completed,
            dueDate: due,
            dueHasTime: false,
            completionDate: nil,
            createdAt: Date(timeIntervalSince1970: 0),
            listID: "app:house",
            listName: "House",
            bucket: .house,
            hasAlarm: false
        )
    }

    func testOfferedOnlyOnSunday() {
        // Nov 22, 2026 is a Sunday; Nov 23 is a Monday.
        XCTAssertTrue(SundayReset.shouldOfferOnHome(now: date(2026, 11, 22), lastCompleted: nil, calendar: calendar))
        XCTAssertFalse(SundayReset.shouldOfferOnHome(now: date(2026, 11, 23), lastCompleted: nil, calendar: calendar))
    }

    func testNotOfferedAgainAfterFinishingToday() {
        let sunday = date(2026, 11, 22, 18)
        XCTAssertFalse(SundayReset.shouldOfferOnHome(now: sunday, lastCompleted: date(2026, 11, 22, 9), calendar: calendar))
        XCTAssertTrue(SundayReset.shouldOfferOnHome(now: sunday, lastCompleted: date(2026, 11, 15, 9), calendar: calendar))
    }

    func testPlanFiresOnSundayAndUsesItsOwnIdentifier() {
        let chicago = TimeZone(identifier: "America/Chicago") ?? .current
        guard let alert = SundayReset.plan(now: date(2026, 11, 23), hour: 17, minute: 0, timeZone: chicago) else {
            return XCTFail("expected a plan")
        }
        XCTAssertEqual(alert.id, SundayReset.notificationID)
        XCTAssertNotEqual(alert.id, TaskNotificationPlan.weeklySummaryID)
        XCTAssertEqual(calendar.component(.weekday, from: alert.fireDate), 1)
        XCTAssertEqual(calendar.component(.hour, from: alert.fireDate), 17)
        XCTAssertEqual(alert.weekday, 1)
    }

    func testPlanningTodosSplitsOverdueAndNextWeek() {
        let now = date(2026, 11, 22)
        let items: [ReminderItem] = [
            todo("overdue", due: date(2026, 11, 20)),
            todo("soon", due: date(2026, 11, 25)),
            todo("far", due: date(2026, 12, 10)),
            todo("done", due: date(2026, 11, 24), completed: true),
            todo("undated", due: nil)
        ]
        let groups = SundayReset.planningTodos(items, now: now, calendar: calendar)
        XCTAssertEqual(groups.overdue.map(\.id), ["overdue"])
        XCTAssertEqual(groups.upcoming.map(\.id), ["soon"])
    }
}
