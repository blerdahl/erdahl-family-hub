import Foundation

/// Morning, afternoon, or evening — drives the salutation, a small SF
/// Symbol, and a HubTheme accent so the Home greeting has a bit of
/// time-of-day warmth.
enum HomeGreetingPeriod: String, Equatable, Sendable, CaseIterable {
    case morning
    case afternoon
    case evening

    var salutation: String {
        switch self {
        case .morning: return "Good morning"
        case .afternoon: return "Good afternoon"
        case .evening: return "Good evening"
        }
    }

    /// Subtle mark next to the salutation. These symbols already appear
    /// elsewhere on Home (Now, Tonight, on-duty).
    var symbolName: String {
        switch self {
        case .morning: return "sunrise.fill"
        case .afternoon: return "sun.max.fill"
        case .evening: return "moon.stars.fill"
        }
    }

    /// `HubColor` token the view uses (ochre at sunrise, sage in the day,
    /// plum at dusk). Kept as a name so tests can check the mapping
    /// without SwiftUI.
    var accentName: String {
        switch self {
        case .morning: return "ochre"
        case .afternoon: return "sage"
        case .evening: return "plum"
        }
    }

    static func at(_ date: Date, calendar: Calendar = .current) -> HomeGreetingPeriod {
        switch calendar.component(.hour, from: date) {
        case 0..<12: return .morning
        case 12..<17: return .afternoon
        default: return .evening
        }
    }
}

/// The Home header's time-of-day greeting and, when we have one, the
/// person's first name — split onto two lines so a long name never wraps
/// the salutation ("Good" / "afternoon, …").
struct HomeGreeting: Equatable, Sendable {
    var salutation: String
    var firstName: String?
    var period: HomeGreetingPeriod

    var showsNameLine: Bool { firstName != nil }

    /// VoiceOver reads this as one phrase: "Good afternoon, Sam" or just
    /// "Good afternoon" when there is no name.
    var spoken: String {
        if let firstName { return "\(salutation), \(firstName)" }
        return salutation
    }

    static func salutation(at date: Date, calendar: Calendar = .current) -> String {
        HomeGreetingPeriod.at(date, calendar: calendar).salutation
    }

    /// First whitespace-separated token of a display name. Hyphenated given
    /// names stay in one piece. Blank values and the "Someone" fallback
    /// (used when a stored person is no longer in the profile) are treated
    /// as no name, so the salutation is shown alone at large size.
    static func firstName(from displayName: String?) -> String? {
        guard let displayName else { return nil }
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.caseInsensitiveCompare("Someone") == .orderedSame { return nil }
        guard let token = trimmed.split(whereSeparator: { $0.isWhitespace }).first else { return nil }
        let name = String(token)
        return name.isEmpty ? nil : name
    }

    static func make(
        displayName: String?,
        at date: Date = Date(),
        calendar: Calendar = .current
    ) -> HomeGreeting {
        let period = HomeGreetingPeriod.at(date, calendar: calendar)
        return HomeGreeting(
            salutation: period.salutation,
            firstName: firstName(from: displayName),
            period: period
        )
    }
}

/// Layout rules the Home header follows, kept here so tests can cover
/// short, long, and empty names at default and accessibility sizes
/// without rendering SwiftUI.
struct HomeGreetingLayout: Equatable, Sendable {
    var showsNameLine: Bool
    var stacksWeather: Bool
    var salutationIsLarge: Bool
    var nameLineLimit: Int
    var nameMinimumScaleFactor: Double

    /// The name shrinks to this fraction of large-title before the tail
    /// is truncated.
    static let nameLineLimit = 1
    static let nameMinimumScaleFactor = 0.7

    /// Weather and the mic sit beside the greeting at standard Dynamic
    /// Type sizes. They drop under it only at accessibility sizes, or in a
    /// very narrow column such as a 320pt iPad Split View / Slide Over —
    /// not on a regular iPhone (compact size class, 375–430pt), where
    /// stacking left a big empty gap beside the greeting.
    static let narrowWidthThreshold: Double = 320

    static func stacksWeather(accessibilitySize: Bool, availableWidth: Double? = nil) -> Bool {
        if accessibilitySize { return true }
        if let availableWidth, availableWidth <= narrowWidthThreshold { return true }
        return false
    }

    static func make(
        greeting: HomeGreeting,
        accessibilitySize: Bool,
        availableWidth: Double? = nil
    ) -> HomeGreetingLayout {
        HomeGreetingLayout(
            showsNameLine: greeting.showsNameLine,
            stacksWeather: stacksWeather(accessibilitySize: accessibilitySize, availableWidth: availableWidth),
            salutationIsLarge: !greeting.showsNameLine,
            nameLineLimit: nameLineLimit,
            nameMinimumScaleFactor: nameMinimumScaleFactor
        )
    }
}

// MARK: - Visual day scales (round 6)

/// A start/end pair placed on one of Home's horizontal day ribbons.
struct HomeTimeSpan: Equatable {
    var start: Date
    var end: Date
}

/// Pure layout math for Home's horizontal day ribbons — the schedule
/// ribbon and the baby's feeds/diapers/sleep strip. Kept free of SwiftUI
/// so it's covered by `HomeGreetingTests`.
enum HomeDayScale {
    /// The schedule ribbon's window: at least 7 AM–9 PM, widened to whole
    /// hours so every timed item and "now" fit.
    static func ribbonWindow(spans: [HomeTimeSpan], now: Date, calendar: Calendar) -> HomeTimeSpan {
        let day = calendar.startOfDay(for: now)
        let defaultStart = calendar.date(byAdding: .hour, value: 7, to: day) ?? day
        let defaultEnd = calendar.date(byAdding: .hour, value: 21, to: day) ?? day
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: day) ?? defaultEnd
        var start = min(defaultStart, now)
        var end = max(defaultEnd, now)
        for span in spans {
            start = min(start, max(span.start, day))
            end = max(end, min(span.end, dayEnd))
        }
        start = floorHour(start, calendar: calendar)
        let flooredEnd = floorHour(end, calendar: calendar)
        end = flooredEnd < end ? (calendar.date(byAdding: .hour, value: 1, to: flooredEnd) ?? end) : flooredEnd
        end = min(end, dayEnd)
        return HomeTimeSpan(start: start, end: max(end, start.addingTimeInterval(3600)))
    }

    /// Where `date` falls across `window`, clamped to 0...1.
    static func fraction(of date: Date, in window: HomeTimeSpan) -> Double {
        let length = window.end.timeIntervalSince(window.start)
        guard length > 0 else { return 0 }
        return min(max(date.timeIntervalSince(window.start) / length, 0), 1)
    }

    /// Greedy lanes so overlapping spans stack instead of drawing on top
    /// of each other; anything past `maxLanes` shares the last lane.
    /// Returned in the same order as `spans`.
    static func lanes(for spans: [HomeTimeSpan], maxLanes: Int = 3) -> [Int] {
        let order = spans.indices.sorted { spans[$0].start < spans[$1].start }
        var laneEnds: [Date] = []
        var result = Array(repeating: 0, count: spans.count)
        for index in order {
            let span = spans[index]
            if let free = laneEnds.firstIndex(where: { $0 <= span.start }) {
                laneEnds[free] = span.end
                result[index] = free
            } else if laneEnds.count < max(maxLanes, 1) {
                laneEnds.append(span.end)
                result[index] = laneEnds.count - 1
            } else {
                let last = laneEnds.count - 1
                laneEnds[last] = max(laneEnds[last], span.end)
                result[index] = last
            }
        }
        return result
    }

    /// Whole-hour tick marks every `every` hours inside `window`.
    static func hourMarks(in window: HomeTimeSpan, every: Int, calendar: Calendar) -> [Date] {
        guard every > 0 else { return [] }
        var marks: [Date] = []
        var cursor = floorHour(window.start, calendar: calendar)
        if cursor < window.start { cursor = calendar.date(byAdding: .hour, value: 1, to: cursor) ?? window.end }
        while cursor <= window.end {
            if calendar.component(.hour, from: cursor) % every == 0 { marks.append(cursor) }
            guard let next = calendar.date(byAdding: .hour, value: 1, to: cursor), next > cursor else { break }
            cursor = next
        }
        return marks
    }

    /// Total time the spans cover inside `window` (spans clipped to it).
    static func coveredSeconds(_ spans: [HomeTimeSpan], in window: HomeTimeSpan) -> TimeInterval {
        spans.reduce(0) { total, span in
            let start = max(span.start, window.start)
            let end = min(span.end, window.end)
            return total + max(0, end.timeIntervalSince(start))
        }
    }

    /// "3h 20m" / "45m" for a duration.
    static func durationText(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours)h" : "\(hours)h \(rest)m"
    }

    private static func floorHour(_ date: Date, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.year, .month, .day, .hour], from: date)
        return calendar.date(from: parts) ?? date
    }
}
