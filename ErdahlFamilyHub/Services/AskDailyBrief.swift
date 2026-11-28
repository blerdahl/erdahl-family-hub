import Foundation

/// Plain-value inputs for `AskDailyBrief` / `AskDayTiles`, gathered on the
/// main actor by `AskView` from `JackStore`/`JackNativeLogStore`/
/// `ReminderStore`/`CalendarStore`/`FamilyProfileStore` and handed here as
/// plain data — nothing in this type touches a store, so the phrasing below
/// stays unit-testable without any of them. `calendar` carries the locale
/// used for clock-time formatting (`JackSummary.timeLabel`), so tests can
/// pin both at once.
struct AskDailyBriefInput {
    var now: Date
    var calendar: Calendar
    /// The household person's first name, when one's been set in Settings.
    var userFirstName: String?
    /// The child's name when the household has exactly one child (or when
    /// the input describes a single child's state); nil with several children,
    /// whose state travels in `AskKidFacts` instead of here.
    var kidName: String?
    /// How many children the household has. With more than one, the starter
    /// chips ask about every child instead of naming one.
    var kidCount: Int
    var lastFeedDate: Date?
    /// Median gap between recent feeds from `AskFeedStats.typicalInterval`,
    /// or nil when there isn't enough clean data to say.
    var typicalFeedInterval: TimeInterval?
    var feedsToday: Int
    var isAsleep: Bool
    /// When asleep, the time the current sleep started; when awake, the time
    /// the last sleep ended. `nil` when neither is known.
    var sleepSince: Date?
    /// Every diaper logged today (a "both" counts once here).
    var diapersToday: Int
    /// When the most recent diaper (any kid) was logged, or nil when none.
    var lastDiaperDate: Date?
    var todosDueToday: Int
    var todosOverdue: Int
    /// Titles of the most pressing open to-dos (overdue first, then due
    /// today), already sorted by the caller.
    var topTodoTitles: [String]
    var nextEventTitle: String?
    var nextEventDate: Date?
    /// Timed events still ahead today, including `nextEvent`.
    var eventsRemainingToday: Int
    var groceryCount: Int

    init(
        now: Date,
        calendar: Calendar,
        userFirstName: String? = nil,
        kidName: String? = nil,
        kidCount: Int = 0,
        lastFeedDate: Date? = nil,
        typicalFeedInterval: TimeInterval? = nil,
        feedsToday: Int = 0,
        isAsleep: Bool = false,
        sleepSince: Date? = nil,
        diapersToday: Int = 0,
        lastDiaperDate: Date? = nil,
        todosDueToday: Int = 0,
        todosOverdue: Int = 0,
        topTodoTitles: [String] = [],
        nextEventTitle: String? = nil,
        nextEventDate: Date? = nil,
        eventsRemainingToday: Int = 0,
        groceryCount: Int = 0
    ) {
        self.now = now
        self.calendar = calendar
        self.userFirstName = userFirstName
        self.kidName = kidName
        self.kidCount = kidCount
        self.lastFeedDate = lastFeedDate
        self.typicalFeedInterval = typicalFeedInterval
        self.feedsToday = feedsToday
        self.isAsleep = isAsleep
        self.sleepSince = sleepSince
        self.diapersToday = diapersToday
        self.lastDiaperDate = lastDiaperDate
        self.todosDueToday = todosDueToday
        self.todosOverdue = todosOverdue
        self.topTodoTitles = topTodoTitles
        self.nextEventTitle = nextEventTitle
        self.nextEventDate = nextEventDate
        self.eventsRemainingToday = eventsRemainingToday
        self.groceryCount = groceryCount
    }

    /// The trimmed kid name, or nil when there's no kid (or a blank one).
    var trimmedKidName: String? {
        let trimmed = kidName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Builds the Ask tab's one-line assistant headline and its family-wide
/// starter suggestions — deterministic templates over real app data, never
/// a network call. Pure on purpose, so `AskDailyBriefTests` can exercise
/// every boundary without spinning up any store.
enum AskDailyBrief {
    /// A time-of-day greeting, with the person's name folded in when one's
    /// known — e.g. "Good afternoon, Sam!" or plain "Good evening!"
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

    /// How soon an event has to start to beat "due today" as the nudge.
    static let soonEventWindow: TimeInterval = 60 * 60

    /// The single most useful nudge for right now, or "Here's your day."
    /// Priority: overdue to-dos, an event starting within the hour, to-dos
    /// due today. One short sentence — the cards below carry the detail.
    static func nudge(_ input: AskDailyBriefInput) -> String {
        if input.todosOverdue > 0 {
            return input.todosOverdue == 1 ? "1 to-do is overdue." : "\(input.todosOverdue) to-dos are overdue."
        }
        if let title = input.nextEventTitle?.nilIfBlank,
           let start = input.nextEventDate,
           start > input.now,
           start.timeIntervalSince(input.now) <= soonEventWindow {
            return "\(title) starts at \(JackSummary.timeLabel(start, calendar: input.calendar))."
        }
        if input.todosDueToday > 0 {
            return input.todosDueToday == 1 ? "1 to-do is due today." : "\(input.todosDueToday) to-dos are due today."
        }
        return "Here's your day."
    }

    /// Greeting plus one nudge — e.g. "Good afternoon, Sam! 1 to-do is
    /// overdue." Never a paragraph.
    static func headline(_ input: AskDailyBriefInput) -> String {
        "\(greeting(for: input.now, calendar: input.calendar, name: input.userFirstName)) \(nudge(input))"
    }

    /// Starter chips balanced across the whole family — calendar, to-dos,
    /// groceries and the kid — each only when there's something behind it.
    /// Every phrase is answered instantly: either `AskCommandParser` or
    /// `AskInstantAnswers` recognizes it, so picking a chip never waits on
    /// the on-device model.
    static func suggestions(_ input: AskDailyBriefInput, limit: Int = 3) -> [String] {
        var chips = ["What's on today?"]
        if input.todosOverdue > 0 {
            chips.append("What's overdue?")
        } else if input.todosDueToday > 0 {
            chips.append("What's due today?")
        }
        if input.groceryCount > 0 {
            chips.append("What's on the grocery list?")
        }
        if let kid = input.trimmedKidName {
            chips.append("When's \(kid)'s next feed?")
        } else if input.kidCount > 1 {
            chips.append("When did each kid last eat?")
        }
        return Array(chips.prefix(max(0, limit)))
    }

    static func pluralize(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)\(count == 1 ? "" : "s")"
    }

    /// One short line under the nudge summarizing the day across the whole
    /// family — events left, pressing to-dos, the grocery count, and the
    /// selected kid's last feed — each only when there's something to say.
    /// At most four parts; nil when there's nothing at all.
    static func dayLine(_ input: AskDailyBriefInput) -> String? {
        var parts: [String] = []
        if input.eventsRemainingToday > 0 {
            parts.append(pluralize(input.eventsRemainingToday, "event") + " left")
        }
        let pressingTodos = max(0, input.todosOverdue) + max(0, input.todosDueToday)
        if pressingTodos > 0 {
            parts.append(pluralize(pressingTodos, "to-do") + " due")
        }
        if input.groceryCount > 0 {
            parts.append(input.groceryCount == 1 ? "1 grocery" : "\(input.groceryCount) groceries")
        }
        if let last = input.lastFeedDate {
            let since = JackSummary.shortTimeSince(from: last, to: input.now)
            parts.append("Fed \(since.prefix(1).lowercased() + since.dropFirst())")
        }
        guard !parts.isEmpty else { return nil }
        return parts.prefix(4).joined(separator: " · ")
    }

    /// A compact "Facts:" block the on-device model reads before the
    /// question, so it doesn't need a tool-call round trip for read-only
    /// questions — just the handful of facts it might need, each list
    /// clipped to its first 6 items, the whole thing capped around 700
    /// characters so the prompt stays small.
    static func modelFacts(
        _ input: AskDailyBriefInput,
        todoTitles: [String],
        groceryTitles: [String],
        pantryTitles: [String],
        eventLines: [String],
        kids: [AskKidFacts] = []
    ) -> String {
        var lines = ["Facts:", "Now: \(nowLine(input))"]
        if let next = eventLines.first {
            lines.append("Next: \(next)")
        }
        if !todoTitles.isEmpty {
            lines.append("To-dos: " + todoTitles.prefix(6).joined(separator: ", "))
        }
        if !groceryTitles.isEmpty {
            lines.append("Groceries: " + groceryTitles.prefix(6).joined(separator: ", "))
        }
        if !pantryTitles.isEmpty {
            lines.append("Pantry: " + pantryTitles.prefix(6).joined(separator: ", "))
        }
        // Every child, not one selected child: one line each, so the model can
        // answer "when did each kid last eat" or "how did Sam sleep" from facts.
        if !kids.isEmpty {
            let household = String(lines.joined(separator: "\n").prefix(700))
            let kidLines = kids.prefix(6).map { kid in
                "Kid " + String(kid.factsLine(now: input.now, calendar: input.calendar).prefix(320))
            }
            return ([household] + kidLines).joined(separator: "\n")
        }
        if let kid = input.trimmedKidName {
            lines.append("Kid \(kid): \(kidFactsLine(input))")
        }
        return String(lines.joined(separator: "\n").prefix(700))
    }

    private static let weekdayAbbreviations = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    private static func nowLine(_ input: AskDailyBriefInput) -> String {
        let index = input.calendar.component(.weekday, from: input.now) - 1
        let time = JackSummary.timeLabel(input.now, calendar: input.calendar)
        guard weekdayAbbreviations.indices.contains(index) else { return time }
        return "\(weekdayAbbreviations[index]) \(time)"
    }

    private static func kidFactsLine(_ input: AskDailyBriefInput) -> String {
        var parts: [String] = []
        if let last = input.lastFeedDate {
            parts.append("last feed \(JackSummary.shortTimeSince(from: last, to: input.now))")
        }
        if let since = input.sleepSince {
            parts.append(input.isAsleep
                ? "asleep since \(JackSummary.timeLabel(since, calendar: input.calendar))"
                : "awake since \(JackSummary.timeLabel(since, calendar: input.calendar))")
        }
        parts.append("\(input.diapersToday) diapers today")
        return parts.joined(separator: ", ")
    }
}

/// One glanceable tile in Ask's "Your day" grid.
struct AskDayTile: Identifiable, Equatable {
    enum Kind: String, Equatable {
        case schedule
        case todos
        case kid
        case groceries
    }

    /// `attention` = amber (something overdue), `calm` = sage (all clear),
    /// `neutral` = the section's own tint.
    enum Tone: Equatable {
        case neutral
        case attention
        case calm
    }

    var kind: Kind
    var title: String
    var systemImage: String
    var primary: String
    var secondary: String
    var tone: Tone

    var id: Kind { kind }
}

/// Pure builder for the "Your day" tiles: Schedule, To-dos, the selected
/// kid (only when there is one), and Groceries — in that order.
enum AskDayTiles {
    static func make(_ input: AskDailyBriefInput) -> [AskDayTile] {
        var tiles = [schedule(input), todos(input)]
        if let kid = kid(input) {
            tiles.append(kid)
        }
        tiles.append(groceries(input))
        return tiles
    }

    static func schedule(_ input: AskDailyBriefInput) -> AskDayTile {
        guard let title = input.nextEventTitle?.nilIfBlank, let start = input.nextEventDate else {
            return AskDayTile(
                kind: .schedule,
                title: "Schedule",
                systemImage: "calendar",
                primary: "Free",
                secondary: "Nothing else on the calendar today",
                tone: .calm
            )
        }
        let more = max(0, input.eventsRemainingToday - 1)
        let secondary = more > 0 ? "\(title) · \(more) more today" : title
        return AskDayTile(
            kind: .schedule,
            title: "Schedule",
            systemImage: "calendar",
            primary: JackSummary.timeLabel(start, calendar: input.calendar),
            secondary: secondary,
            tone: .neutral
        )
    }

    static func todos(_ input: AskDailyBriefInput) -> AskDayTile {
        let overdue = max(0, input.todosOverdue)
        let today = max(0, input.todosDueToday)
        guard overdue + today > 0 else {
            return AskDayTile(
                kind: .todos,
                title: "To-dos",
                systemImage: "checklist",
                primary: "All clear",
                secondary: "Nothing due today",
                tone: .calm
            )
        }
        let primary: String
        if overdue > 0 && today > 0 {
            primary = "\(overdue) overdue · \(today) today"
        } else if overdue > 0 {
            primary = "\(overdue) overdue"
        } else {
            primary = "\(today) due today"
        }
        let titles = input.topTodoTitles.compactMap(\.nilIfBlank).prefix(2)
        let secondary = titles.isEmpty ? AskDailyBrief.pluralize(overdue + today, "to-do") + " to go" : titles.joined(separator: ", ")
        return AskDayTile(
            kind: .todos,
            title: "To-dos",
            systemImage: "checklist",
            primary: primary,
            secondary: secondary,
            tone: overdue > 0 ? .attention : .neutral
        )
    }

    static func kid(_ input: AskDailyBriefInput) -> AskDayTile? {
        guard let name = input.trimmedKidName else { return nil }
        var parts: [String] = []
        if input.isAsleep {
            parts.append("Asleep now")
        } else if let last = input.lastFeedDate {
            let since = JackSummary.shortTimeSince(from: last, to: input.now)
            // "Just now"/"Yesterday" read mid-sentence here, so lowercase
            // the first letter ("Fed just now", "Fed yesterday", "Fed 1h ago").
            parts.append("Fed \(since.prefix(1).lowercased() + since.dropFirst())")
        }
        parts.append(AskDailyBrief.pluralize(input.diapersToday, "diaper"))
        return AskDayTile(
            kind: .kid,
            title: name,
            systemImage: "figure.and.child.holdinghands",
            primary: "\(AskDailyBrief.pluralize(input.feedsToday, "feed")) today",
            secondary: parts.joined(separator: " · "),
            tone: .neutral
        )
    }

    static func groceries(_ input: AskDailyBriefInput) -> AskDayTile {
        guard input.groceryCount > 0 else {
            return AskDayTile(
                kind: .groceries,
                title: "Groceries",
                systemImage: "cart.fill",
                primary: "All set",
                secondary: "List is empty",
                tone: .calm
            )
        }
        return AskDayTile(
            kind: .groceries,
            title: "Groceries",
            systemImage: "cart.fill",
            primary: AskDailyBrief.pluralize(input.groceryCount, "item"),
            secondary: "On the store list",
            tone: .neutral
        )
    }
}

/// Sanity-checked feed stats for Ask. Sparse or test data (two feeds two
/// days apart) used to read as "usually every ~43 hr"; these helpers drop
/// overnight/missing-log gaps and duplicate taps, and return nil unless
/// there's enough clean data to say anything at all.
enum AskFeedStats {
    static let lookbackDays = 7
    static let maxInterval: TimeInterval = 8 * 60 * 60
    static let minInterval: TimeInterval = 15 * 60
    static let minimumIntervals = 3
    static let minimumPriorDays = 3

    /// Median gap between consecutive feeds in the last `lookbackDays`,
    /// ignoring gaps over 8 hours or under 15 minutes. Nil with fewer than
    /// three usable gaps.
    static func typicalInterval(feedDates: [Date], now: Date, calendar: Calendar) -> TimeInterval? {
        let today = calendar.startOfDay(for: now)
        let windowStart = calendar.date(byAdding: .day, value: -(lookbackDays - 1), to: today)
            ?? today.addingTimeInterval(-Double(lookbackDays - 1) * 86_400)
        let sorted = feedDates.filter { $0 >= windowStart && $0 <= now }.sorted()
        guard sorted.count >= 2 else { return nil }
        var gaps: [TimeInterval] = []
        for index in 1..<sorted.count {
            let gap = sorted[index].timeIntervalSince(sorted[index - 1])
            if gap >= minInterval && gap <= maxInterval {
                gaps.append(gap)
            }
        }
        guard gaps.count >= minimumIntervals else { return nil }
        let ordered = gaps.sorted()
        let middle = ordered.count / 2
        if ordered.count % 2 == 0 {
            return (ordered[middle - 1] + ordered[middle]) / 2
        }
        return ordered[middle]
    }

    /// Typical feeds per day from `dayCounts` (oldest → newest, the last
    /// entry being today, which is excluded). Needs at least three earlier
    /// days with feeds, and a plausible result (1...20); nil otherwise.
    static func typicalDailyCount(dayCounts: [Int]) -> Int? {
        guard dayCounts.count >= 2 else { return nil }
        let prior = dayCounts.dropLast().filter { $0 > 0 }
        guard prior.count >= minimumPriorDays else { return nil }
        let average = Double(prior.reduce(0, +)) / Double(prior.count)
        let rounded = Int(average.rounded())
        guard (1...20).contains(rounded) else { return nil }
        return rounded
    }
}
