import Foundation

/// What an Ask answer was about, detected from the question text itself —
/// independent of whether the on-device model or `AskCommandParser` produced
/// the reply — so both paths can attach the same rich card and the same
/// follow-up chips.
enum AskCardTopic: Equatable {
    case feed
    case sleep
    case diaper
    case groceries
    case todos
    case schedule

    private static let feedWords = ["feed", "fed", "eat", "ate", "bottle", "nurse"]
    private static let sleepWords = ["sleep", "slept", "nap", "bedtime"]
    private static let diaperWords = ["diaper", "poop", "poo", "pee", "wet"]
    private static let groceryWords = ["grocery", "groceries", "pantry", "shopping list", "store"]
    private static let todoWords = ["to-do", "todo", "to do", "task", "overdue", "chore"]
    private static let scheduleWords = ["schedule", "calendar", "event", "agenda", "week look", "today look", "what's on"]

    static func detect(in text: String) -> AskCardTopic? {
        let folded = AskCommandParser.normalize(text).folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        if feedWords.contains(where: { folded.contains($0) }) { return .feed }
        if sleepWords.contains(where: { folded.contains($0) }) { return .sleep }
        if diaperWords.contains(where: { folded.contains($0) }) { return .diaper }
        if groceryWords.contains(where: { folded.contains($0) }) { return .groceries }
        if todoWords.contains(where: { folded.contains($0) }) { return .todos }
        if scheduleWords.contains(where: { folded.contains($0) }) { return .schedule }
        return nil
    }
}

/// Short disclaimer shown under an Ask reply whose question touched
/// anything health-adjacent — feeds/amounts, sleep as care, a diaper that
/// reads as a health concern, medicine, fever, vaccines, solids/allergens,
/// growth, or an "is this normal" question. Never shown for a plain
/// grocery, to-do, or schedule reply. Applied the same way to a full-chat
/// answer and a fallback command-parser answer, since both call
/// `AskView.attachCardIfNeeded` with the same question text.
enum AskHealthDisclaimer {
    static let text = "General guidance, not medical advice. For concerns, contact the pediatrician — or call 911 for an emergency."

    private static let healthWords = [
        "medicine", "medication", "dose", "dosage", "tylenol", "motrin", "acetaminophen", "ibuprofen",
        "fever", "temperature", "sick", "cough", "cold",
        "vaccine", "vaccination", "shot", "immuniz",
        "solid", "allergen", "allergy", "peanut", "reaction",
        "growth", "percentile", "head circumference",
        "is this normal", "is that normal", "is it normal", "normal for", "worried", "concern"
    ]

    private static let diaperHealthWords = ["rash", "blood", "bloody", "diarrhea", "constipat", "mucus", "green"]

    static func applies(question: String, topic: AskCardTopic?) -> Bool {
        let folded = fold(question)
        if healthWords.contains(where: { folded.contains($0) }) { return true }
        switch topic {
        case .feed, .sleep:
            return true
        case .diaper:
            return diaperHealthWords.contains { folded.contains($0) }
        case .groceries, .todos, .schedule, nil:
            return false
        }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}

/// One stat tile's worth of data for a rich Ask answer card. The tint comes
/// from the card's own topic rather than being stored here, so this stays a
/// plain, UI-agnostic value.
struct AskStatTile: Equatable {
    var systemImage: String
    var value: String
    var label: String
}

/// One row of a grocery/to-do/schedule list preview.
struct AskListRow: Equatable, Identifiable {
    var id: String
    var title: String
    var subtitle: String?
}

/// One bar/point in a 7-day feed or sleep chart. `series` distinguishes
/// sleep's "Day"/"Night" bars; a feed chart uses a single series.
struct AskChartPoint: Equatable, Identifiable {
    var id: String
    var date: Date
    var value: Double
    var series: String
}

/// A rich visual answer to go alongside an Ask reply's text, built from the
/// same live household data `AskToolHost`'s plain-text replies read from.
enum AskAnswerCard: Equatable {
    case feed(stats: [AskStatTile], chart: [AskChartPoint])
    case sleep(stats: [AskStatTile], chart: [AskChartPoint])
    case diaper(stats: [AskStatTile])
    case groceries(stats: [AskStatTile], rows: [AskListRow])
    case todos(stats: [AskStatTile], rows: [AskListRow])
    case schedule(stats: [AskStatTile], rows: [AskListRow])
}

/// Contextual chip phrases for the Ask composer: starters for the empty
/// state, and follow-ups keyed off whatever the previous answer was about.
/// Every phrase that names the child reads `kidName` rather than a literal
/// name; with more than one child it asks about every child instead.
enum AskSuggestions {
    /// Starters read like something you'd actually say to an assistant —
    /// a mix of questions and quick actions across the same topics the
    /// quick-log bar covers, so the empty state shows Ask can both answer
    /// and do things — the "do-everything" request.
    static func starters(kidName: String, kidCount: Int = 1) -> [String] {
        let name = childName(kidName)
        let sleepQuestion = kidCount > 1 ? "How has sleep been this week?" : "How has \(name)'s sleep been this week?"
        return [
            sleepQuestion,
            "When should the next feed be?",
            "What do we need from the store?",
            "What's on today?",
            "Log a wet diaper"
        ]
    }

    static func followUps(after topic: AskCardTopic?, kidName: String, kidCount: Int = 1) -> [String] {
        // With several children there's no one name to put in a chip: ask
        // about every child at once.
        let name = kidCount > 1 ? "each kid" : childName(kidName)
        switch topic {
        case .feed:
            return ["Log a feed", "Start sleep", "When was the last diaper?"]
        case .sleep:
            return ["Start sleep", "Stop sleep", "When did \(name) last eat?"]
        case .diaper:
            return ["Log a diaper", "When did \(name) last eat?", "When was the last nap?"]
        case .groceries:
            return ["Add milk to groceries", "What's overdue?", "What's this week look like?"]
        case .todos:
            return ["Remind me to pump at 3", "What's on the grocery list?", "What's this week look like?"]
        case .schedule:
            return ["Add pediatrician Thursday 10am", "What's overdue?", "What's on the grocery list?"]
        case nil:
            return starters(kidName: kidName, kidCount: kidCount)
        }
    }

    private static func childName(_ kidName: String) -> String {
        let trimmed = kidName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == "Child" ? "the baby" : trimmed
    }
}

/// Builds `AskAnswerCard`s from the same stores `AskToolHost`'s plain-text
/// replies already read, respecting the same first-kid-vs-native rule
/// `jackSummary()` and `SleepSection` use: only the family's first kid reads
/// `jack`'s cached events, every other kid reads only its own native log.
extension AskToolHost {
    func answerCard(for topic: AskCardTopic) -> AskAnswerCard? {
        switch topic {
        case .feed: return feedAnswerCard()
        case .sleep: return sleepAnswerCard()
        case .diaper: return diaperAnswerCard()
        case .groceries: return groceriesAnswerCard()
        case .todos: return todosAnswerCard()
        case .schedule: return scheduleAnswerCard()
        }
    }

    private func usesFirstKidEvents(_ kidID: String) -> Bool {
        familyProfile.isFirstKid(kidID)
    }

    private func feedAnswerCard() -> AskAnswerCard? {
        guard let kidID = familyProfile.selectedKid?.id else { return nil }
        let events = usesFirstKidEvents(kidID) ? jack.feedEvents : nativeLog.feedEvents(forKidID: kidID)
        guard !events.isEmpty else { return nil }
        let now = jack.clock()
        let calendar = jack.calendar
        let today = calendar.startOfDay(for: now)
        var stats: [AskStatTile] = []
        if let last = events.max(by: { $0.start < $1.start }) {
            stats.append(AskStatTile(systemImage: "clock.fill", value: JackSummary.timeSince(from: last.start, to: now), label: "Since last feed"))
        }
        let todayCount = events.filter { calendar.isDate($0.start, inSameDayAs: today) }.count
        stats.append(AskStatTile(systemImage: "fork.knife", value: "\(todayCount)", label: "Feeds today"))
        let chart = dailyCounts(events.map(\.start), calendar: calendar, today: today, series: "Feeds")
        return .feed(stats: stats, chart: chart)
    }

    private func sleepAnswerCard() -> AskAnswerCard? {
        guard let kidID = familyProfile.selectedKid?.id else { return nil }
        let pattern: JackSleepPatternData?
        if usesFirstKidEvents(kidID) {
            pattern = jack.sleepPattern
        } else {
            pattern = JackSleepPatternData.make(sleeps: nativeLog.sleepEvents(forKidID: kidID), now: jack.clock(), calendar: jack.calendar)
        }
        guard let pattern, pattern.hasData else { return nil }
        var stats: [AskStatTile] = []
        if let naps = pattern.typicalNapsPerDayText {
            stats.append(AskStatTile(systemImage: "sun.max.fill", value: naps, label: "naps/day"))
        }
        if let night = pattern.typicalNightText {
            stats.append(AskStatTile(systemImage: "moon.stars.fill", value: night, label: "night sleep"))
        }
        if let bedtime = pattern.typicalBedtimeText {
            stats.append(AskStatTile(systemImage: "bed.double.fill", value: bedtime, label: "bedtime"))
        }
        let chart = pattern.sleepBars.map { AskChartPoint(id: $0.id, date: $0.start, value: $0.minutes, series: $0.type) }
        return .sleep(stats: stats, chart: chart)
    }

    private func diaperAnswerCard() -> AskAnswerCard? {
        guard let kidID = familyProfile.selectedKid?.id else { return nil }
        let events = usesFirstKidEvents(kidID) ? jack.diaperEvents : nativeLog.diaperEvents(forKidID: kidID)
        guard !events.isEmpty else { return nil }
        let now = jack.clock()
        let calendar = jack.calendar
        let today = calendar.startOfDay(for: now)
        var stats: [AskStatTile] = []
        if let last = events.max(by: { $0.start < $1.start }) {
            stats.append(AskStatTile(systemImage: "drop.fill", value: JackSummary.timeSince(from: last.start, to: now), label: "Since last diaper"))
        }
        let todayCount = events.filter { calendar.isDate($0.start, inSameDayAs: today) }.count
        stats.append(AskStatTile(systemImage: "number", value: "\(todayCount)", label: "Diapers today"))
        return .diaper(stats: stats)
    }

    private func groceriesAnswerCard() -> AskAnswerCard? {
        let open = reminders.groceryItems.filter { !$0.isCompleted }
        guard !open.isEmpty else { return nil }
        let stats = [AskStatTile(systemImage: "cart.fill", value: "\(open.count)", label: "Open items")]
        let rows = open.prefix(6).map { AskListRow(id: $0.id, title: $0.displayTitle, subtitle: nil) }
        return .groceries(stats: stats, rows: rows)
    }

    private func todosAnswerCard() -> AskAnswerCard? {
        let open = reminders.todos.filter { !$0.isCompleted }
        guard !open.isEmpty else { return nil }
        let adults = familyProfile.profile?.adults ?? []
        let overdueCount = open.filter(\.isOverdue).count
        var stats = [AskStatTile(systemImage: "checklist", value: "\(open.count)", label: "Open")]
        if overdueCount > 0 {
            stats.append(AskStatTile(systemImage: "exclamationmark.triangle.fill", value: "\(overdueCount)", label: "Overdue"))
        }
        let rows = open.sortedForTodos().prefix(6).map { item in
            AskListRow(id: item.id, title: item.displayTitle, subtitle: item.assignee?.name(in: adults))
        }
        return .todos(stats: stats, rows: rows)
    }

    private func scheduleAnswerCard() -> AskAnswerCard? {
        guard schedule.access == .granted else { return nil }
        let events = schedule.eventsForAsk(in: WeekCalendar.interval(containing: Date()))
        guard !events.isEmpty else { return nil }
        let stats = [AskStatTile(systemImage: "calendar", value: "\(events.count)", label: "This week")]
        let rows = events.prefix(6).map { event in
            AskListRow(id: event.id, title: event.displayTitle, subtitle: scheduleRowSubtitle(event))
        }
        return .schedule(stats: stats, rows: rows)
    }

    private func scheduleRowSubtitle(_ event: CalendarEventItem) -> String {
        let day = event.start.formatted(.dateTime.weekday(.abbreviated))
        if event.isAllDay { return "\(day) · All day" }
        return "\(day) \(event.start.formatted(date: .omitted, time: .shortened))"
    }

    private func dailyCounts(_ dates: [Date], calendar: Calendar, today: Date, series: String) -> [AskChartPoint] {
        guard let first = calendar.date(byAdding: .day, value: -6, to: today) else { return [] }
        var points: [AskChartPoint] = []
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: first) else { continue }
            let count = dates.filter { calendar.isDate($0, inSameDayAs: day) }.count
            points.append(AskChartPoint(id: "\(series)-\(day.timeIntervalSince1970)", date: day, value: Double(count), series: series))
        }
        return points
    }
}
