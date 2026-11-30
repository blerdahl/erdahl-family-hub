import Foundation

/// A child as Ask sees one: just an id and a display name, so name matching
/// stays pure (Foundation only) and unit-testable without any store.
struct AskKidRef: Equatable, Sendable {
    var id: String
    var name: String
}

/// Finds which child a question or a logging request is about, by name.
/// Ask no longer has a "selected child" picker, so every read question looks
/// across all children (narrowed to the child named in the question), and a
/// logging request must resolve to exactly one child or ask which.
enum AskKidResolver {
    /// Words that point at "the" child without naming one.
    static let genericWords: Set<String> = [
        "baby", "the baby", "my baby", "our baby", "kid", "the kid", "child", "the child",
        "little one", "the little one", "him", "her", "them", "he", "she", "they"
    ]

    /// Which child a logging action is for.
    enum ActionTarget: Equatable {
        case kid(AskKidRef)
        /// More than one child and it isn't clear which — `names` are the
        /// children to offer in the question back.
        case askWhich(names: [String])
        case noKids
    }

    /// Kids whose name appears in `text` as whole words ("Sam's" matches
    /// Sam, "Sammy" does not match Sam). A kid is matched by full name, or
    /// by first name when no other kid shares that first name.
    static func mentioned(in text: String, kids: [AskKidRef]) -> [AskKidRef] {
        let tokens = tokenize(text)
        guard !tokens.isEmpty else { return [] }
        let named = kids.filter { !tokenize($0.name).isEmpty }
        var hits: [AskKidRef] = []
        for kid in named {
            let nameTokens = tokenize(kid.name)
            var matched = containsSequence(tokens, nameTokens)
            if !matched, nameTokens.count > 1, let first = nameTokens.first {
                let sharesFirst = named.contains { other in
                    other.id != kid.id && tokenize(other.name).first == first
                }
                matched = !sharesFirst && tokens.contains(first)
            }
            if matched { hits.append(kid) }
        }
        return hits
    }

    /// The kids a read-only question (feeds, sleep, diapers, growth, ...) is
    /// about: the kids named in it, or every kid when none is named.
    static func readTargets(for question: String, kids: [AskKidRef]) -> [AskKidRef] {
        let named = mentioned(in: question, kids: kids)
        return named.isEmpty ? kids : named
    }

    /// Resolves the child for a logging request. `named` is what the parser
    /// or the model's tool call said ("Sam", "the baby", nil); `question` is
    /// the user's full sentence, used when `named` is empty.
    ///
    /// - One child: always that child.
    /// - Several children: the one named by `named`, or else the single one
    ///   named in the question; otherwise ask which.
    static func actionTarget(named: String?, question: String?, kids: [AskKidRef]) -> ActionTarget {
        guard !kids.isEmpty else { return .noKids }
        if kids.count == 1, let only = kids.first { return .kid(only) }

        let spoken = (named ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let foldedSpoken = fold(spoken)
        if !foldedSpoken.isEmpty, !genericWords.contains(foldedSpoken) {
            let hits = mentioned(in: spoken, kids: kids)
            if hits.count == 1, let hit = hits.first { return .kid(hit) }
            if hits.count > 1 { return .askWhich(names: hits.map(\.name)) }
            return .askWhich(names: kids.map(\.name))
        }
        if let question {
            let hits = mentioned(in: question, kids: kids)
            if hits.count == 1, let hit = hits.first { return .kid(hit) }
            if hits.count > 1 { return .askWhich(names: hits.map(\.name)) }
        }
        return .askWhich(names: kids.map(\.name))
    }

    /// "Which kid is this for? Sam or Alex."
    static func askWhichMessage(names: [String]) -> String {
        let clean = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let list: String
        switch clean.count {
        case 0: return "Which kid is this for?"
        case 1: list = clean[0]
        case 2: list = "\(clean[0]) or \(clean[1])"
        default: list = clean.dropLast().joined(separator: ", ") + ", or " + (clean.last ?? "")
        }
        return "Which kid is this for? \(list)."
    }

    /// When `text` is just a child's name ("Sam", "for Sam", "Sam please",
    /// "it's Sam's"), that child — used to finish a logging request Ask
    /// stopped to ask about. Nil for anything longer or ambiguous.
    static func bareAnswer(_ text: String, kids: [AskKidRef]) -> AskKidRef? {
        let hits = mentioned(in: text, kids: kids)
        guard hits.count == 1, let hit = hits.first else { return nil }
        var remaining = tokenize(text)
        let filler: Set<String> = ["for", "its", "it", "s", "is", "the", "please", "thanks", "thank", "you", "i", "mean", "meant", "oh", "um", "uh", "just"]
        for part in tokenize(hit.name) { remaining.removeAll { $0 == part } }
        remaining.removeAll { filler.contains($0) }
        return remaining.isEmpty ? hit : nil
    }

    // MARK: - Text helpers

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Lowercased, accent-folded words; apostrophes and punctuation split
    /// words, so "Sam's" becomes ["sam", "s"].
    static func tokenize(_ text: String) -> [String] {
        let folded = fold(text)
        var tokens: [String] = []
        var current = ""
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                current.unicodeScalars.append(scalar)
            } else if !current.isEmpty {
                tokens.append(current)
                current = ""
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    private static func containsSequence(_ haystack: [String], _ needle: [String]) -> Bool {
        guard !needle.isEmpty, haystack.count >= needle.count else { return false }
        for start in 0...(haystack.count - needle.count) where Array(haystack[start..<(start + needle.count)]) == needle {
            return true
        }
        return false
    }
}

/// One child's current state, as plain values. Built from the stores by
/// `AskToolHost.kidFacts(now:)` for EVERY child (not a selected one) and used
/// for the on-device model's facts block, instant answers, and the day line.
struct AskKidFacts: Equatable {
    var id: String
    var name: String
    var ageText: String?
    var lastFeedDate: Date?
    var typicalFeedInterval: TimeInterval?
    var feedsToday: Int
    var isAsleep: Bool
    /// Asleep: when the current sleep started. Awake: when the last one ended.
    var sleepSince: Date?
    /// Time asleep in the 24 hours up to `now`.
    var sleptLast24h: TimeInterval?
    var diapersToday: Int
    var lastDiaperDate: Date?
    var latestWeightOunces: Double?
    var latestLengthInches: Double?
    var latestGrowthDate: Date?
    /// Most recent milestones and memories, newest first, e.g. "First smile (Nov 3)".
    var recentHighlights: [String]

    init(
        id: String,
        name: String,
        ageText: String? = nil,
        lastFeedDate: Date? = nil,
        typicalFeedInterval: TimeInterval? = nil,
        feedsToday: Int = 0,
        isAsleep: Bool = false,
        sleepSince: Date? = nil,
        sleptLast24h: TimeInterval? = nil,
        diapersToday: Int = 0,
        lastDiaperDate: Date? = nil,
        latestWeightOunces: Double? = nil,
        latestLengthInches: Double? = nil,
        latestGrowthDate: Date? = nil,
        recentHighlights: [String] = []
    ) {
        self.id = id
        self.name = name
        self.ageText = ageText
        self.lastFeedDate = lastFeedDate
        self.typicalFeedInterval = typicalFeedInterval
        self.feedsToday = feedsToday
        self.isAsleep = isAsleep
        self.sleepSince = sleepSince
        self.sleptLast24h = sleptLast24h
        self.diapersToday = diapersToday
        self.lastDiaperDate = lastDiaperDate
        self.latestWeightOunces = latestWeightOunces
        self.latestLengthInches = latestLengthInches
        self.latestGrowthDate = latestGrowthDate
        self.recentHighlights = recentHighlights
    }

    var ref: AskKidRef { AskKidRef(id: id, name: name) }

    /// Builds one child's facts from their raw events. Pure.
    static func make(
        id: String,
        name: String,
        birthday: Date?,
        feeds: [JackFeedEvent],
        diapers: [JackDiaperEvent],
        sleeps: [JackSleepEvent],
        activeSleepStart: Date?,
        latestGrowth: (date: Date, weightOunces: Double?, lengthInches: Double?)?,
        highlights: [(text: String, date: Date)],
        now: Date,
        calendar: Calendar
    ) -> AskKidFacts {
        let tally = feeds.filter(\.countsTowardFeedTally)
        let diapersToday = diapers.filter { calendar.isDate($0.start, inSameDayAs: now) && $0.kind != .dry }
        let finished = sleeps.filter { $0.end <= now }
        var sleepSince: Date? = finished.max(by: { $0.end < $1.end })?.end
        if let activeSleepStart { sleepSince = activeSleepStart }

        let windowStart = now.addingTimeInterval(-24 * 3600)
        var slept: TimeInterval = 0
        for sleep in finished {
            let start = max(sleep.start, windowStart)
            let end = min(sleep.end, now)
            if end > start { slept += end.timeIntervalSince(start) }
        }
        if let activeSleepStart {
            let start = max(activeSleepStart, windowStart)
            if now > start { slept += now.timeIntervalSince(start) }
        }
        let hasSleepData = !finished.isEmpty || activeSleepStart != nil

        return AskKidFacts(
            id: id,
            name: name,
            ageText: ageText(birthday: birthday, now: now, calendar: calendar),
            lastFeedDate: feeds.max(by: { $0.start < $1.start })?.start,
            typicalFeedInterval: AskFeedStats.typicalInterval(feedDates: tally.map(\.start), now: now, calendar: calendar),
            feedsToday: tally.filter { calendar.isDate($0.start, inSameDayAs: now) }.count,
            isAsleep: activeSleepStart != nil,
            sleepSince: sleepSince,
            sleptLast24h: hasSleepData ? slept : nil,
            diapersToday: diapersToday.count,
            lastDiaperDate: diapers.max(by: { $0.start < $1.start })?.start,
            latestWeightOunces: latestGrowth?.weightOunces,
            latestLengthInches: latestGrowth?.lengthInches,
            latestGrowthDate: latestGrowth?.date,
            recentHighlights: highlights.sorted { $0.date > $1.date }.prefix(2).map { highlight in
                "\(highlight.text) (\(shortDate(highlight.date, calendar: calendar)))"
            }
        )
    }

    /// "3 mo" / "1 yr 2 mo" / "5 wk"; nil without a birthday or for a future one.
    static func ageText(birthday: Date?, now: Date, calendar: Calendar) -> String? {
        guard let birthday, birthday <= now else { return nil }
        let parts = calendar.dateComponents([.year, .month, .day], from: birthday, to: now)
        let years = parts.year ?? 0
        let months = parts.month ?? 0
        if years >= 1 {
            return months == 0 ? "\(years) yr" : "\(years) yr \(months) mo"
        }
        if months >= 1 { return "\(months) mo" }
        let weeks = max(0, (parts.day ?? 0) / 7)
        return weeks >= 1 ? "\(weeks) wk" : "newborn"
    }

    private static func shortDate(_ date: Date, calendar: Calendar) -> String {
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let parts = calendar.dateComponents([.month, .day], from: date)
        let month = (parts.month ?? 1) - 1
        return "\(months[months.indices.contains(month) ? month : 0]) \(parts.day ?? 1)"
    }

    /// A `AskDailyBriefInput` carrying only this child's state, so the
    /// existing single-child answer wording is reused for every child.
    func briefInput(now: Date, calendar: Calendar) -> AskDailyBriefInput {
        AskDailyBriefInput(
            now: now,
            calendar: calendar,
            kidName: name,
            lastFeedDate: lastFeedDate,
            typicalFeedInterval: typicalFeedInterval,
            feedsToday: feedsToday,
            isAsleep: isAsleep,
            sleepSince: sleepSince,
            diapersToday: diapersToday,
            lastDiaperDate: lastDiaperDate
        )
    }

    /// One compact line for the model's facts block, e.g.
    /// "Sam (5 mo): last feed 2h ago, 6 feeds today, awake since 1:10 PM, slept 13 hr in 24h, 4 diapers today, weight 14 lb 2 oz, length 25 in, recent: First smile (Nov 3)".
    func factsLine(now: Date, calendar: Calendar) -> String {
        var parts: [String] = []
        if let last = lastFeedDate {
            parts.append("last feed \(JackSummary.shortTimeSince(from: last, to: now).lowercasedFirst)")
        } else {
            parts.append("no feeds logged")
        }
        parts.append("\(feedsToday) feeds today")
        if let since = sleepSince {
            let time = JackSummary.timeLabel(since, calendar: calendar)
            parts.append(isAsleep ? "asleep since \(time)" : "awake since \(time)")
        }
        if let slept = sleptLast24h {
            parts.append("slept \(JackDashboardData.intervalText(slept)) in last 24h")
        }
        if let last = lastDiaperDate {
            parts.append("\(diapersToday) diapers today, last \(JackSummary.shortTimeSince(from: last, to: now).lowercasedFirst)")
        } else {
            parts.append("\(diapersToday) diapers today")
        }
        if let growth = growthText {
            parts.append(growth)
        }
        if !recentHighlights.isEmpty {
            parts.append("recent: " + recentHighlights.joined(separator: "; "))
        }
        let label = ageText.map { "\(name) (\($0))" } ?? name
        return "\(label): " + parts.joined(separator: ", ")
    }

    private var growthText: String? {
        var bits: [String] = []
        if let oz = latestWeightOunces, oz > 0, oz < 1_000_000 {
            let pounds = Int(oz / 16)
            let ounces = Int((oz - Double(pounds * 16)).rounded())
            bits.append(pounds > 0 ? "weight \(pounds) lb \(ounces) oz" : "weight \(ounces) oz")
        }
        if let inches = latestLengthInches, inches > 0 {
            bits.append("length " + (inches.rounded() == inches ? String(Int(inches)) : String(format: "%.1f", inches)) + " in")
        }
        return bits.isEmpty ? nil : bits.joined(separator: ", ")
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

/// Answers for the instant intents across every child, in one reply.
enum AskMultiKidAnswers {
    /// Instant answers (`nextFeed`, `lastDiaper`, `lastSleep`) for `kids`.
    /// One child → the plain single-child sentence; several → one labelled
    /// line per child ("Sam: ..."). Nil for intents that aren't about a child.
    static func answer(_ intent: AskInstantIntent, kids: [AskKidFacts], now: Date, calendar: Calendar) -> String? {
        switch intent {
        case .nextFeed, .lastDiaper, .lastSleep:
            break
        case .nextEvent, .todos, .groceries:
            return nil
        }
        guard !kids.isEmpty else { return nil }
        let lines = kids.compactMap { kid -> String? in
            AskInstantAnswers.answer(intent, input: kid.briefInput(now: now, calendar: calendar))
        }
        guard lines.count == kids.count else { return nil }
        if kids.count == 1 { return lines[0] }
        // The sleep sentence already starts with the child's name.
        return zip(kids, lines).map { kid, line in
            line.hasPrefix(kid.name) ? line : "\(kid.name): \(line.prefix(1).lowercased() + line.dropFirst())"
        }.joined(separator: "\n")
    }
}
