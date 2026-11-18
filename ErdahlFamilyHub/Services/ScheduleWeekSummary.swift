import Foundation

/// Next-up copy and per-day counts for the compact Schedule tab summary.
enum ScheduleWeekSummary {
    struct UpcomingEvent: Equatable {
        var title: String
        var start: Date
        var end: Date
        var isAllDay: Bool
    }

    /// "Next up: Soccer at 3:30 PM", "Next up: Birthday, all day",
    /// "Nothing else today", or "Nothing today".
    static func nextUpText(eventsToday: [UpcomingEvent], now: Date) -> String {
        let timedUpcoming = eventsToday
            .filter { !$0.isAllDay && $0.end > now }
            .sorted { $0.start < $1.start }
        if let next = timedUpcoming.first {
            let name = displayTitle(next.title)
            let time = next.start.formatted(date: .omitted, time: .shortened)
            return "Next up: \(name) at \(time)"
        }
        if let allDay = eventsToday.first(where: \.isAllDay) {
            return "Next up: \(displayTitle(allDay.title)), all day"
        }
        return eventsToday.isEmpty ? "Nothing today" : "Nothing else today"
    }

    private static func displayTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled" : trimmed
    }
}
