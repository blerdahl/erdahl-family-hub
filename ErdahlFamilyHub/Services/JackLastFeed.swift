import Foundation

/// The last feed from the most recent Huckleberry summary on this iPhone.
/// Siri prefers the per-kid widget snapshot (native logs merged with
/// Huckleberry, the same split the Kids tab uses) and only falls back to
/// this record before that snapshot exists. It is not the shared record —
/// both phones load Huckleberry on their own.
struct JackLastFeedRecord: Codable, Equatable {
    var childName: String
    var kind: String?
    var at: Date?
}

enum JackLastFeedStore {
    static let defaultsKey = "jackLastFeedRecord"

    static func save(_ record: JackLastFeedRecord, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(record) else { return }
        defaults.set(data, forKey: defaultsKey)
    }

    static func load(defaults: UserDefaults = .standard) -> JackLastFeedRecord? {
        guard let data = defaults.data(forKey: defaultsKey) else { return nil }
        return try? JSONDecoder().decode(JackLastFeedRecord.self, from: data)
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey)
    }
}

enum JackLastFeedSpeech {
    /// Spoken last-feed answer from the snapshot the Kids tab's widgets
    /// already store: native logs for every kid, and native merged with
    /// Huckleberry for the Huckleberry kid.
    static func message(snapshot: BrightDoorWidgetSnapshot?, now: Date) -> String {
        guard let snapshot else {
            return "Open BrightDoor once so it can read the last feed."
        }
        let name = snapshot.childName.nilIfBlank ?? "Your child"
        guard let at = snapshot.lastFeedAt else {
            return "\(name) doesn’t have a feed logged yet."
        }
        let when = spoken(JackSummary.timeSince(from: at, to: now))
        if let detail = detail(snapshot) {
            return "\(name) last ate \(when): \(detail)."
        }
        return "\(name) last ate \(when)."
    }

    static func detail(_ snapshot: BrightDoorWidgetSnapshot) -> String? {
        switch snapshot.lastFeedKindRaw {
        case "bottle":
            if let amount = snapshot.lastFeedAmountText?.nilIfBlank {
                return "\(amount) bottle"
            }
            return "a bottle"
        case "breast":
            if let amount = snapshot.lastFeedAmountText?.nilIfBlank {
                return "nursing, \(amount)"
            }
            return "nursing"
        case "solids":
            return "solids"
        default:
            return snapshot.lastFeedAmountText?.nilIfBlank
        }
    }

    static func message(record: JackLastFeedRecord?, now: Date) -> String {
        guard let record else {
            return "No Huckleberry summary yet. Open Kids in BrightDoor and sign in."
        }
        let name = record.childName.nilIfBlank ?? "Your child"
        guard let at = record.at else {
            return "\(name) doesn’t have a feed in the last week of Huckleberry."
        }
        let ago = JackSummary.timeSince(from: at, to: now)
        let when = spoken(ago)
        if let kind = record.kind?.nilIfBlank {
            return "\(name) last ate \(when): \(kind)."
        }
        return "\(name) last ate \(when)."
    }

    private static func spoken(_ ago: String) -> String {
        if ago == "Just now" {
            return "just now"
        }
        if ago == "Yesterday" {
            return "yesterday"
        }
        return ago
    }
}
