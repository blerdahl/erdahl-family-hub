import Foundation

/// CP-27: picks what Home's "Up next" card shows.
///
/// Order:
/// 1. The next timed calendar event that hasn't ended and starts today
///    (or is still running).
/// 2. The most urgent overdue / due-today to-do — except in the evening,
///    when a to-do that is only due today (not overdue) comes after
///    tomorrow's first timed event.
/// 3. Tomorrow's first timed event (shown with a "Tomorrow" label).
/// 4. In the evening, a to-do that is due today, if tomorrow has no timed event.
///
/// An all-day event is never "up next": it has no time to be next for, and
/// it stays listed in the Today card. All-day events start at midnight, so
/// the old "first upcoming event" rule always picked them.
enum HomeUpNext {
    /// QA hook (DEBUG only): `-SeedClockHour H` (0–23) makes Home's Up next
    /// and Today timeline read the clock as H:00 today, so an evening
    /// scenario can be captured at any time of day. Release builds always
    /// use the real clock.
    static func qaNow(_ real: Date = Date()) -> Date {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-SeedClockHour"), i + 1 < args.count,
           let hour = Int(args[i + 1]), (0...23).contains(hour) {
            let calendar = Calendar.current
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: real) ?? real
        }
        #endif
        return real
    }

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

    /// Evening starts at 5 PM, the same hour Home's greeting switches to
    /// "Good evening".
    static let eveningStartHour = 17

    static func isEvening(_ now: Date, calendar: Calendar = .current) -> Bool {
        calendar.component(.hour, from: now) >= eveningStartHour
    }

    /// `taskIsOverdue`: the most urgent to-do is already overdue (rather
    /// than only due today). An overdue to-do keeps its place ahead of
    /// tomorrow's event even in the evening.
    static func choose(
        events: [Event],
        hasTask: Bool,
        now: Date,
        calendar: Calendar = .current,
        taskIsOverdue: Bool = false
    ) -> Choice? {
        let todayStart = calendar.startOfDay(for: now)
        guard let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart),
              let dayAfterStart = calendar.date(byAdding: .day, value: 2, to: todayStart) else { return nil }

        let timedToday = events.enumerated()
            .filter { _, e in !Self.isAllDayLike(e, calendar: calendar) && e.end >= now && e.start < tomorrowStart }
            .min { $0.element.start < $1.element.start }
        if let timedToday { return .timedEvent(timedToday.offset) }

        // In the evening, a to-do due today waits behind tomorrow's first
        // timed event; an overdue one doesn't.
        let taskWaitsForTomorrow = hasTask && !taskIsOverdue && isEvening(now, calendar: calendar)

        if hasTask && !taskWaitsForTomorrow { return .task }

        let timedTomorrow = events.enumerated()
            .filter { _, e in !Self.isAllDayLike(e, calendar: calendar) && e.start >= tomorrowStart && e.start < dayAfterStart }
            .min { $0.element.start < $1.element.start }
        if let timedTomorrow { return .tomorrowEvent(timedTomorrow.offset) }

        if taskWaitsForTomorrow { return .task }

        return nil
    }

    /// All-day events, plus timed events that cover a whole day or more
    /// (some calendars and workout apps save an "all-day" plan as a timed
    /// event from midnight to midnight, with the all-day switch off).
    static func isAllDayLike(_ event: Event, calendar: Calendar = .current) -> Bool {
        if event.isAllDay { return true }
        let startOfDay = calendar.startOfDay(for: event.start)
        guard event.start == startOfDay else { return false }
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else { return false }
        return event.end >= nextDay.addingTimeInterval(-60)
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
