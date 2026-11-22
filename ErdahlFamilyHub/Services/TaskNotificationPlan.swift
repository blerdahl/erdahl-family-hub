import Foundation

/// A reminder the notification planner can see without EventKit.
struct NotifiableTask: Equatable {
    var id: String
    var title: String
    var listName: String
    var isCompleted: Bool
    var dueDate: Date?
    var dueHasTime: Bool
    var assignee: HouseholdPerson?
    var hasAlarm: Bool
}

/// A pantry item with a use-by date, for the day-before alert. Pantry is shared,
/// so there is no assignee to filter on.
struct NotifiableUseBy: Equatable {
    var id: String
    var title: String
    var useByDate: Date
}

struct PlannedAlert: Equatable, Identifiable {
    var id: String
    var title: String
    var body: String
    /// Absolute fire date for a one-shot alert. For the daily digest this is the
    /// next Central-time occurrence; the trigger itself repeats on the clock time.
    var fireDate: Date
    var repeatsDaily: Bool
    var hour: Int?
    var minute: Int?
    /// Set only for the weekly summary. `1` is Sunday, matching `Calendar`'s weekday component.
    var weekday: Int?
    var timeZoneIdentifier: String?
    /// Groups related notifications (same list, same person) in Notification
    /// Center so a run of due alerts collapses into one stack instead of
    /// paving the Lock Screen.
    var threadIdentifier: String? = nil
    /// The name iOS shows for a collapsed thread, e.g. "3 more notifications
    /// from Groceries".
    var summaryArgument: String? = nil
}

/// Decides which local notifications to schedule. It does not talk to iOS.
///
/// A due alert is for an incomplete reminder assigned to this phone, or to
/// nobody, that has a due date and does not already have a Reminders alarm.
/// The daily digest lists overdue and due-today reminders assigned to this phone.
enum TaskNotificationPlan {
    static let duePrefix = "hub-due-"
    static let useByPrefix = "hub-useby-"
    static let digestID = "hub-digest"
    static let weeklySummaryID = "hub-weekly-summary"
    static let refreshIdentifier = "com.erdahl.familyhub.task-refresh"
    static let fireTimestampKey = "fire"
    static let centralTimeZoneID = "America/Chicago"
    /// A date-only reminder has no clock time. 9:00 AM on that day is the alert.
    static let dateOnlyHour = 9
    /// Due-date and use-by alerts share this budget (soonest first). iOS
    /// keeps at most 64 pending local notifications per app and silently
    /// drops the rest, so this leaves room for the digest, weekly summary,
    /// morning brief (3), Sunday reset, nap window, monthly birthday,
    /// partner heads-up, medicine, and supply alerts.
    static let maxDueAlerts = 40

    static func make(
        tasks: [NotifiableTask],
        useByItems: [NotifiableUseBy],
        identity: HouseholdPerson?,
        identityName: String?,
        dueAlertsEnabled: Bool,
        digestEnabled: Bool,
        digestHour: Int,
        digestMinute: Int,
        now: Date,
        calendar: Calendar
    ) -> [PlannedAlert] {
        guard let identity else { return [] }
        var alerts: [PlannedAlert] = []
        if dueAlertsEnabled {
            let due = tasks.compactMap { task -> PlannedAlert? in
                dueAlert(for: task, identity: identity, now: now, calendar: calendar)
            }
            let useBy = useByItems.compactMap { item -> PlannedAlert? in
                useByAlert(for: item, now: now, calendar: calendar)
            }
            let combined = (due + useBy).sorted { $0.fireDate < $1.fireDate }
            alerts.append(contentsOf: combined.prefix(maxDueAlerts))
        }
        if digestEnabled, let digest = digestAlert(
            tasks: tasks,
            identity: identity,
            identityName: identityName,
            hour: clamp(digestHour, 0, 23),
            minute: clamp(digestMinute, 0, 59),
            now: now,
            calendar: calendar
        ) {
            alerts.append(digest)
        }
        return alerts
    }

    static func isOverdue(dueDate: Date, dueHasTime: Bool, now: Date, calendar: Calendar) -> Bool {
        if dueHasTime {
            return dueDate < now
        }
        return calendar.startOfDay(for: dueDate) < calendar.startOfDay(for: now)
    }

    static func isDueToday(dueDate: Date, now: Date, calendar: Calendar) -> Bool {
        calendar.isDate(dueDate, inSameDayAs: now)
    }

    static func alertDate(dueDate: Date, dueHasTime: Bool, calendar: Calendar) -> Date? {
        if dueHasTime { return dueDate }
        if let morning = calendar.date(bySettingHour: dateOnlyHour, minute: 0, second: 0, of: dueDate) {
            return morning
        }
        let start = calendar.startOfDay(for: dueDate)
        return calendar.date(byAdding: .hour, value: dateOnlyHour, to: start)
    }

    static func nextDigestDate(after now: Date, hour: Int, minute: Int, timeZone: TimeZone) -> Date? {
        var clock = Calendar(identifier: .gregorian)
        clock.timeZone = timeZone
        var parts = clock.dateComponents([.year, .month, .day], from: now)
        parts.hour = hour
        parts.minute = minute
        parts.second = 0
        parts.timeZone = timeZone
        guard let today = clock.date(from: parts) else { return nil }
        if today > now { return today }
        return clock.date(byAdding: .day, value: 1, to: today)
    }

    /// Next occurrence of `weekday` (1 = Sunday) at `hour`:`minute` in `timeZone`,
    /// at or after `now`. Rolls to the following week once that time has passed.
    static func nextWeeklyDate(after now: Date, weekday: Int, hour: Int, minute: Int, timeZone: TimeZone) -> Date? {
        var clock = Calendar(identifier: .gregorian)
        clock.timeZone = timeZone
        let currentWeekday = clock.component(.weekday, from: now)
        var daysForward = weekday - currentWeekday
        if daysForward < 0 { daysForward += 7 }
        guard let candidateDay = clock.date(byAdding: .day, value: daysForward, to: now) else { return nil }
        var parts = clock.dateComponents([.year, .month, .day], from: candidateDay)
        parts.hour = hour
        parts.minute = minute
        parts.second = 0
        parts.timeZone = timeZone
        guard let candidate = clock.date(from: parts) else { return nil }
        if candidate > now { return candidate }
        return clock.date(byAdding: .day, value: 7, to: candidate)
    }

    private static func dueAlert(
        for task: NotifiableTask,
        identity: HouseholdPerson,
        now: Date,
        calendar: Calendar
    ) -> PlannedAlert? {
        guard !task.isCompleted, let dueDate = task.dueDate, !task.hasAlarm else { return nil }
        guard task.assignee == nil || task.assignee == identity else { return nil }
        guard let fireDate = alertDate(dueDate: dueDate, dueHasTime: task.dueHasTime, calendar: calendar) else {
            return nil
        }
        guard fireDate > now else { return nil }
        let listName = task.listName.nilIfBlank
        let title = listName.map { "\($0): \(task.title.nilIfBlank ?? "Untitled")" } ?? (task.title.nilIfBlank ?? "Untitled")
        var bodyText = task.dueHasTime ? "Due now." : "Due today."
        if task.assignee == nil {
            bodyText += " Not assigned to anyone yet."
        }
        return PlannedAlert(
            id: duePrefix + task.id,
            title: title,
            body: bodyText,
            fireDate: fireDate,
            repeatsDaily: false,
            hour: nil,
            minute: nil,
            weekday: nil,
            timeZoneIdentifier: nil,
            threadIdentifier: listName,
            summaryArgument: listName
        )
    }

    /// Fires at 9 AM the day before the use-by date.
    private static func useByAlert(
        for item: NotifiableUseBy,
        now: Date,
        calendar: Calendar
    ) -> PlannedAlert? {
        let dayBefore = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: item.useByDate))
        guard let dayBefore,
              let fireDate = calendar.date(bySettingHour: dateOnlyHour, minute: 0, second: 0, of: dayBefore) else {
            return nil
        }
        guard fireDate > now else { return nil }
        return PlannedAlert(
            id: useByPrefix + item.id,
            title: "Pantry: \(item.title.nilIfBlank ?? "Untitled")",
            body: "Use by tomorrow.",
            fireDate: fireDate,
            repeatsDaily: false,
            hour: nil,
            minute: nil,
            weekday: nil,
            timeZoneIdentifier: nil,
            threadIdentifier: "Pantry",
            summaryArgument: "Pantry"
        )
    }

    private static func digestAlert(
        tasks: [NotifiableTask],
        identity: HouseholdPerson,
        identityName: String?,
        hour: Int,
        minute: Int,
        now: Date,
        calendar: Calendar
    ) -> PlannedAlert? {
        // Fire at the chosen clock time where the phone actually is, not a
        // fixed home time zone.
        let timeZone = calendar.timeZone
        guard let fireDate = nextDigestDate(after: now, hour: hour, minute: minute, timeZone: timeZone) else {
            return nil
        }
        var overdue: [NotifiableTask] = []
        var dueToday: [NotifiableTask] = []
        for task in tasks {
            guard !task.isCompleted, task.assignee == identity, let dueDate = task.dueDate else { continue }
            if isOverdue(dueDate: dueDate, dueHasTime: task.dueHasTime, now: now, calendar: calendar) {
                overdue.append(task)
            } else if isDueToday(dueDate: dueDate, now: now, calendar: calendar) {
                dueToday.append(task)
            }
        }
        guard !overdue.isEmpty || !dueToday.isEmpty else { return nil }
        let name = (identityName ?? "").nilIfBlank ?? "you"
        return PlannedAlert(
            id: digestID,
            title: "Tasks for \(name)",
            body: digestBody(overdue: overdue, dueToday: dueToday),
            fireDate: fireDate,
            repeatsDaily: true,
            hour: hour,
            minute: minute,
            weekday: nil,
            timeZoneIdentifier: timeZone.identifier,
            threadIdentifier: digestID,
            summaryArgument: name
        )
    }

    private static func digestBody(overdue: [NotifiableTask], dueToday: [NotifiableTask]) -> String {
        var lines: [String] = []
        var shown = 0
        let limit = 8
        if !overdue.isEmpty {
            lines.append("Overdue")
            for task in overdue {
                guard shown < limit else { break }
                lines.append("• \(digestLine(task))")
                shown += 1
            }
        }
        if !dueToday.isEmpty, shown < limit {
            lines.append("Due today")
            for task in dueToday {
                guard shown < limit else { break }
                lines.append("• \(digestLine(task))")
                shown += 1
            }
        }
        let extra = overdue.count + dueToday.count - shown
        if extra > 0 {
            lines.append("and \(extra) more")
        }
        return lines.joined(separator: "\n")
    }

    /// Names the list alongside the item, since the digest mixes to-dos and
    /// grocery items and a bare title alone wouldn't say which list it's on.
    private static func digestLine(_ task: NotifiableTask) -> String {
        let title = task.title.nilIfBlank ?? "Untitled"
        guard let list = task.listName.nilIfBlank else { return title }
        return "\(title) (\(list))"
    }

    private static func clamp(_ value: Int, _ lower: Int, _ upper: Int) -> Int {
        min(max(value, lower), upper)
    }
}

extension ReminderItem {
    func notifiableTask() -> NotifiableTask {
        NotifiableTask(
            id: id,
            title: displayTitle,
            listName: listName,
            isCompleted: isCompleted,
            dueDate: dueDate,
            dueHasTime: dueHasTime,
            assignee: assignee,
            hasAlarm: hasAlarm
        )
    }
}
