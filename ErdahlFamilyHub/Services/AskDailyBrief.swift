import Foundation

/// Plain-value inputs for `AskDailyBrief`, gathered on the main actor by
/// `AskView` from `JackStore`/`JackNativeLogStore`/`ReminderStore`/
/// `CalendarStore`/`FamilyProfileStore` and handed here as plain data —
/// nothing in this type touches a store, so the phrasing below stays
/// unit-testable without any of them. `calendar` carries the locale used for
/// clock-time formatting (`JackSummary.timeLabel`), so tests can pin both at
/// once.
struct AskDailyBriefInput {
    var now: Date
    var calendar: Calendar
    /// The household person's first name, when one's been set in Settings.
    var userFirstName: String?
    /// The selected kid's name, when there is one.
    var kidName: String?
    var lastFeedDate: Date?
    /// Median gap between recent feeds, the same window
    /// `JackDashboardData.averageFeedInterval` already computes.
    var typicalFeedInterval: TimeInterval?
    /// Only mentioned when it's still in the future relative to `now`.
    var nextFeedDate: Date?
    var feedsToday: Int
    var isAsleep: Bool
    /// When asleep, the time the current sleep started; when awake, the time
    /// the last sleep ended. `nil` when neither is known.
    var sleepSince: Date?
    var wetDiapersToday: Int
    var dirtyDiapersToday: Int
    var todosDueToday: Int
    var todosOverdue: Int
    var nextEventTitle: String?
    var nextEventDate: Date?
    var groceryCount: Int

    init(
        now: Date,
        calendar: Calendar,
        userFirstName: String? = nil,
        kidName: String? = nil,
        lastFeedDate: Date? = nil,
        typicalFeedInterval: TimeInterval? = nil,
        nextFeedDate: Date? = nil,
        feedsToday: Int = 0,
        isAsleep: Bool = false,
        sleepSince: Date? = nil,
        wetDiapersToday: Int = 0,
        dirtyDiapersToday: Int = 0,
        todosDueToday: Int = 0,
        todosOverdue: Int = 0,
        nextEventTitle: String? = nil,
        nextEventDate: Date? = nil,
        groceryCount: Int = 0
    ) {
        self.now = now
        self.calendar = calendar
        self.userFirstName = userFirstName
        self.kidName = kidName
        self.lastFeedDate = lastFeedDate
        self.typicalFeedInterval = typicalFeedInterval
        self.nextFeedDate = nextFeedDate
        self.feedsToday = feedsToday
        self.isAsleep = isAsleep
        self.sleepSince = sleepSince
        self.wetDiapersToday = wetDiapersToday
        self.dirtyDiapersToday = dirtyDiapersToday
        self.todosDueToday = todosDueToday
        self.todosOverdue = todosOverdue
        self.nextEventTitle = nextEventTitle
        self.nextEventDate = nextEventDate
        self.groceryCount = groceryCount
    }
}

/// Builds the Ask tab's "assistant" greeting and daily-brief sentences —
/// deterministic templates over real app data, never a network call. Pure
/// and `nonisolated` on purpose, so `AskDailyBriefTests` can exercise every
/// boundary without spinning up any store; `AskView` gathers the inputs on
/// the main actor and passes them in as plain values.
enum AskDailyBrief {
    /// A time-of-day greeting, with the person's name folded in when one's
    /// known — e.g. "Good afternoon, Jordyn!" or plain "Good evening!"
    /// otherwise. Boundaries: morning starts at 5am, afternoon at noon,
    /// evening at 5pm, and anything from 9pm to 5am reads as a quieter
    /// "Hi there!" rather than claiming it's a particular time of night.
    static func greeting(for date: Date, calendar: Calendar = .current, name: String? = nil) -> String {
        let hour = calendar.component(.hour, from: date)
        let base: String
        switch hour {
        case 5..<12: base = "Good morning"
        case 12..<17: base = "Good afternoon"
        case 17..<21: base = "Good evening"
        default: base = "Hi there"
        }
        let trimmedName = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmedName.isEmpty else { return "\(base)!" }
        return "\(base), \(trimmedName)!"
    }

    /// Short natural-language sentences summarizing the day, one topic per
    /// sentence, each present only when `input` actually has the data for
    /// it — a missing kid or empty log quietly drops that sentence rather
    /// than guessing or printing a placeholder.
    static func brief(_ input: AskDailyBriefInput) -> [String] {
        [
            feedSentence(input),
            sleepSentence(input),
            diaperSentence(input),
            todosSentence(input),
            eventSentence(input),
            groceriesSentence(input)
        ].compactMap { $0 }
    }

    // MARK: - Sentences

    private static func feedSentence(_ input: AskDailyBriefInput) -> String? {
        guard let lastFeedDate = input.lastFeedDate else { return nil }
        var parts = ["\(kidLabel(input.kidName)) last ate \(lowercasedFirst(JackSummary.timeSince(from: lastFeedDate, to: input.now)))"]
        if input.feedsToday > 0 {
            parts.append("\(pluralize(input.feedsToday, "feed")) today")
        }
        if let typical = input.typicalFeedInterval, typical > 0 {
            parts.append("usually every ~\(JackDashboardData.intervalText(typical))")
        }
        if let next = input.nextFeedDate, next > input.now {
            parts.append("next feed around \(JackSummary.timeLabel(next, calendar: input.calendar))")
        }
        return parts.joined(separator: ", ") + "."
    }

    private static func sleepSentence(_ input: AskDailyBriefInput) -> String? {
        guard let sleepSince = input.sleepSince else { return nil }
        let name = kidLabel(input.kidName)
        if input.isAsleep {
            let duration = input.now.timeIntervalSince(sleepSince)
            guard duration >= 60 else { return "\(name) just fell asleep." }
            return "\(name) has been asleep for \(JackDashboardData.intervalText(duration))."
        }
        return "\(name) has been awake since \(JackSummary.timeLabel(sleepSince, calendar: input.calendar))."
    }

    private static func diaperSentence(_ input: AskDailyBriefInput) -> String? {
        var parts: [String] = []
        if input.wetDiapersToday > 0 { parts.append(pluralize(input.wetDiapersToday, "wet diaper")) }
        if input.dirtyDiapersToday > 0 { parts.append(pluralize(input.dirtyDiapersToday, "dirty diaper")) }
        guard !parts.isEmpty else { return nil }
        return "\(kidLabel(input.kidName)) has had \(parts.joined(separator: " and ")) today."
    }

    private static func todosSentence(_ input: AskDailyBriefInput) -> String? {
        var parts: [String] = []
        if input.todosOverdue > 0 { parts.append("\(pluralize(input.todosOverdue, "to-do")) overdue") }
        if input.todosDueToday > 0 { parts.append("\(pluralize(input.todosDueToday, "to-do")) due today") }
        guard !parts.isEmpty else { return nil }
        return "You have \(parts.joined(separator: " and "))."
    }

    private static func eventSentence(_ input: AskDailyBriefInput) -> String? {
        guard let title = input.nextEventTitle?.nilIfBlank, let date = input.nextEventDate else { return nil }
        return "Next up: \(title) at \(JackSummary.timeLabel(date, calendar: input.calendar))."
    }

    private static func groceriesSentence(_ input: AskDailyBriefInput) -> String? {
        guard input.groceryCount > 0 else { return nil }
        return "The store list has \(pluralize(input.groceryCount, "item")) waiting."
    }

    // MARK: - Helpers

    private static func kidLabel(_ name: String?) -> String {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "The baby" : trimmed
    }

    private static func pluralize(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)\(count == 1 ? "" : "s")"
    }

    /// Lowercases just the first character, for splicing a sentence-case
    /// fragment like `JackSummary.timeSince`'s "Just now"/"Yesterday" into
    /// the middle of a sentence instead of after a period.
    private static func lowercasedFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.lowercased() + text.dropFirst()
    }
}
