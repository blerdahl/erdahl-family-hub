import Foundation

/// Turns OCR'd lines from a flyer photo (`FlyerTextReader`) into one or more
/// event candidates for Schedule's smart-add to offer, reusing the same
/// on-device date detector as the typed smart-add path (`AskDateParser`) so
/// a date phrase resolves the same way whether it was typed or scanned.
enum FlyerEventExtractor {
    struct Candidate: Identifiable, Equatable {
        let id = UUID()
        var title: String
        var start: Date
        var hasTime: Bool
        var location: String

        static func == (lhs: Candidate, rhs: Candidate) -> Bool {
            lhs.title == rhs.title && lhs.start == rhs.start && lhs.hasTime == rhs.hasTime && lhs.location == rhs.location
        }
    }

    private static let locationKeywords = [
        "school", "elementary", "middle school", "high school", "preschool",
        "park", "center", "centre", "church", "gym", "gymnasium", "hall",
        "library", "room", "avenue", "ave.", "street", "st.", "road", "rd.",
        "blvd", "boulevard", "drive", "dr.", "lane", "court", "community",
        "auditorium", "field", "stadium", "arena", "building", "cafeteria"
    ]

    /// `lines` is the raw, in-reading-order OCR output — line order carries
    /// meaning here (the title is usually near the top, the venue near the
    /// bottom), so callers should not reorder or dedupe before calling this.
    static func candidates(from lines: [String], now: Date = Date(), calendar: Calendar = .current) -> [Candidate] {
        let trimmed = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !trimmed.isEmpty else { return [] }
        let joined = trimmed.joined(separator: "\n")
        let matches = AskDateParser.allDates(in: joined)
        guard !matches.isEmpty else { return [] }

        let candidateLines = nonDateLines(in: trimmed, joined: joined, matches: matches)
        let title = candidateLines.first ?? trimmed[0]
        let location = candidateLines.dropFirst().first { line in
            let lowered = line.lowercased()
            return locationKeywords.contains { lowered.contains($0) }
        } ?? ""

        return resolvedStarts(from: matches, calendar: calendar).map { resolved in
            Candidate(title: title, start: resolved.date, hasTime: resolved.hasTime, location: location)
        }
    }

    /// The lines Vision read back that don't overlap any detected date/time
    /// phrase — what's left over once the "when" is pulled out, i.e. the
    /// title and venue candidates.
    private static func nonDateLines(in lines: [String], joined: String, matches: [AskDateParser.Match]) -> [String] {
        var result: [String] = []
        var searchStart = joined.startIndex
        for line in lines {
            guard let lineRange = joined.range(of: line, range: searchStart..<joined.endIndex) else {
                result.append(line)
                continue
            }
            searchStart = lineRange.upperBound
            let overlapsDate = matches.contains { match in
                match.range.lowerBound < lineRange.upperBound && match.range.upperBound > lineRange.lowerBound
            }
            if !overlapsDate {
                result.append(line)
            }
        }
        return result
    }

    /// Flyers often split a date and a time across two lines ("Saturday,
    /// May 9" / "10am - 2pm"). `AskDateParser` reads the lines joined by
    /// newlines so it can still see both, but may report them as two
    /// separate matches — one day-only, one time-only (defaulted to
    /// today's date). When there's exactly one day-only match, its date is
    /// combined with the first time-bearing match's hour/minute; otherwise
    /// every match is kept as its own candidate so nothing found is dropped.
    private static func resolvedStarts(
        from matches: [AskDateParser.Match],
        calendar: Calendar
    ) -> [(date: Date, hasTime: Bool)] {
        let dayMatches = matches.filter { !$0.hasTime }
        let timeMatches = matches.filter { $0.hasTime }
        guard !dayMatches.isEmpty, let time = timeMatches.first else {
            var seen = Set<TimeInterval>()
            return matches.compactMap { match in
                seen.insert(match.date.timeIntervalSince1970).inserted ? (match.date, match.hasTime) : nil
            }
        }
        let timeOfDay = calendar.dateComponents([.hour, .minute], from: time.date)
        var seen = Set<TimeInterval>()
        return dayMatches.compactMap { day -> (date: Date, hasTime: Bool)? in
            let merged = calendar.date(
                bySettingHour: timeOfDay.hour ?? 0,
                minute: timeOfDay.minute ?? 0,
                second: 0,
                of: day.date
            ) ?? day.date
            return seen.insert(merged.timeIntervalSince1970).inserted ? (merged, true) : nil
        }
    }
}
