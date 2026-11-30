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
                fields: feedFields(for: request)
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
            // A stop queued on the watch while the phone was out of reach
            // can arrive after a newer sleep was started on the phone; it
            // belongs to the earlier sleep, so it must not end this one
            // before it began.
            guard request.at >= active.start else { return .notAsleep }
            active.sleep?.end = request.at
            return .stopSleep(active)
        }
    }

    /// A timed watch session carries its own `leftSeconds`/`rightSeconds`
    /// and wins regardless of `feedKind`. Without those, a `breastLeft`/
    /// `breastRight` tap is an old queued message from before the on-watch
    /// timer existed — written as a breast feed with no duration, rather
    /// than guessing at one.
    private static func feedFields(for request: BrightDoorWatchLogRequest) -> NativeFeedFields {
        if request.leftSeconds != nil || request.rightSeconds != nil {
            return NativeFeedFields(feedKind: .breast, leftSeconds: request.leftSeconds, rightSeconds: request.rightSeconds)
        }
        switch request.feedKind ?? .bottle {
        case .bottle:
            return NativeFeedFields(feedKind: .bottle)
        case .breastLeft, .breastRight:
            return NativeFeedFields(feedKind: .breast)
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
