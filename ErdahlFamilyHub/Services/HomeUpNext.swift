import Foundation

/// CP-27: picks what Home's "Up next" card shows.
///
/// Order:
/// 1. The next timed calendar event that hasn't ended and starts today
///    (or is still running).
/// 2. The most urgent overdue / due-today to-do.
/// 3. Tomorrow's first timed event (shown with a "Tomorrow" label).
/// 4. Today's all-day event, as a quiet fallback.
///
/// An all-day event never jumps ahead of a timed item: all-day events start
/// at midnight, so the old "first upcoming event" rule always picked them.
enum HomeUpNext {
    struct Event: Equatable {
        var title: String
        var start: Date
        var end: Date
        var isAllDay: Bool

        init(title: String, start: Date, end: Date, isAllDay: Bool) {
            self.title = title
            self.start = start
            self.end = end
            self.isAllDay = isAllDay
        }
    }

    enum Choice: Equatable {
        case timedEvent(Int)
        case task
        case tomorrowEvent(Int)
        case allDayEvent(Int)
    }

    static func choose(
        events: [Event],
        hasTask: Bool,
        now: Date,
        calendar: Calendar = .current
    ) -> Choice? {
        let todayStart = calendar.startOfDay(for: now)
        guard let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart),
              let dayAfterStart = calendar.date(byAdding: .day, value: 2, to: todayStart) else { return nil }

        let timedToday = events.enumerated()
            .filter { _, e in !e.isAllDay && e.end >= now && e.start < tomorrowStart }
            .min { $0.element.start < $1.element.start }
        if let timedToday { return .timedEvent(timedToday.offset) }

        if hasTask { return .task }

        let timedTomorrow = events.enumerated()
            .filter { _, e in !e.isAllDay && e.start >= tomorrowStart && e.start < dayAfterStart }
            .min { $0.element.start < $1.element.start }
        if let timedTomorrow { return .tomorrowEvent(timedTomorrow.offset) }

        let allDayToday = events.enumerated()
            .filter { _, e in e.isAllDay && e.occurs(on: todayStart, calendar: calendar) }
            .min { $0.element.start < $1.element.start }
        if let allDayToday { return .allDayEvent(allDayToday.offset) }

        return nil
    }

    /// "2:00 – 2:50 PM" style range, plus "Starts in 25 min" when the event
    /// begins within the next hour, or "Now" while it is running.
    static func timedSubtitle(
        start: Date,
        end: Date,
        now: Date,
        tomorrow: Bool = false,
        locale: Locale = .current
    ) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        let range = "\(start.formatted(style)) – \(end.formatted(style))"
        if tomorrow { return "Tomorrow · \(range)" }
        if start > now {
            let minutes = Int((start.timeIntervalSince(now) / 60).rounded(.up))
            if minutes <= 60 { return "Starts in \(max(minutes, 1)) min · \(range)" }
        } else if end >= now {
            return "Now · \(range)"
        }
        return range
    }

    static let allDaySubtitle = "All day · Today"

    /// Removes a leading emoji (and the spaces after it) from an event
    /// title, e.g. "🏋️ Going Heavy" → "Going Heavy". Titles that are only
    /// emoji are left unchanged.
    static func stripLeadingEmoji(_ title: String) -> String {
        var scalars = Array(title.unicodeScalars)
        var index = 0
        var removed = false
        while index < scalars.count {
            let s = scalars[index]
            if isEmojiScalar(s) {
                removed = true
                index += 1
                continue
            }
            // Joiners / variation selectors only count inside an emoji run.
            if removed && (s.value == 0x200D || s.value == 0xFE0F || s.value == 0xFE0E) {
                index += 1
                continue
            }
            break
        }
        guard removed else { return title }
        let rest = String(String.UnicodeScalarView(scalars[index...])).trimmingCharacters(in: .whitespacesAndNewlines)
        return rest.isEmpty ? title : rest
    }

    private static func isEmojiScalar(_ s: Unicode.Scalar) -> Bool {
        if s.properties.isEmojiPresentation { return true }
        // Text-default symbols shown as emoji via VS16, e.g. 🏋️.
        if s.properties.isEmoji && s.value > 0x238C { return true }
        if (0x1F3FB...0x1F3FF).contains(s.value) { return true }
        return false
    }
}

private extension HomeUpNext.Event {
    /// All-day events: `end` is the inclusive last day. Timed: real end.
    func occurs(on dayStart: Date, calendar: Calendar) -> Bool {
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return false }
        if isAllDay {
            return calendar.startOfDay(for: start) < dayEnd && calendar.startOfDay(for: end) >= dayStart
        }
        return end > dayStart && start < dayEnd
    }
}
