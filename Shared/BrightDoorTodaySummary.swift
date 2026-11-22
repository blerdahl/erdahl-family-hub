import Foundation

/// Household "Today" numbers for the Today widget, written by the app into
/// the app group (its own key, separate from the per-kid snapshots) and
/// read by BrightDoorWidgets. Events are stored with their start times so
/// the widget can count what's still ahead as its timeline moves through
/// the day, without the app having to run.
struct BrightDoorTodaySummary: Codable, Equatable {
    struct Event: Codable, Equatable {
        var title: String
        var start: Date
    }

    /// The local day these numbers describe (start of day).
    var day: Date
    /// Timed events on `day`, sorted by start, capped at a handful.
    var timedEvents: [Event]
    var allDayEventCount: Int
    /// Open to-dos due on or before `day` (overdue included).
    var todosDue: Int
    var groceryCount: Int
    var updatedAt: Date

    static let maxStoredEvents = 8

    /// The regular widget refresh dates plus the exact next local midnight
    /// when it falls inside that span, so the Today widget flips to the new
    /// day at 12:00 AM instead of up to one refresh step later.
    static func timelineDates(_ dates: [Date], calendar: Calendar = .current) -> [Date] {
        guard let first = dates.min(), let last = dates.max(),
              let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: first)),
              midnight > first, midnight < last, !dates.contains(midnight) else { return dates }
        return (dates + [midnight]).sorted()
    }

    /// Lead-in for the Today widget's last-feed line: just "Fed" for a
    /// one-kid family, "<Name> fed" once there's more than one kid so the
    /// line says whose feed it was.
    static func feedLead(childName: String?, kidCount: Int) -> String {
        let name = childName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard kidCount > 1, !name.isEmpty else { return "Fed" }
        let first = name.split(separator: " ").first.map(String.init) ?? name
        return "\(first) fed"
    }

    /// Timed events that haven't started by `now` — empty once `now` is on
    /// a later day than `day`, so a stale summary never shows yesterday's
    /// schedule.
    func remainingEvents(at now: Date, calendar: Calendar = .current) -> [Event] {
        guard calendar.isDate(now, inSameDayAs: day) else { return [] }
        return timedEvents.filter { $0.start > now }
    }

    /// Whether this summary still describes `now`'s day.
    func isCurrent(at now: Date, calendar: Calendar = .current) -> Bool {
        calendar.isDate(now, inSameDayAs: day)
    }

    /// Same values apart from `updatedAt` — used to skip a widget reload
    /// (and its daily budget) when nothing visible changed.
    func hasSameContent(as other: BrightDoorTodaySummary) -> Bool {
        day == other.day
            && timedEvents == other.timedEvents
            && allDayEventCount == other.allDayEventCount
            && todosDue == other.todosDue
            && groceryCount == other.groceryCount
    }
}

enum BrightDoorTodaySummaryStore {
    private static let key = "brightDoorTodaySummary"

    /// Writes `summary` and returns whether its visible content changed.
    @discardableResult
    static func write(_ summary: BrightDoorTodaySummary) -> Bool {
        guard let defaults = UserDefaults(suiteName: BrightDoorWidgetStore.appGroupID) else { return false }
        let previous = read()
        guard let data = try? JSONEncoder().encode(summary) else { return false }
        defaults.set(data, forKey: key)
        guard let previous else { return true }
        return !previous.hasSameContent(as: summary)
    }

    static func read() -> BrightDoorTodaySummary? {
        guard let defaults = UserDefaults(suiteName: BrightDoorWidgetStore.appGroupID),
              let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(BrightDoorTodaySummary.self, from: data)
    }
}
