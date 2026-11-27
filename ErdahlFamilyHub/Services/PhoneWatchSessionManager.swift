import Foundation
import WatchConnectivity

/// Bridges the Apple Watch app to the same `JackNativeLogStore.save`
/// write path `AskActions` uses, and keeps the watch's status glance
/// current via `applicationContext`.
///
/// `WCSessionDelegate`'s methods are invoked by WatchConnectivity on its
/// own background queue, so each one is `nonisolated` and hops onto
/// `MainActor` with `Task { @MainActor in … }` before touching any store —
/// the same pattern `WeatherStore` uses for its `CLLocationManagerDelegate`
/// callbacks.
@MainActor
final class PhoneWatchSessionManager: NSObject {
    private let jackNativeLog: JackNativeLogStore
    private let familyProfile: FamilyProfileStore
    private let entitlements: EntitlementStore
    private let jack: JackStore

    init(jackNativeLog: JackNativeLogStore, familyProfile: FamilyProfileStore, entitlements: EntitlementStore, jack: JackStore) {
        self.jackNativeLog = jackNativeLog
        self.familyProfile = familyProfile
        self.entitlements = entitlements
        self.jack = jack
        super.init()
    }

    /// Call once, from the app's entry point, so the phone is listening
    /// before the watch ever tries to reach it.
    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    /// Push the current kid roster and last logs. Called after a kid is
    /// added, renamed, or removed so the watch doesn't keep showing a
    /// child who is no longer in the family until the next incidental push.
    func refreshSnapshot() {
        pushSnapshot()
    }

    private func pushSnapshot() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        guard let context = currentSnapshot().encodedContext() else { return }
        try? session.updateApplicationContext(context)
    }

    private func currentSnapshot() -> BrightDoorWatchSnapshot {
        let kids = familyProfile.profile?.kids ?? []
        let now = Date()
        let statuses = kids.map { kid -> BrightDoorWatchKidStatus in
            let activeSleep = jackNativeLog.activeSleep(forKidID: kid.id)
            let summary = JackSummary.make(
                childName: kid.name,
                birthdate: kid.birthday,
                preferredUnits: nil,
                feeds: jackNativeLog.feedEvents(forKidID: kid.id),
                diapers: jackNativeLog.diaperEvents(forKidID: kid.id),
                pumps: [],
                sleeps: jackNativeLog.sleepEvents(forKidID: kid.id),
                activeSleepStart: activeSleep?.start,
                skippedRecords: 0,
                now: now,
                calendar: jack.calendar
            )
            let isAsleep = activeSleep != nil
            return BrightDoorWatchKidStatus(
                id: kid.id,
                name: kid.name.nilIfBlank ?? "Child",
                lastFeedText: Self.combined(ago: summary.lastFeedAgo, detail: summary.lastFeedText),
                lastDiaperText: Self.combined(ago: summary.lastDiaperAgo, detail: summary.lastDiaperText),
                isAsleep: isAsleep,
                awakeOrAsleepText: isAsleep ? "Asleep" : "Awake",
                nextFeedText: summary.nextFeed?.displayText,
                nextNapText: summary.nextNap?.displayText
            )
        }
        return BrightDoorWatchSnapshot(
            kids: statuses,
            selectedKidID: familyProfile.selectedKid?.id,
            isPremium: entitlements.isPremiumActive,
            updatedAt: now
        )
    }

    private static func combined(ago: String?, detail: String?) -> String? {
        guard let ago = ago?.nilIfBlank else { return nil }
        guard let detail = detail?.nilIfBlank else { return ago }
        return "\(detail) · \(ago)"
    }

    private func handle(_ request: BrightDoorWatchLogRequest) async -> BrightDoorWatchLogResponse {
        let outcome = WatchLogRequestHandler.decide(
            request: request,
            isPremiumActive: entitlements.isPremiumActive,
            activeSleep: jackNativeLog.activeSleep(forKidID: request.kidID)
        )
        switch outcome {
        case .write(let entry), .stopSleep(let entry):
            await jackNativeLog.save(entry)
            if familyProfile.isFirstKid(entry.kidID) {
                jack.recomputeFromCache()
            }
            pushSnapshot()
            let message = outcome.isStopSleep ? "Ended sleep." : "Logged."
            return BrightDoorWatchLogResponse(requestID: request.id, success: true, message: message)
        case .rejectedNotPremium:
            return BrightDoorWatchLogResponse(
                requestID: request.id,
                success: false,
                message: "Apple Watch logging is a BrightDoor Premium feature."
            )
        case .alreadyAsleep:
            return BrightDoorWatchLogResponse(requestID: request.id, success: false, message: "Already asleep.")
        case .notAsleep:
            return BrightDoorWatchLogResponse(requestID: request.id, success: false, message: "Not asleep.")
        }
    }
}

private extension WatchLogOutcome {
    var isStopSleep: Bool {
        if case .stopSleep = self { return true }
        return false
    }
}

extension PhoneWatchSessionManager: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in pushSnapshot() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        Task { @MainActor in pushSnapshot() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        guard let request = BrightDoorWatchLogRequest.decode(from: message) else {
            let failed = BrightDoorWatchLogResponse(
                requestID: (message["id"] as? String) ?? "",
                success: false,
                message: BrightDoorWatchLogReply.fallbackMessage
            )
            replyHandler(failed.encodedContext() ?? [:])
            return
        }
        Task { @MainActor in
            let response = await handle(request)
            replyHandler(response.encodedContext() ?? [:])
        }
    }
}
