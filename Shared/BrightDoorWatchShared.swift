import Foundation

/// Phone/watch message and snapshot shapes for BrightDoor's Apple Watch app.
/// Foundation-only (no UIKit/WidgetKit/AppIntents) so this one file compiles
/// unchanged into both the iOS app target and the watch target — the two
/// processes never share a Swift module, so `WCSession`'s dictionaries are
/// the only thing they actually agree on.
enum BrightDoorWatchCoding {
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

/// Wraps a `Codable` value as the single `Data` entry `WCSession.updateApplicationContext`
/// and `sendMessage` dictionaries carry, since both sides otherwise have to
/// agree on a hand-written key/value shape for every message type.
protocol BrightDoorWatchPayload: Codable {
    static var payloadKey: String { get }
}

extension BrightDoorWatchPayload {
    func encodedContext() -> [String: Any]? {
        guard let data = try? BrightDoorWatchCoding.encoder.encode(self) else { return nil }
        return [Self.payloadKey: data]
    }

    static func decode(from context: [String: Any]) -> Self? {
        guard let data = context[payloadKey] as? Data else { return nil }
        return try? BrightDoorWatchCoding.decoder.decode(Self.self, from: data)
    }
}

// MARK: - Status snapshot (phone -> watch, via applicationContext)

/// One kid's glance, as display strings the phone already computed — the
/// watch never recomputes `JackSummary`/the next-feed estimate itself.
struct BrightDoorWatchKidStatus: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var lastFeedText: String?
    var lastDiaperText: String?
    var isAsleep: Bool
    var awakeOrAsleepText: String
    var nextFeedText: String?
    /// Absent from payloads encoded before this field existed, which decode
    /// it to `nil` since it's `Optional`.
    var nextNapText: String? = nil
}

struct BrightDoorWatchSnapshot: Codable, Equatable, Sendable, BrightDoorWatchPayload {
    static let payloadKey = "snapshot"

    var kids: [BrightDoorWatchKidStatus]
    var selectedKidID: String?
    /// `EntitlementStore.isPremiumActive` (includes a shared household
    /// purchase) — never the raw `isPremium` stored property.
    var isPremium: Bool
    var updatedAt: Date

    static let empty = BrightDoorWatchSnapshot(kids: [], selectedKidID: nil, isPremium: false, updatedAt: .distantPast)
}

// MARK: - Log requests (watch -> phone, via sendMessage)

enum BrightDoorWatchFeedKind: String, Codable, Sendable {
    case bottle
    case breastLeft
    case breastRight
}

enum BrightDoorWatchDiaperKind: String, Codable, Sendable {
    case wet
    case dirty
    case both
}

enum BrightDoorWatchActionKind: String, Codable, Sendable {
    case feed
    case diaper
    case sleepStart
    case sleepStop
}

struct BrightDoorWatchLogRequest: Codable, Equatable, Identifiable, Sendable, BrightDoorWatchPayload {
    static let payloadKey = "logRequest"

    var id: String
    var kidID: String
    var action: BrightDoorWatchActionKind
    var feedKind: BrightDoorWatchFeedKind?
    var diaperKind: BrightDoorWatchDiaperKind?
    var at: Date
    /// Seconds nursed on each side during a timed watch session — nil for a
    /// bottle, for an old queued `breastLeft`/`breastRight` tap, or for a
    /// side that wasn't used. Both absent from older encoded payloads
    /// decode to `nil` here, so a queued message from before the on-watch
    /// timer still decodes.
    var leftSeconds: Double? = nil
    var rightSeconds: Double? = nil

    static func feed(kidID: String, kind: BrightDoorWatchFeedKind, at: Date = Date()) -> BrightDoorWatchLogRequest {
        BrightDoorWatchLogRequest(id: UUID().uuidString, kidID: kidID, action: .feed, feedKind: kind, diaperKind: nil, at: at)
    }

    /// A nursing session timed on the watch, started at `at` and stopped
    /// later — `leftSeconds`/`rightSeconds` are the accumulated durations
    /// for each side actually used.
    static func breastFeed(kidID: String, leftSeconds: Double?, rightSeconds: Double?, at: Date) -> BrightDoorWatchLogRequest {
        let kind: BrightDoorWatchFeedKind = (rightSeconds ?? 0) > (leftSeconds ?? 0) ? .breastRight : .breastLeft
        return BrightDoorWatchLogRequest(id: UUID().uuidString, kidID: kidID, action: .feed, feedKind: kind, diaperKind: nil, at: at, leftSeconds: leftSeconds, rightSeconds: rightSeconds)
    }

    static func diaper(kidID: String, kind: BrightDoorWatchDiaperKind, at: Date = Date()) -> BrightDoorWatchLogRequest {
        BrightDoorWatchLogRequest(id: UUID().uuidString, kidID: kidID, action: .diaper, feedKind: nil, diaperKind: kind, at: at)
    }

    static func sleepStart(kidID: String, at: Date = Date()) -> BrightDoorWatchLogRequest {
        BrightDoorWatchLogRequest(id: UUID().uuidString, kidID: kidID, action: .sleepStart, feedKind: nil, diaperKind: nil, at: at)
    }

    static func sleepStop(kidID: String, at: Date = Date()) -> BrightDoorWatchLogRequest {
        BrightDoorWatchLogRequest(id: UUID().uuidString, kidID: kidID, action: .sleepStop, feedKind: nil, diaperKind: nil, at: at)
    }
}

struct BrightDoorWatchLogResponse: Codable, Equatable, Sendable, BrightDoorWatchPayload {
    static let payloadKey = "logResponse"

    var requestID: String
    var success: Bool
    var message: String
}

/// Interprets the phone's `sendMessage` reply. An empty or undecodable
/// dictionary used to be treated as success, so a failed decode on the
/// phone (which replies with `[:]`) left the watch silent after the tap
/// haptic — no "Not logged" alert.
enum BrightDoorWatchLogReply {
    static let fallbackMessage = "Your iPhone couldn't log that."

    /// `nil` means the phone logged the request. Any string should be
    /// shown on the "Not logged" alert.
    static func rejectionMessage(from reply: [String: Any]) -> String? {
        guard let decoded = BrightDoorWatchLogResponse.decode(from: reply) else {
            return fallbackMessage
        }
        guard !decoded.success else { return nil }
        let message = decoded.message.trimmingCharacters(in: .whitespacesAndNewlines)
        return message.isEmpty ? fallbackMessage : message
    }
}
