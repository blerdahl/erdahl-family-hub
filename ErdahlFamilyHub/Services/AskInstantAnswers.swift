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
    private static let nextEventPhrases = [
        "what's next", "whats next", "next event",
        "what's my next appointment", "whats my next appointment",
        "anything coming up"
    ]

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
    static func intent(for text: String, kidNames: [String] = []) -> AskInstantIntent? {
        let folded = fold(AskCommandParser.normalize(text))
        guard !folded.isEmpty else { return nil }
        let foldedKidNames = kidNames.map(fold).filter { !$0.isEmpty }

        if nextEventPhrases.contains(where: { folded.contains($0) }) {
            return .nextEvent
        }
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
