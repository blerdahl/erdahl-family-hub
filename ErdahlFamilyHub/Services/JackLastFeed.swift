import Foundation

/// The last feed from the most recent Huckleberry summary on this iPhone.
/// Siri reads it without opening Huckleberry again. It is not the shared
/// record — both phones load Huckleberry on their own.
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
    static func message(record: JackLastFeedRecord?, now: Date) -> String {
        guard let record else {
            return "No Huckleberry summary on this iPhone yet. Open Jack in Erdahl Family Hub and sign in."
        }
        let name = record.childName.nilIfBlank ?? "Jack"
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
