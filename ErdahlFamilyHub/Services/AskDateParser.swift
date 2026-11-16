import Foundation

/// Finds a date/time phrase inside free text ("tomorrow at 3pm", "Thursday
/// 10am", "in 20 minutes") using `NSDataDetector`, the same on-device,
/// no-network approach used for the rest of Ask. Shared by
/// `AskCommandParser`'s deterministic reminder/event parsing and the
/// on-device model's reminder/event tools (`AskModel.swift`), so a date
/// phrase resolves the same way on both paths.
enum AskDateParser {
    struct Match {
        var date: Date
        var range: Range<String.Index>
        /// Whether the matched phrase named a specific time, not just a day
        /// ("tomorrow at 3pm" vs. "tomorrow") — used to tell a calendar event
        /// ("pediatrician Thursday 10am") apart from a plain grocery add
        /// ("milk") in `AskCommandParser`'s fallback.
        var hasTime: Bool
    }

    static func firstDate(in text: String) -> Match? {
        allDates(in: text).first
    }

    /// Every date/time phrase in `text`, in reading order — used by Schedule's
    /// photo-to-calendar flyer scan (`FlyerEventExtractor`), where a flyer can
    /// name more than one date and each becomes its own candidate to pick from.
    static func allDates(in text: String) -> [Match] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return [] }
        let ns = text as NSString
        let results = detector.matches(in: text, range: NSRange(location: 0, length: ns.length))
        return results.compactMap { result -> Match? in
            guard let date = result.date, let range = Range(result.range, in: text) else { return nil }
            let matched = text[range]
            let hasTime = matched.range(of: #"\d{1,2}(:\d{2})?\s*(am|pm)"#, options: [.regularExpression, .caseInsensitive]) != nil
                || matched.contains(":")
            return Match(date: date, range: range, hasTime: hasTime)
        }
    }

    /// `text` with the matched phrase, and any "at"/"on"/"by"/"for" left
    /// dangling right before it, removed and trimmed — what remains is the title.
    static func title(removing match: Match, from text: String) -> String {
        var remaining = text
        remaining.removeSubrange(match.range)
        remaining = remaining.trimmingCharacters(in: .whitespacesAndNewlines)
        for connector in [" at", " on", " by", " for"] where remaining.hasSuffix(connector) {
            remaining = String(remaining.dropLast(connector.count))
            break
        }
        return remaining.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
