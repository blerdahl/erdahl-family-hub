import Foundation

struct AskFamilyContext: Equatable {
    var adults: [FamilyAdultProfile]
    var kidNames: [String]

    static let empty = AskFamilyContext(adults: [], kidNames: [])
}

enum AskPersonScope: Equatable {
    case everyone
    case mine
    case person(HouseholdPerson)
}

enum AskCommand: Equatable {
    case addGroceries([String])
    case addTask(title: String, assignee: HouseholdPerson?, forMe: Bool)
    case overdue(AskPersonScope)
    case pantry(String)
    case lastFeed
    case todaySchedule
    case weekSchedule
    case logFeed(amountOz: Double?, kidName: String?)
    case logDiaper(kind: JackDiaperKind, kidName: String?)
    case startSleep(kidName: String?)
    case stopSleep(kidName: String?)
    case addReminder(title: String, due: Date?)
    case addEvent(title: String, start: Date)
    case unrecognized
}

/// Deterministic phrases for when the on-device model is off or this OS can’t run it.
enum AskCommandParser {
    static func parse(_ raw: String, family: AskFamilyContext = .empty) -> AskCommand {
        let text = normalize(raw)
        guard !text.isEmpty else { return .unrecognized }
        let folded = fold(text)
        if isLastFeed(folded, kidNames: family.kidNames) {
            return .lastFeed
        }
        if isWeekSchedule(folded) {
            return .weekSchedule
        }
        if isTodaySchedule(folded) {
            return .todaySchedule
        }
        if let scope = overdueScope(folded, adults: family.adults) {
            return .overdue(scope)
        }
        if let query = pantryQuery(text, folded: folded) {
            return .pantry(query)
        }
        if let reminder = reminderCommand(text, folded: folded) {
            return reminder
        }
        if let event = eventCommand(text, folded: folded) {
            return event
        }
        if let feed = feedCommand(text, folded: folded, kidNames: family.kidNames) {
            return feed
        }
        if let diaper = diaperCommand(text, folded: folded, kidNames: family.kidNames) {
            return diaper
        }
        if let sleep = sleepCommand(text, folded: folded, kidNames: family.kidNames) {
            return sleep
        }
        if let task = taskCommand(text, folded: folded, adults: family.adults) {
            return task
        }
        if let groceries = groceryCommand(text, folded: folded) {
            return groceries
        }
        return .unrecognized
    }

    static func normalize(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let apostrophes = ["\u{2019}", "\u{2018}", "\u{02BC}", "`"]
        for mark in apostrophes {
            text = text.replacingOccurrences(of: mark, with: "'")
        }
        text = text.replacingOccurrences(of: "?", with: "")
        text = text.replacingOccurrences(of: "!", with: "")
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func fold(_ text: String) -> String {
        text.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
    }

    private static func isLastFeed(_ folded: String, kidNames: [String]) -> Bool {
        if folded == "last feed" || folded == "when did the baby last eat" || folded == "when did they last eat" {
            return true
        }
        // "when did each kid last eat", "when did the kids last eat", ...
        for subject in ["each kid", "each child", "each of the kids", "each of them", "the kids", "both kids", "all the kids", "all kids", "all of the kids", "the children", "everyone", "everybody", "both of them", "they both"] {
            if folded == "when did \(subject) last eat" || folded == "when did \(subject) eat" || folded == "when did \(subject) last feed" {
                return true
            }
        }
        for name in kidNames {
            let foldedName = fold(name)
            guard !foldedName.isEmpty else { continue }
            if folded == "when did \(foldedName) last eat" || folded == "when did \(foldedName) eat" || folded.contains("\(foldedName) last eat") {
                return true
            }
        }
        return false
    }

    private static func isWeekSchedule(_ folded: String) -> Bool {
        if folded.contains("this week's schedule") || folded.contains("this weeks schedule") {
            return true
        }
        if folded == "week schedule" || folded == "this week" {
            return true
        }
        if folded == "what's on this week" || folded == "whats on this week"
            || folded == "what's this week look like" || folded == "whats this week look like" {
            return true
        }
        return false
    }

    private static func isTodaySchedule(_ folded: String) -> Bool {
        if folded.contains("today's schedule") || folded.contains("todays schedule") || folded.contains("today schedule") {
            return true
        }
        if folded == "what's on today" || folded == "whats on today" {
            return true
        }
        return false
    }

    private static func overdueScope(_ folded: String, adults: [FamilyAdultProfile]) -> AskPersonScope? {
        guard folded.contains("overdue") else { return nil }
        guard !folded.hasPrefix("add ") else { return nil }
        if folded.contains("for me") || folded.contains("for mine") {
            return .mine
        }
        if let person = personMentioned(in: folded, adults: adults) {
            return .person(person)
        }
        return .everyone
    }

    private static func pantryQuery(_ text: String, folded: String) -> String? {
        let prefixes = [
            "do we have any ",
            "do we have ",
            "have we got any ",
            "have we got ",
            "is there any ",
            "is there ",
            "check pantry for ",
            "what's in the pantry",
            "whats in the pantry",
            "check pantry",
            "pantry"
        ]
        for prefix in prefixes {
            guard folded.hasPrefix(prefix) else { continue }
            if prefix == "what's in the pantry" || prefix == "whats in the pantry" || prefix == "check pantry" || prefix == "pantry" {
                if folded == prefix {
                    return ""
                }
            }
            guard let remainder = dropPrefix(prefix, from: text) else { continue }
            return stripPantryTail(remainder)
        }
        return nil
    }

    private static func stripPantryTail(_ text: String) -> String {
        var value = text
        let tails = [" in the pantry", " in pantry"]
        let folded = fold(value)
        for tail in tails where folded.hasSuffix(tail) {
            value = String(value.dropLast(tail.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            break
        }
        return value
    }

    // MARK: - Logging ("log a feed", "start sleep", ...)

    private static func feedCommand(_ text: String, folded: String, kidNames: [String]) -> AskCommand? {
        let prefixes = ["log a feed", "log feed", "log a bottle", "log bottle", "log a breastfeeding session", "log breastfeeding"]
        for prefix in prefixes {
            guard let raw = remainder(afterPrefix: prefix, text: text, folded: folded) else { continue }
            let split = kidNameSuffix(from: raw, kidNames: kidNames)
            return .logFeed(amountOz: feedAmountOz(in: split.title), kidName: split.kidName)
        }
        // "log 4.5 oz for Sammy" / "log 120 ml" — an amount with a unit, no
        // "feed" or "bottle" word. Require a unit so "log 2 tasks" stays out.
        if folded.hasPrefix("log "), let raw = dropPrefix("log ", from: text) {
            let split = kidNameSuffix(from: raw, kidNames: kidNames)
            let body = fold(split.title)
            if hasFeedUnit(body), let amount = feedAmountOz(in: split.title) {
                return .logFeed(amountOz: amount, kidName: split.kidName)
            }
        }
        return nil
    }

    private static func hasFeedUnit(_ folded: String) -> Bool {
        folded.split(whereSeparator: \.isWhitespace).contains { token in
            token == "oz" || token.hasPrefix("ounce") || token == "ml" || token.hasPrefix("milliliter")
        }
    }

    private static func feedAmountOz(in text: String) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)\s*(oz|ounces?|ml|milliliters?)?"#, options: .caseInsensitive) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        guard let numberRange = Range(match.range(at: 1), in: text), let amount = Double(text[numberRange]) else { return nil }
        if match.range(at: 2).location != NSNotFound, let unitRange = Range(match.range(at: 2), in: text) {
            let unit = text[unitRange].lowercased()
            if unit.hasPrefix("ml") || unit.hasPrefix("milliliter") {
                return amount / VolumeUnit.millilitersPerOunce
            }
        }
        return amount
    }

    private static func diaperCommand(_ text: String, folded: String, kidNames: [String]) -> AskCommand? {
        let prefixes = ["log a diaper", "log diaper", "log a nappy", "log nappy"]
        for prefix in prefixes {
            guard let raw = remainder(afterPrefix: prefix, text: text, folded: folded) else { continue }
            let split = kidNameSuffix(from: raw, kidNames: kidNames)
            return .logDiaper(kind: diaperKind(in: fold(split.title)), kidName: split.kidName)
        }
        // "log a wet diaper", "log dirty diaper for Zoe" — the kind sits
        // between "log" and "diaper"/"nappy", so the prefixes above miss it.
        for prefix in ["log a ", "log "] {
            guard let raw = dropPrefix(prefix, from: text) else { continue }
            let split = kidNameSuffix(from: raw, kidNames: kidNames)
            let body = fold(split.title)
            guard body.contains("diaper") || body.contains("nappy") else { continue }
            return .logDiaper(kind: diaperKind(in: body), kidName: split.kidName)
        }
        return nil
    }

    private static func diaperKind(in folded: String) -> JackDiaperKind {
        if folded.contains("both") { return .both }
        if folded.contains("dirty") || folded.contains("poo") || folded.contains("bm") { return .poo }
        return .pee
    }

    private static let sleepStartPhrases = ["start sleep", "started sleep", "start a nap", "start nap", "begin sleep", "put to sleep", "put down for a nap"]
    private static let sleepStopPhrases = ["stop sleep", "stopped sleep", "end sleep", "ended sleep", "wake up", "woke up", "end nap", "stop nap"]

    private static func sleepCommand(_ text: String, folded: String, kidNames: [String]) -> AskCommand? {
        for phrase in sleepStartPhrases {
            guard let kidName = kidNameAfterPhrase(phrase, text: text, folded: folded, kidNames: kidNames) else { continue }
            return .startSleep(kidName: kidName)
        }
        for phrase in sleepStopPhrases {
            guard let kidName = kidNameAfterPhrase(phrase, text: text, folded: folded, kidNames: kidNames) else { continue }
            return .stopSleep(kidName: kidName)
        }
        return nil
    }

    /// `nil` when `phrase` doesn't match `text` at all; `.some(nil)` on a
    /// bare match with no kid named; `.some(name)` when followed by "for
    /// <kid>". Callers unwrap the outer optional with `guard let` to tell
    /// "no match" apart from "matched, no kid named".
    private static func kidNameAfterPhrase(_ phrase: String, text: String, folded: String, kidNames: [String]) -> String?? {
        if folded == phrase { return .some(nil) }
        guard let raw = remainder(afterPrefix: phrase, text: text, folded: folded), !raw.isEmpty else { return nil }
        let split = kidNameSuffix(from: raw, kidNames: kidNames)
        guard split.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return .some(split.kidName)
    }

    // MARK: - Reminders and events

    private static func reminderCommand(_ text: String, folded: String) -> AskCommand? {
        let prefixes = ["remind me to ", "remind me ", "add a reminder to ", "add reminder to ", "reminder to ", "set a reminder to "]
        for prefix in prefixes {
            guard folded.hasPrefix(prefix), let remainder = dropPrefix(prefix, from: text) else { continue }
            return makeReminder(from: remainder)
        }
        return nil
    }

    private static func makeReminder(from text: String) -> AskCommand {
        guard let match = AskDateParser.firstDate(in: text) else {
            let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return title.isEmpty ? .unrecognized : .addReminder(title: title, due: nil)
        }
        let title = AskDateParser.title(removing: match, from: text)
        guard !title.isEmpty else { return .unrecognized }
        return .addReminder(title: title, due: match.date)
    }

    private static func eventCommand(_ text: String, folded: String) -> AskCommand? {
        let prefixes = ["add event ", "add an event ", "add appointment ", "add an appointment ", "add calendar event ", "schedule "]
        for prefix in prefixes {
            guard folded.hasPrefix(prefix), let remainder = dropPrefix(prefix, from: text) else { continue }
            return makeEvent(from: remainder)
        }
        // A plain "add" with a specific time reads as a calendar event
        // ("add pediatrician Thursday 10am") rather than a grocery item
        // ("add milk"), which never carries a clock time.
        guard folded.hasPrefix("add "), let remainder = dropPrefix("add ", from: text) else { return nil }
        guard let match = AskDateParser.firstDate(in: remainder), match.hasTime else { return nil }
        return makeEvent(from: remainder, match: match)
    }

    private static func makeEvent(from text: String, match: AskDateParser.Match? = nil) -> AskCommand {
        guard let match = match ?? AskDateParser.firstDate(in: text) else { return .unrecognized }
        let title = AskDateParser.title(removing: match, from: text)
        guard !title.isEmpty else { return .unrecognized }
        return .addEvent(title: title, start: match.date)
    }

    // MARK: - Shared helpers

    /// `""` on an exact match, the text after `"<prefix> "` on a prefix
    /// match, or `nil` when `prefix` doesn't match `text` at all.
    private static func remainder(afterPrefix prefix: String, text: String, folded: String) -> String? {
        if folded == prefix { return "" }
        return dropPrefix(prefix + " ", from: text)
    }

    /// Splits a trailing "for <kid>" off `text`, matching the longest kid
    /// name first so "for Sammy" isn't swallowed by a shorter near-match like "Sam".
    private static func kidNameSuffix(from text: String, kidNames: [String]) -> (title: String, kidName: String?) {
        let folded = fold(text)
        let ordered = kidNames.sorted { $0.count > $1.count }
        for name in ordered {
            let foldedName = fold(name)
            guard !foldedName.isEmpty else { continue }
            // A remainder that is exactly "for Sammy" (sleep/feed after the
            // verb) has no leading space, so a " for <name>" suffix misses it.
            if folded == "for \(foldedName)" {
                return ("", name)
            }
            let suffix = " for \(foldedName)"
            guard folded.hasSuffix(suffix) else { continue }
            let title = String(text.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            return (title, name)
        }
        return (text.trimmingCharacters(in: .whitespacesAndNewlines), nil)
    }

    private static func taskCommand(_ text: String, folded: String, adults: [FamilyAdultProfile]) -> AskCommand? {
        let prefixes = ["add a task ", "add task ", "new task "]
        for prefix in prefixes {
            guard folded.hasPrefix(prefix) else { continue }
            guard var title = dropPrefix(prefix, from: text) else { continue }
            let assignment = personSuffix(from: title, adults: adults)
            title = assignment.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return .unrecognized }
            return .addTask(title: title, assignee: assignment.person, forMe: assignment.forMe)
        }
        return nil
    }

    private static func groceryCommand(_ text: String, folded: String) -> AskCommand? {
        let prefixes = ["add ", "we need ", "put "]
        for prefix in prefixes {
            guard folded.hasPrefix(prefix) else { continue }
            guard var title = dropPrefix(prefix, from: text) else { continue }
            title = stripGroceryTail(title)
            let items = splitItems(title)
            guard !items.isEmpty else { return nil }
            return .addGroceries(items)
        }
        return nil
    }

    private static func stripGroceryTail(_ text: String) -> String {
        var value = text
        let tails = [
            " to the grocery list",
            " to grocery list",
            " on the grocery list",
            " to the groceries and household goods list",
            " to groceries and household goods list",
            " to the groceries and household goods",
            " to groceries and household goods",
            " on groceries and household goods",
            " to the shopping list",
            " to shopping list",
            " on the shopping list",
            " to the groceries",
            " to groceries"
        ]
        let folded = fold(value)
        for tail in tails where folded.hasSuffix(tail) {
            value = String(value.dropLast(tail.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            break
        }
        return value
    }

    private static func splitItems(_ text: String) -> [String] {
        let replaced = text.replacingOccurrences(of: " and ", with: ",", options: [.caseInsensitive, .diacriticInsensitive])
        return replaced
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func personSuffix(from text: String, adults: [FamilyAdultProfile]) -> (title: String, person: HouseholdPerson?, forMe: Bool) {
        let folded = fold(text)
        if folded.hasSuffix(" for me") {
            let title = String(text.dropLast(" for me".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            return (title, nil, true)
        }
        let ordered = adults.sorted { $0.name.count > $1.name.count }
        for adult in ordered {
            let name = fold(adult.name)
            guard !name.isEmpty else { continue }
            let suffix = " for \(name)"
            guard folded.hasSuffix(suffix) else { continue }
            let title = String(text.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            return (title, HouseholdPerson(adultID: adult.id), false)
        }
        return (text, nil, false)
    }

    /// "for <name>" as its own words, so "alex" does not match inside "alexander".
    private static func personMentioned(in folded: String, adults: [FamilyAdultProfile]) -> HouseholdPerson? {
        let ordered = adults.sorted { $0.name.count > $1.name.count }
        for adult in ordered {
            let name = fold(adult.name)
            guard !name.isEmpty else { continue }
            let escaped = NSRegularExpression.escapedPattern(for: name)
            let pattern = "for \(escaped)(?:\\s|$)"
            if folded.range(of: pattern, options: .regularExpression) != nil {
                return HouseholdPerson(adultID: adult.id)
            }
        }
        return nil
    }

    private static func dropPrefix(_ prefix: String, from text: String) -> String? {
        let folded = fold(text)
        guard folded.hasPrefix(prefix) else { return nil }
        let end = text.index(text.startIndex, offsetBy: prefix.count)
        return text[end...].trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
