import Foundation

/// One Firestore document, or one entry nested inside a `multi` batch document.
struct HuckleberryRawDocument {
    var id: String
    var fields: [String: Any]
}

struct HuckleberryDecodedLog: Equatable, Sendable {
    var feeds: [JackFeedEvent]
    var diapers: [JackDiaperEvent]
    var pumps: [JackPumpEvent]
    var sleeps: [JackSleepEvent]
    var skippedRecords: Int
}

/// Turns Huckleberry interval documents into app models.
///
/// History is stored two ways in the same subcollection: a normal document
/// with a top-level `start` (Unix seconds), and a batch document
/// `{ multi: true, data: { id: { start, ... } } }` whose nested times cannot
/// be filtered by Firestore. Both shapes are accepted. Rows that don't match
/// the known diaper, feed, or pump fields are skipped so a schema change
/// doesn't throw away the rows that still parse.
enum HuckleberryDecoder {
    static func decode(
        feedDocuments: [HuckleberryRawDocument],
        diaperDocuments: [HuckleberryRawDocument],
        pumpDocuments: [HuckleberryRawDocument],
        sleepDocuments: [HuckleberryRawDocument] = [],
        window: DateInterval
    ) -> HuckleberryDecodedLog {
        var skipped = 0
        let feeds = expand(feedDocuments, window: window, skipped: &skipped, parse: parseFeed)
        let diapers = expand(diaperDocuments, window: window, skipped: &skipped, parse: parseDiaper)
        let pumps = expand(pumpDocuments, window: window, skipped: &skipped, parse: parsePump)
        let sleeps = expand(sleepDocuments, window: window, skipped: &skipped, parse: parseSleep)
        return HuckleberryDecodedLog(
            feeds: dedupe(feeds),
            diapers: dedupe(diapers),
            pumps: dedupe(pumps),
            sleeps: dedupe(sleeps),
            skippedRecords: skipped
        )
    }

    /// `childs/{id}.birthdate` is a `yyyy-MM-dd` string or a Unix timestamp.
    /// Date-only strings are that calendar day, not UTC midnight.
    /// `feed/{child}.prefs.bottleUnits`, falling back to the last bottle's units.
    static func preferredUnits(fromFeedDocument fields: [String: Any]?) -> String? {
        guard let prefs = fields?["prefs"] as? [String: Any] else { return nil }
        if let units = prefs["bottleUnits"] as? String, VolumeUnit.parse(units) != nil {
            return units
        }
        let lastBottle = prefs["lastBottle"] as? [String: Any]
        if let units = lastBottle?["bottleUnits"] as? String, VolumeUnit.parse(units) != nil {
            return units
        }
        return nil
    }

    static func parseBirthdate(_ value: Any?, calendar: Calendar) -> Date? {
        guard let value else { return nil }
        if let string = value as? String {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = trimmed.split(separator: "-")
            if parts.count >= 3,
               let year = Int(parts[0]),
               let month = Int(parts[1]),
               let day = Int(parts[2].prefix(2)) {
                var components = DateComponents()
                components.year = year
                components.month = month
                components.day = day
                components.hour = 12
                return calendar.date(from: components)
            }
            if let parsed = ISO8601DateFormatter().date(from: trimmed) {
                return parsed
            }
        }
        if let map = value as? [String: Any] {
            return parseBirthdate(map["seconds"], calendar: calendar)
        }
        guard let seconds = normalizeEpochSeconds(number(value)) else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    private static func expand<Event>(
        _ documents: [HuckleberryRawDocument],
        window: DateInterval,
        skipped: inout Int,
        parse: (String, [String: Any], DateInterval, inout Int) -> Event?
    ) -> [Event] {
        var events: [Event] = []
        for document in documents {
            if bool(document.fields["multi"]) == true {
                let nested = document.fields["data"] as? [String: Any] ?? [:]
                if nested.isEmpty, document.fields["data"] != nil {
                    skipped += 1
                }
                for (nestedID, value) in nested {
                    guard let fields = value as? [String: Any] else {
                        skipped += 1
                        continue
                    }
                    if let event = parse(nestedID, fields, window, &skipped) {
                        events.append(event)
                    }
                }
                continue
            }
            if let event = parse(document.id, document.fields, window, &skipped) {
                events.append(event)
            }
        }
        return events
    }

    private static func parseFeed(
        _ id: String,
        _ fields: [String: Any],
        _ window: DateInterval,
        _ skipped: inout Int
    ) -> JackFeedEvent? {
        guard let start = startDate(fields["start"]) else {
            skipped += 1
            return nil
        }
        guard window.contains(start) else { return nil }
        guard let kind = JackFeedKind(rawValue: string(fields["mode"])?.lowercased() ?? "") else {
            skipped += 1
            return nil
        }
        return JackFeedEvent(
            id: id,
            start: start,
            kind: kind,
            bottleAmount: number(fields["amount"]),
            bottleUnit: VolumeUnit.parse(string(fields["units"])),
            bottleType: string(fields["bottleType"]),
            leftSeconds: number(fields["leftDuration"]),
            rightSeconds: number(fields["rightDuration"])
        )
    }

    private static func parseDiaper(
        _ id: String,
        _ fields: [String: Any],
        _ window: DateInterval,
        _ skipped: inout Int
    ) -> JackDiaperEvent? {
        if bool(fields["isPotty"]) == true {
            return nil
        }
        guard let start = startDate(fields["start"]) else {
            skipped += 1
            return nil
        }
        guard window.contains(start) else { return nil }
        guard let kind = JackDiaperKind(rawValue: string(fields["mode"])?.lowercased() ?? "") else {
            skipped += 1
            return nil
        }
        return JackDiaperEvent(id: id, start: start, kind: kind)
    }

    private static func parsePump(
        _ id: String,
        _ fields: [String: Any],
        _ window: DateInterval,
        _ skipped: inout Int
    ) -> JackPumpEvent? {
        guard let start = startDate(fields["start"]) else {
            skipped += 1
            return nil
        }
        guard window.contains(start) else { return nil }
        let left = number(fields["leftAmount"])
        let right = number(fields["rightAmount"])
        let amount: Double?
        if left == nil, right == nil {
            amount = nil
        } else {
            let total = (left ?? 0) + (right ?? 0)
            amount = total.isFinite && total >= 0 ? total : nil
        }
        return JackPumpEvent(
            id: id,
            start: start,
            amount: amount,
            unit: VolumeUnit.parse(string(fields["units"]))
        )
    }

    /// Sleep intervals carry an `end` (or a `duration` in seconds) alongside
    /// `start`. A row with neither is counted as skipped rather than guessed at.
    private static func parseSleep(
        _ id: String,
        _ fields: [String: Any],
        _ window: DateInterval,
        _ skipped: inout Int
    ) -> JackSleepEvent? {
        guard let start = startDate(fields["start"]) else {
            skipped += 1
            return nil
        }
        guard window.contains(start) else { return nil }
        if let end = startDate(fields["end"]), end > start {
            return JackSleepEvent(id: id, start: start, end: end)
        }
        if let seconds = number(fields["duration"]), seconds.isFinite, seconds > 0 {
            return JackSleepEvent(id: id, start: start, end: start.addingTimeInterval(seconds))
        }
        skipped += 1
        return nil
    }

    private static func dedupe<Event: Identifiable>(_ events: [Event]) -> [Event] where Event.ID == String {
        var seen: Set<String> = []
        var unique: [Event] = []
        for event in events where seen.insert(event.id).inserted {
            unique.append(event)
        }
        return unique
    }

    /// Interval `start` is Unix seconds. A few legacy fields were milliseconds.
    private static func startDate(_ value: Any?) -> Date? {
        guard let seconds = normalizeEpochSeconds(number(value)) else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    private static func normalizeEpochSeconds(_ raw: Double?) -> Double? {
        guard let raw, raw.isFinite, raw > 0 else { return nil }
        if raw > 100_000_000_000 {
            return raw / 1000
        }
        return raw
    }

    private static func number(_ value: Any?) -> Double? {
        switch value {
        case let value as String:
            return Double(value.trimmingCharacters(in: .whitespacesAndNewlines))
        case let value as NSNumber:
            // `value is Bool` is also true for 0 and 1. Those are real bottle
            // amounts. A Firestore boolean is a CFBoolean, and nothing else is.
            if CFGetTypeID(value) == CFBooleanGetTypeID() {
                return nil
            }
            return value.doubleValue
        default:
            return nil
        }
    }

    private static func string(_ value: Any?) -> String? {
        if let value = value as? String { return value }
        return nil
    }

    private static func bool(_ value: Any?) -> Bool? {
        if let value = value as? Bool { return value }
        // Firestore sometimes bridges booleans as CFBoolean-backed numbers.
        if let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() {
            return number.boolValue
        }
        return nil
    }
}
