import Foundation

/// Per-adult counts of to-dos/chores noticed and planned (created) versus
/// finished, over the trailing 7 or 30 days. Counts every item in
/// `ReminderStore.todos` (house + tasks), the same scope `TonightPlanBuilder`
/// and the weekly summary use. Purely descriptive — there's no score or
/// ranking derived here; `MentalLoadBalanceContent` shows the counts side by
/// side with that framing. BrightDoor Premium, gated by
/// `Entitlements.Feature.mentalLoadView`.
@MainActor
enum MentalLoadBuilder {
    static func make(
        reminders: ReminderStore,
        adults: [FamilyAdultProfile],
        window: MentalLoadWindow,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> MentalLoadSnapshot {
        guard adults.count > 1 else { return .empty(window: window) }
        let interval = trailingInterval(days: window.days, endingAt: now, calendar: calendar)

        let tallies = adults.map { adult in
            MentalLoadAdultTally(
                adultID: adult.id,
                name: adult.name,
                added: reminders.todos.filter { $0.assignee?.rawValue == adult.id && interval.contains($0.createdAt) }.count,
                completed: reminders.todos.filter { item in
                    item.assignee?.rawValue == adult.id
                        && item.isCompleted
                        && item.completionDate.map(interval.contains) == true
                }.count
            )
        }
        return MentalLoadSnapshot(window: window, tallies: tallies)
    }

    private static func trailingInterval(days: Int, endingAt now: Date, calendar: Calendar) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let start = calendar.date(byAdding: .day, value: -(days - 1), to: today) ?? today
        return DateInterval(start: start, end: tomorrow)
    }
}
