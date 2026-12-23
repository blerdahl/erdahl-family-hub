import Foundation

/// Builds the household "Today" numbers for the Today widget from the
/// app's stores and writes them to the app group, reloading only the Today
/// widget and only when something visible changed. Called from
/// `RootTabView` on launch, foreground, and Reminders changes.
@MainActor
enum TodayWidgetSummaryWriter {
    static func write(reminders: ReminderStore, schedule: CalendarStore, now: Date = Date(), calendar: Calendar = .current) {
        let day = calendar.startOfDay(for: now)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: day) ?? now
        let events = schedule.comingUpEvents(on: day)
        let timed = events
            .filter { !$0.isAllDay }
            .sorted { $0.start < $1.start }
            .prefix(BrightDoorTodaySummary.maxStoredEvents)
            .map { BrightDoorTodaySummary.Event(title: $0.displayTitle, start: $0.start) }
        let todosDue = reminders.todos.filter { item in
            guard !item.isCompleted, let due = item.dueDate else { return false }
            return due < nextDay
        }.count
        let summary = BrightDoorTodaySummary(
            day: day,
            timedEvents: Array(timed),
            allDayEventCount: events.filter(\.isAllDay).count,
            todosDue: todosDue,
            groceryCount: reminders.groceryItems.filter { !$0.isCompleted }.count,
            updatedAt: now
        )
        if BrightDoorTodaySummaryStore.write(summary) {
            BrightDoorWidgetReload.reload([.today])
        }
    }
}
