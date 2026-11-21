import Foundation

/// A handful of common read-only questions Ask can answer without any
/// model call — matched conservatively so an open-ended question still
/// falls through to the on-device model. Pure: Foundation only, no store
/// access, safe to call from any isolation context.
enum AskInstantIntent: Equatable {
    case nextEvent
    case todos
    case groceries
    case nextFeed
    case lastDiaper
    case lastSleep
}

enum AskInstantAnswers {
    /// Broad `.contains` matches for "next event" — safe to match anywhere
    /// in the phrase since none of these also name another intent (unlike
    /// "what's next"/"whats next"/"anything coming up", which need the
    /// narrower handling in `isNextEventMatch`).
    private static let nextEventBroadPhrases = [
        "next event", "what's my next appointment", "whats my next appointment"
    ]

    /// "what's next"/"whats next"/"anything coming up" only count as
    /// `.nextEvent` when followed by one of these (or nothing at all) —
    /// otherwise "what's next on the grocery list"/"what's next for dinner"
    /// would get swallowed by the loose, unrestricted match this used to be.
    private static let nextEventAllowedSuffixes = [
        "today", "on the schedule", "on my schedule", "on our schedule",
        "on the calendar", "on my calendar", "up", "for us"
    ]

    /// Any of these anywhere in the phrase means it's asking about a future
    /// horizon beyond today, not "what's next" on today's calendar — route
    /// to the on-device model instead of answering with today's next event.
    private static let nextEventHorizonPhrases = [
        "next week", "next month", "next year", "tomorrow", "weekend"
    ]

    private static func isNextEventMatch(_ folded: String) -> Bool {
        guard !nextEventHorizonPhrases.contains(where: { folded.contains($0) }) else { return false }
        if nextEventBroadPhrases.contains(where: { folded.contains($0) }) {
            return true
        }
        for prefix in ["what's next", "whats next", "anything coming up"] {
            if folded == prefix { return true }
            guard folded.hasPrefix(prefix + " ") else { continue }
            let suffix = String(folded.dropFirst(prefix.count + 1))
            return nextEventAllowedSuffixes.contains(suffix)
        }
        return false
    }

    private static let todosPhrases = [
        "what's due", "whats due", "what's due today", "whats due today",
        "my to-dos", "my todos", "what do i need to do",
        "to do list", "to-do list"
    ]

    private static let groceriesPhrases = [
        "what's on the grocery list", "whats on the grocery list",
        "grocery list", "what do we need from the store", "shopping list",
        "household goods"
    ]

    private static let nextFeedPhrases = [
        "when's the next feed", "whens the next feed", "when is the next feed",
        "next feeding", "next feed"
    ]

    private static let lastDiaperPhrases = [
        "last diaper", "when was the last diaper", "when was the last change", "last change"
    ]

    private static let lastSleepPhrases = ["last nap", "last sleep"]

    /// Nil for anything that isn't a conservative match, so open-ended
    /// questions ("plan a dinner for saturday") still go to the model.
    ///
    /// Every other intent is checked before `.nextEvent` — "what's next on
    /// the grocery list"/"what's next on my to-do list"/"what's next for
    /// dinner" all share the "what's next" opener `.nextEvent` used to
    /// intercept unconditionally, so those more specific intents have to
    /// win first; `isNextEventMatch` also narrows `.nextEvent` itself so a
    /// phrase none of the earlier intents claim still falls through to the
    /// model rather than defaulting to "today's next event".
    static func intent(for text: String, kidNames: [String] = []) -> AskInstantIntent? {
        let folded = fold(AskCommandParser.normalize(text))
        guard !folded.isEmpty else { return nil }
        let foldedKidNames = kidNames.map(fold).filter { !$0.isEmpty }

        if todosPhrases.contains(where: { folded.contains($0) }) {
            return .todos
        }
        if groceriesPhrases.contains(where: { folded.contains($0) }) {
            return .groceries
        }
        if nextFeedPhrases.contains(where: { folded.contains($0) }) {
            return .nextFeed
        }
        for name in foldedKidNames {
            if folded.contains("is \(name) eating next")
                || folded.contains("\(name)'s next feed")
                || folded.contains("\(name)' next feed")
                || folded.contains("\(name) next feed") {
                return .nextFeed
            }
        }
        if lastDiaperPhrases.contains(where: { folded.contains($0) }) {
            return .lastDiaper
        }
        if lastSleepPhrases.contains(where: { folded.contains($0) }) {
            return .lastSleep
        }
        for name in foldedKidNames {
            if folded.contains("is \(name) asleep")
                || folded.contains("has \(name) been asleep")
                || folded.contains("has \(name) been awake") {
                return .lastSleep
            }
        }
        if isNextEventMatch(folded) {
            return .nextEvent
        }
        return nil
    }

    /// Pure answer for the intents that don't need a store — `.todos` and
    /// `.groceries` are answered by the caller through `AskToolHost`
    /// instead, since they read live reminders data.
    static func answer(_ intent: AskInstantIntent, input: AskDailyBriefInput) -> String? {
        switch intent {
        case .nextEvent:
            return nextEventAnswer(input)
        case .nextFeed:
            return nextFeedAnswer(input)
        case .lastDiaper:
            return lastDiaperAnswer(input)
        case .lastSleep:
            return lastSleepAnswer(input)
        case .todos, .groceries:
            return nil
        }
    }

    private static func nextEventAnswer(_ input: AskDailyBriefInput) -> String? {
        guard let title = input.nextEventTitle?.nilIfBlank, let start = input.nextEventDate else {
            return "Nothing else on the calendar today."
        }
        return "Next up: \(title) at \(JackSummary.timeLabel(start, calendar: input.calendar))."
    }

    private static func nextFeedAnswer(_ input: AskDailyBriefInput) -> String? {
        guard let last = input.lastFeedDate else {
            return "No feeds logged yet."
        }
        guard let interval = input.typicalFeedInterval else {
            return "Last feed was \(relative(from: last, to: input.now))."
        }
        let next = last.addingTimeInterval(interval)
        if next <= input.now {
            let agoText = JackDashboardData.intervalText(input.now.timeIntervalSince(last))
            return "A feed is due — last one was \(agoText) ago."
        }
        let time = JackSummary.timeLabel(next, calendar: input.calendar)
        return "Next feed around \(time) (about every \(JackDashboardData.intervalText(interval)))."
    }

    private static func lastDiaperAnswer(_ input: AskDailyBriefInput) -> String? {
        guard let last = input.lastDiaperDate else {
            return "No diapers logged yet."
        }
        return "Last diaper was \(relative(from: last, to: input.now))."
    }

    private static func lastSleepAnswer(_ input: AskDailyBriefInput) -> String? {
        guard let since = input.sleepSince else {
            return "No sleep logged yet."
        }
        let name = input.trimmedKidName ?? "They"
        let duration = JackDashboardData.intervalText(input.now.timeIntervalSince(since))
        return input.isAsleep ? "\(name) has been asleep \(duration)." : "\(name) has been awake \(duration)."
    }

    /// `JackSummary.shortTimeSince` reads "Just now"/"Yesterday" with a
    /// capital letter; lowercased here so it sits mid-sentence.
    private static func relative(from start: Date, to now: Date) -> String {
        let text = JackSummary.shortTimeSince(from: start, to: now)
        return text.prefix(1).lowercased() + text.dropFirst()
    }

    private static func fold(_ text: String) -> String {
        text.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
    }
}
