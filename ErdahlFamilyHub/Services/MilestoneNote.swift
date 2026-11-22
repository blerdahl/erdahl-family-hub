import Foundation

enum MilestoneKind: String, CaseIterable, Identifiable, Equatable {
    case weight
    case length
    case head
    case doctor
    case vaccine
    case first

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weight:
            return "Weight"
        case .length:
            return "Length"
        case .head:
            return "Head"
        case .doctor:
            return "Doctor"
        case .vaccine:
            return "Vaccine"
        case .first:
            return "First"
        }
    }

    var valueLabel: String {
        switch self {
        case .weight:
            return "Weight"
        case .length:
            return "Length"
        case .head:
            return "Head size"
        case .doctor:
            return "Visit"
        case .vaccine:
            return "Vaccine"
        case .first:
            return "What happened"
        }
    }

    var symbolName: String {
        switch self {
        case .weight:
            return "scalemass.fill"
        case .length:
            return "ruler"
        case .head:
            return "circle.fill"
        case .doctor:
            return "stethoscope"
        case .vaccine:
            return "cross.case.fill"
        case .first:
            return "star.fill"
        }
    }

    var placeholder: String {
        switch self {
        case .weight:
            return "8 lb 6 oz"
        case .length:
            return "21 in"
        case .head:
            return "14 in"
        case .doctor:
            return "2-week checkup"
        case .vaccine:
            return "Hepatitis B"
        case .first:
            return "First smile"
        }
    }
}

struct ParsedMilestone: Equatable {
    var kind: MilestoneKind
    var date: Date
    var includesTime: Bool
    var value: String
    var note: String
    var eventID: String?
    var weightPounds: Double?
    /// Which kid this milestone belongs to. Missing on a milestone saved
    /// before multiple kids existed — `MilestoneNote.entries` treats a
    /// missing id as the family's first kid (the legacy data owner).
    var kidID: String? = nil
}

struct MilestoneEntry: Identifiable, Equatable {
    var id: String
    var kind: MilestoneKind
    var date: Date
    var includesTime: Bool
    var value: String
    var note: String
    var eventID: String?
    var weightPounds: Double?
    var kidID: String? = nil

    var dateLabel: String {
        if includesTime {
            return date.formatted(date: .abbreviated, time: .shortened)
        }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}

struct MilestoneComposer: Equatable {
    var kind: MilestoneKind
    var date: Date
    var value: String
    var note: String

    static func create() -> MilestoneComposer {
        MilestoneComposer(kind: .weight, date: Date(), value: "", note: "")
    }
}

struct WeightPoint: Identifiable, Equatable {
    var id: String
    var date: Date
    var pounds: Double
}

/// Milestones are completed reminders on the shared milestones list
/// (`ListDefaults.milestones`, still matching `ListDefaults.legacyMilestones`).
/// The notes are the record both phones read:
///
/// ```
/// Milestone: weight
/// Date: 2026-10-29
/// Value: 8 lb 6 oz
/// Note: checkup
/// Kid-ID: <id>
/// ```
///
/// A doctor visit adds `Event-ID:` after the calendar event is saved.
enum MilestoneNote {
    static let poundsPerKilogram = 2.2046226218

    static func parse(notes: String, calendar: Calendar = .current) -> ParsedMilestone? {
        var kind: MilestoneKind?
        var dateText: String?
        var valueText: String?
        var noteText: String?
        var eventID: String?
        var kidID: String?
        for line in lines(in: notes) {
            if kind == nil, let raw = value(after: "milestone:", in: line) {
                kind = MilestoneKind(rawValue: raw.lowercased())
                continue
            }
            if dateText == nil, let raw = value(after: "date:", in: line) {
                dateText = raw
                continue
            }
            if valueText == nil, let raw = value(after: "value:", in: line) {
                valueText = raw
                continue
            }
            if noteText == nil, let raw = value(after: "note:", in: line) {
                noteText = raw
                continue
            }
            if eventID == nil, let raw = value(after: "event-id:", in: line), !raw.isEmpty {
                eventID = raw
                continue
            }
            if kidID == nil, let raw = value(after: "kid-id:", in: line), !raw.isEmpty {
                kidID = raw
                continue
            }
        }
        guard let kind, let dateText, let parsedDate = parseDate(dateText, calendar: calendar) else {
            return nil
        }
        let measurement = valueText ?? ""
        let pounds = kind == .weight ? pounds(from: measurement) : nil
        return ParsedMilestone(
            kind: kind,
            date: parsedDate.date,
            includesTime: parsedDate.includesTime,
            value: measurement,
            note: noteText ?? "",
            eventID: eventID,
            weightPounds: pounds,
            kidID: kidID
        )
    }

    static func notes(for milestone: ParsedMilestone, calendar: Calendar = .current) -> String {
        var kept = [
            "Milestone: \(milestone.kind.rawValue)",
            "Date: \(format(milestone.date, includesTime: milestone.includesTime, calendar: calendar))",
            "Value: \(milestone.value.trimmingCharacters(in: .whitespacesAndNewlines))"
        ]
        let note = milestone.note
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty {
            kept.append("Note: \(note)")
        }
        if let eventID = milestone.eventID?.nilIfBlank {
            kept.append("Event-ID: \(eventID)")
        }
        if let kidID = milestone.kidID?.nilIfBlank {
            kept.append("Kid-ID: \(kidID)")
        }
        return kept.joined(separator: "\n")
    }

    static func reminderTitle(kind: MilestoneKind, value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return kind.title
        }
        return "\(kind.title) · \(trimmed)"
    }

    static func entries(from items: [ReminderItem], calendar: Calendar = .current) -> [MilestoneEntry] {
        items.compactMap { item in
            guard let parsed = parse(notes: item.notes, calendar: calendar) else { return nil }
            return MilestoneEntry(
                id: item.id,
                kind: parsed.kind,
                date: parsed.date,
                includesTime: parsed.includesTime,
                value: parsed.value,
                note: parsed.note,
                eventID: parsed.eventID,
                weightPounds: parsed.weightPounds,
                kidID: parsed.kidID
            )
        }
        .sorted { lhs, rhs in
            if lhs.date != rhs.date {
                return lhs.date > rhs.date
            }
            return lhs.id < rhs.id
        }
    }

    /// Entries belonging to `kidID`, treating a missing `Kid-ID` (a
    /// milestone saved before multiple kids existed) as belonging to
    /// `firstKidID` — the family's original kid and legacy data owner.
    static func entries(from items: [ReminderItem], forKidID kidID: String, firstKidID: String?, calendar: Calendar = .current) -> [MilestoneEntry] {
        entries(from: items, calendar: calendar).filter { ($0.kidID ?? firstKidID) == kidID }
    }

    static func weightPoints(from entries: [MilestoneEntry]) -> [WeightPoint] {
        entries.compactMap { entry in
            guard let pounds = entry.weightPounds else { return nil }
            return WeightPoint(id: entry.id, date: entry.date, pounds: pounds)
        }
        .sorted { $0.date < $1.date }
    }

    /// A short "age at the time" label like "2 wks" or "4 mo", switching to
    /// weeks under two months and to years past two, the way parents
    /// usually talk about a baby's age.
    static func ageLabel(from birthdate: Date, to date: Date, calendar: Calendar = .current) -> String? {
        let start = calendar.startOfDay(for: birthdate)
        let end = calendar.startOfDay(for: date)
        guard end >= start else { return nil }
        let days = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        if days == 0 { return "Birth" }
        if days < 7 { return "\(days) day\(days == 1 ? "" : "s")" }
        if days < 60 {
            let weeks = days / 7
            return "\(weeks) \(weeks == 1 ? "wk" : "wks")"
        }
        let months = calendar.dateComponents([.month], from: start, to: end).month ?? 0
        if months < 24 {
            return "\(months) mo"
        }
        let years = months / 12
        let remainingMonths = months % 12
        guard remainingMonths > 0 else {
            return "\(years) \(years == 1 ? "yr" : "yrs")"
        }
        return "\(years)yr \(remainingMonths)mo"
    }

    /// Pounds for the chart. `8 lb 6 oz` is 8.375. A bare number is pounds.
    /// Kilograms and grams are converted. Anything else is not a weight.
    static func pounds(from raw: String) -> Double? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: ",", with: ".")
        guard !text.isEmpty else { return nil }
        if let combo = firstMatch(
            pattern: #"(\d+(?:\.\d+)?)\s*(?:lbs?|pounds?)\s*(\d+(?:\.\d+)?)\s*(?:oz|ounces?)"#,
            in: text
        ), let pounds = Double(combo[0]), let ounces = Double(combo[1]) {
            return pounds + ounces / 16.0
        }
        if let match = firstMatch(
            pattern: #"(\d+(?:\.\d+)?)\s*(lbs?|pounds?|kgs?|kilograms?|grams?|g|oz|ounces?)"#,
            in: text
        ), let value = Double(match[0]) {
            return convert(value, unit: match[1])
        }
        if let match = firstMatch(pattern: #"^\s*(\d+(?:\.\d+)?)\s*$"#, in: text),
           let value = Double(match[0]) {
            return value
        }
        return nil
    }

    private static func convert(_ value: Double, unit: String) -> Double {
        if unit.hasPrefix("lb") || unit.hasPrefix("pound") {
            return value
        }
        if unit.hasPrefix("kg") || unit.hasPrefix("kilogram") {
            return value * poundsPerKilogram
        }
        if unit == "g" || unit.hasPrefix("gram") {
            return value * poundsPerKilogram / 1000.0
        }
        if unit == "oz" || unit.hasPrefix("ounce") {
            return value / 16.0
        }
        return value
    }

    private static func parseDate(_ text: String, calendar: Calendar) -> (date: Date, includesTime: Bool)? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let date = date(from: trimmed, format: "yyyy-MM-dd HH:mm", calendar: calendar) {
            return (date, true)
        }
        if let date = date(from: trimmed, format: "yyyy-MM-dd", calendar: calendar) {
            return (date, false)
        }
        return nil
    }

    private static func format(_ date: Date, includesTime: Bool, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = includesTime ? "yyyy-MM-dd HH:mm" : "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func date(from text: String, format: String, calendar: Calendar) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter.date(from: text)
    }

    private static func firstMatch(pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range) else { return nil }
        var groups: [String] = []
        for index in 1..<match.numberOfRanges {
            let groupRange = match.range(at: index)
            guard let swiftRange = Range(groupRange, in: text) else { return nil }
            groups.append(String(text[swiftRange]))
        }
        return groups
    }

    private static func value(after prefix: String, in line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.lowercased().hasPrefix(prefix) else { return nil }
        return trimmed.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
    }

    private static func lines(in notes: String) -> [String] {
        notes
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
    }
}
