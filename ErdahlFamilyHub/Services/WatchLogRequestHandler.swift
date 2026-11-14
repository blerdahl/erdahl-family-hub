import Foundation

/// What a decoded watch log request should do, pulled out of
/// `PhoneWatchSessionManager` so the premium gate and the sleep start/stop
/// rules (mirroring `AskActions.startSleep`/`stopSleep` — never a second
/// active sleep, and stopping with none active is a no-op) are testable
/// without a real `WCSession`.
enum WatchLogOutcome: Equatable {
    /// Create this new entry (a feed, a diaper, or a sleep start).
    case write(NativeLogEntry)
    /// Save this copy of the already-active sleep entry, with `end` set.
    case stopSleep(NativeLogEntry)
    case rejectedNotPremium
    case alreadyAsleep
    case notAsleep
}

enum WatchLogRequestHandler {
    /// Duration recorded for a watch breast-feed tap, which (unlike the
    /// phone's `FeedLogSection` timer) has no on-watch stopwatch — long
    /// enough to read as a real nursing session in the dashboard/insights
    /// that key off `leftSeconds`/`rightSeconds`, short of guessing at an
    /// actual duration the wearer never entered.
    static let quickNursingSeconds: Double = 300

    static func decide(
        request: BrightDoorWatchLogRequest,
        isPremiumActive: Bool,
        activeSleep: NativeLogEntry?
    ) -> WatchLogOutcome {
        guard isPremiumActive else { return .rejectedNotPremium }
        switch request.action {
        case .feed:
            let entry = NativeLogEntry.feed(
                id: request.id,
                kidID: request.kidID,
                start: request.at,
                fields: feedFields(for: request.feedKind ?? .bottle)
            )
            return .write(entry)
        case .diaper:
            let entry = NativeLogEntry.diaper(
                id: request.id,
                kidID: request.kidID,
                start: request.at,
                kind: nativeDiaperKind(for: request.diaperKind ?? .wet)
            )
            return .write(entry)
        case .sleepStart:
            guard activeSleep == nil else { return .alreadyAsleep }
            return .write(.sleep(id: request.id, kidID: request.kidID, start: request.at))
        case .sleepStop:
            guard var active = activeSleep else { return .notAsleep }
            active.sleep?.end = request.at
            return .stopSleep(active)
        }
    }

    private static func feedFields(for kind: BrightDoorWatchFeedKind) -> NativeFeedFields {
        switch kind {
        case .bottle:
            return NativeFeedFields(feedKind: .bottle)
        case .breastLeft:
            return NativeFeedFields(feedKind: .breast, leftSeconds: quickNursingSeconds)
        case .breastRight:
            return NativeFeedFields(feedKind: .breast, rightSeconds: quickNursingSeconds)
        }
    }

    private static func nativeDiaperKind(for kind: BrightDoorWatchDiaperKind) -> JackDiaperKind {
        switch kind {
        case .wet: return .pee
        case .dirty: return .poo
        case .both: return .both
        }
    }
}
