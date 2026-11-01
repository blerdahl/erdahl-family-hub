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
    case unrecognized
}

/// Deterministic phrases for when the on-device model is off or this OS can’t run it.
enum AskCommandParser {
    static func suggestions(kidName: String) -> [String] {
        let trimmed = kidName.trimmingCharacters(in: .whitespacesAndNewlines)
        let child = trimmed.isEmpty ? "the baby" : trimmed
        return [
            "What's overdue",
            "What's overdue for me",
            "Do we have eggs",
            "Today's schedule",
            "When did \(child) last eat",
            "Add milk and bread to groceries"
        ]
    }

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

    /// "for <name>" as its own words, so "ben" does not match inside "benjamin".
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
