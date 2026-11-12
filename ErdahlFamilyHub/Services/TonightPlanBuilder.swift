import Foundation

/// Greedy "who does what tonight" proposal over open chores/to-dos that are
/// overdue or due today. Each item goes to whichever adult currently has
/// the lightest combined load — completions over the last 7 days plus
/// tonight's calendar busyness, converted to the same units as one
/// completed item so the two factors trade off sensibly. Nothing here
/// touches Reminders; `TonightPlanCard` only calls `ReminderStore.setAssignee`
/// once the user taps Confirm.
@MainActor
enum TonightPlanBuilder {
    /// Minutes of tonight's events that count the same as one completed item.
    private static let minutesPerCompletionUnit = 30.0

    static func make(
        reminders: ReminderStore,
        schedule: CalendarStore,
        adults: [FamilyAdultProfile],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> TonightPlanSnapshot {
        guard adults.count > 1 else { return .empty }

        let items = openItemsForTonight(reminders: reminders, now: now, calendar: calendar)
        guard !items.isEmpty else { return .empty }

        let pastWeek = WeeklySummaryPeriod.pastWeek(endingAt: now, calendar: calendar)
        let completedCounts = completedLast7Days(reminders: reminders, pastWeek: pastWeek, adults: adults)
        let busyMinutes = busyMinutesTonight(schedule: schedule, adults: adults, now: now, calendar: calendar)

        var load: [String: Double] = [:]
        var loadByAdult: [String: TonightAdultLoad] = [:]
        for adult in adults {
            let completed = completedCounts[adult.id] ?? 0
            let busy = busyMinutes[adult.id] ?? 0
            load[adult.id] = Double(completed) + Double(busy) / minutesPerCompletionUnit
            loadByAdult[adult.id] = TonightAdultLoad(adultID: adult.id, completedLast7Days: completed, busyMinutesTonight: busy)
        }

        var assignments: [TonightAssignment] = []
        for item in items {
            guard let winner = adults.min(by: { (load[$0.id] ?? 0) < (load[$1.id] ?? 0) }) else { continue }
            assignments.append(TonightAssignment(item: item, assignee: HouseholdPerson(adultID: winner.id), isDropped: false))
            load[winner.id, default: 0] += 1
        }
        return TonightPlanSnapshot(assignments: assignments, loadByAdult: loadByAdult)
    }

    /// Open items due today or overdue — the same scope `HandoffBuilder` uses
    /// for "due today". A recurring chore's `dueDate` already holds its next
    /// occurrence, so a weekly chore not due for days correctly stays out of
    /// tonight's plan.
    private static func openItemsForTonight(reminders: ReminderStore, now: Date, calendar: Calendar) -> [ReminderItem] {
        reminders.todos
            .filter { item in
                guard !item.isCompleted else { return false }
                if item.isOverdue { return true }
                guard let due = item.dueDate else { return false }
                return calendar.isDate(due, inSameDayAs: now)
            }
            .sortedForTodos()
    }

    private static func completedLast7Days(
        reminders: ReminderStore,
        pastWeek: DateInterval,
        adults: [FamilyAdultProfile]
    ) -> [String: Int] {
        let completed = reminders.todos.filter { item in
            guard item.isCompleted, let date = item.completionDate else { return false }
            return pastWeek.containsHalfOpen(date)
        }
        var counts: [String: Int] = [:]
        for adult in adults {
            counts[adult.id] = completed.filter { $0.assignee?.rawValue == adult.id }.count
        }
        return counts
    }

    /// Minutes of tonight's (now through midnight) non-all-day events whose
    /// calendar can be matched to one adult by name, via the same
    /// `HouseholdAppearance` lookup the schedule's person-color dots use.
    /// Shared or unmatched calendars contribute to no one, since there's no
    /// reliable way to tell whose evening they occupy.
    private static func busyMinutesTonight(
        schedule: CalendarStore,
        adults: [FamilyAdultProfile],
        now: Date,
        calendar: Calendar
    ) -> [String: Int] {
        guard schedule.access == .granted else { return [:] }
        let startOfDay = calendar.startOfDay(for: now)
        guard let endOfNight = calendar.date(byAdding: .day, value: 1, to: startOfDay) else { return [:] }
        let tonightStart = max(now, startOfDay)
        guard endOfNight > tonightStart else { return [:] }
        let events = schedule.eventsForAsk(in: DateInterval(start: tonightStart, end: endOfNight))

        var minutes: [String: Int] = [:]
        for event in events where !event.isAllDay {
            let titles = event.badges.isEmpty ? [event.calendarTitle] : event.badges.map(\.title)
            guard let owner = HouseholdAppearance.owner(in: titles, adults: adults) else { continue }
            let start = max(event.start, tonightStart)
            let end = min(event.end, endOfNight)
            guard end > start else { continue }
            minutes[owner.rawValue, default: 0] += Int(end.timeIntervalSince(start) / 60)
        }
        return minutes
    }
}
