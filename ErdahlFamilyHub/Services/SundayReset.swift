import Foundation

/// Pure scheduling and "is it due" logic behind Settings > Notifications >
/// Engagement "Sunday reset": a weekly planning nudge that opens
/// `SundayResetView`. Separate identifier from the Sunday digest
/// (`TaskNotificationPlan.weeklySummaryID`) so the two never collide.
enum SundayReset {
    static let notificationID = "hub-sunday-reset"
    static let weekday = 1 // Sunday
    static let defaultHour = 17
    static let defaultMinute = 0
    static let title = "Time for a Sunday reset"
    static let body = "Look back at the week, then plan groceries and to-dos in a few quick steps."

    static func plan(now: Date, hour: Int, minute: Int, timeZone: TimeZone = .current) -> PlannedAlert? {
        guard let fireDate = TaskNotificationPlan.nextWeeklyDate(
            after: now,
            weekday: weekday,
            hour: hour,
            minute: minute,
            timeZone: timeZone
        ) else {
            return nil
        }
        return PlannedAlert(
            id: notificationID,
            title: title,
            body: body,
            fireDate: fireDate,
            repeatsDaily: true,
            hour: hour,
            minute: minute,
            weekday: weekday,
            timeZoneIdentifier: timeZone.identifier,
            threadIdentifier: notificationID
        )
    }

    /// Whether Home should offer the reset today: only on Sundays, and not
    /// once it's already been finished today.
    static func shouldOfferOnHome(now: Date, lastCompleted: Date?, calendar: Calendar) -> Bool {
        guard calendar.component(.weekday, from: now) == weekday else { return false }
        guard let lastCompleted else { return true }
        return !calendar.isDate(lastCompleted, inSameDayAs: now)
    }

    /// Open to-dos for step 3: overdue ones first, then anything due in the
    /// coming 7 days, each group by due date.
    static func planningTodos(_ todos: [ReminderItem], now: Date, calendar: Calendar) -> (overdue: [ReminderItem], upcoming: [ReminderItem]) {
        let open = todos.filter { !$0.isCompleted && $0.dueDate != nil }
        let overdue = open
            .filter { $0.isOverdue(at: now, calendar: calendar) }
            .sorted { ($0.dueDate ?? now) < ($1.dueDate ?? now) }
        let startOfToday = calendar.startOfDay(for: now)
        let horizon = calendar.date(byAdding: .day, value: 8, to: startOfToday) ?? now
        let upcoming = open
            .filter { item in
                guard let due = item.dueDate, !item.isOverdue(at: now, calendar: calendar) else { return false }
                return due < horizon
            }
            .sorted { ($0.dueDate ?? now) < ($1.dueDate ?? now) }
        return (overdue, upcoming)
    }
}
