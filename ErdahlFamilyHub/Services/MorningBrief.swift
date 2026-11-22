import Foundation

/// Plain values for one morning's brief, gathered on the main actor by
/// `TaskNotificationScheduler.rescheduleMorningBrief` so the wording below
/// stays unit-testable without any store.
struct MorningBriefInput: Equatable {
    /// Calendar events on that day (all-day ones included).
    var eventCount: Int = 0
    /// The first timed event that day, if any.
    var firstEventTitle: String? = nil
    var firstEventStart: Date? = nil
    /// Open to-dos due that day or already overdue by then.
    var todosDue: Int = 0
    /// Open items on the Groceries list right now.
    var groceryCount: Int = 0
    /// Baby counts for the day before; nil when there's no kid tracked or
    /// the brief is far enough ahead that "yesterday" isn't known yet.
    var feedsYesterday: Int? = nil
    var diapersYesterday: Int? = nil
}

/// Builds the Settings > Notifications > Engagement "Morning brief" local
/// notification. Deterministic templates over real app data — no model,
/// no network. Local notifications are content-fixed when scheduled, so the
/// scheduler rebuilds the next few mornings each time the app is active or
/// data changes; a brief built further ahead just knows less.
enum MorningBrief {
    static let identifierPrefix = "hub-morning-brief-"
    static let defaultHour = 7
    static let defaultMinute = 0
    /// How many upcoming mornings get a brief queued, so the brief keeps
    /// arriving for a couple of days even if the app isn't opened.
    static let daysAhead = 3
    static let title = "Good morning"
    static let fallbackBody = "Here's your day in BrightDoor: events, to-dos, groceries, and baby."

    static func identifier(dayOffset: Int) -> String { "\(identifierPrefix)\(dayOffset)" }

    static func body(_ input: MorningBriefInput, calendar: Calendar) -> String {
        var lines: [String] = []

        var dayParts: [String] = []
        if input.eventCount > 0 {
            var eventPart = AskDailyBrief.pluralize(input.eventCount, "event")
            if let title = input.firstEventTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty,
               let start = input.firstEventStart {
                eventPart += ", first \(title) at \(JackSummary.timeLabel(start, calendar: calendar))"
            }
            dayParts.append(eventPart)
        } else {
            dayParts.append("No events")
        }
        if input.todosDue > 0 {
            dayParts.append(AskDailyBrief.pluralize(input.todosDue, "to-do") + " due")
        }
        if input.groceryCount > 0 {
            dayParts.append(input.groceryCount == 1 ? "1 grocery" : "\(input.groceryCount) groceries")
        }
        lines.append(dayParts.joined(separator: " · "))

        if let feeds = input.feedsYesterday, let diapers = input.diapersYesterday, feeds + diapers > 0 {
            lines.append("Yesterday: \(AskDailyBrief.pluralize(feeds, "feed")), \(AskDailyBrief.pluralize(diapers, "diaper")).")
        }

        let text = lines.joined(separator: "\n")
        return text.isEmpty ? fallbackBody : text
    }
}
