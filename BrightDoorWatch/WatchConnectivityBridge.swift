import Foundation
import Observation
import WatchConnectivity

/// The watch side of the phone/watch bridge: reads the status snapshot the
/// phone pushes via `updateApplicationContext`, and sends quick-log requests
/// back with `sendMessage` — queuing them in `UserDefaults` when the phone
/// isn't reachable and flushing the queue once it is.
///
/// `WCSessionDelegate`'s methods are invoked by WatchConnectivity on its
/// own background queue, so each one is `nonisolated` and hops onto
/// `MainActor` with `Task { @MainActor in … }` before touching any stored
/// property — the same pattern the phone's `PhoneWatchSessionManager` uses.
@MainActor
@Observable
final class WatchConnectivityBridge: NSObject {
    private(set) var snapshot: BrightDoorWatchSnapshot = .empty
    private(set) var isReachable = false
    /// The phone's reason when it turned a quick log down ("Already
    /// asleep.", Premium needed, …), shown once so a rejected tap doesn't
    /// look the same as a logged one.
    var rejectionMessage: String?

    @ObservationIgnored private var pending: [BrightDoorWatchLogRequest] = []
    @ObservationIgnored private var isFlushing = false
    private static let pendingKey = "watch.pendingLogRequests"

    override init() {
        super.init()
        pending = Self.loadPending()
    }

    #if DEBUG
    func applyDemoSnapshot(_ snapshot: BrightDoorWatchSnapshot) {
        self.snapshot = snapshot
    }
    #endif

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func send(_ request: BrightDoorWatchLogRequest) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable, let payload = request.encodedContext() else {
            enqueue(request)
            return
        }
        session.sendMessage(payload, replyHandler: { [weak self] reply in
            guard let decoded = BrightDoorWatchLogResponse.decode(from: reply), !decoded.success else { return }
            let message = decoded.message.trimmingCharacters(in: .whitespacesAndNewlines)
            Task { @MainActor in
                self?.rejectionMessage = message.isEmpty ? "Your iPhone couldn't log that." : message
            }
        }, errorHandler: { [weak self] _ in
            Task { @MainActor in self?.enqueue(request) }
        })
    }

    private func enqueue(_ request: BrightDoorWatchLogRequest) {
        pending.append(request)
        savePending()
    }

    private func flushPending() {
        guard !isFlushing, !pending.isEmpty, WCSession.default.isReachable else { return }
        isFlushing = true
        let queued = pending
        pending = []
        savePending()
        for request in queued {
            send(request)
        }
        isFlushing = false
    }

    private func savePending() {
        guard let data = try? BrightDoorWatchCoding.encoder.encode(pending) else { return }
        UserDefaults.standard.set(data, forKey: Self.pendingKey)
    }

    private static func loadPending() -> [BrightDoorWatchLogRequest] {
        guard let data = UserDefaults.standard.data(forKey: pendingKey) else { return [] }
        return (try? BrightDoorWatchCoding.decoder.decode([BrightDoorWatchLogRequest].self, from: data)) ?? []
    }
}

extension WatchConnectivityBridge: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        let context = session.receivedApplicationContext
        Task { @MainActor in
            isReachable = session.isReachable
            #if DEBUG
            if WatchDemoSeed.isActive { flushPending(); return }
            #endif
            if let decoded = BrightDoorWatchSnapshot.decode(from: context) {
                snapshot = decoded
            }
            flushPending()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let decoded = BrightDoorWatchSnapshot.decode(from: applicationContext) else { return }
        Task { @MainActor in
            #if DEBUG
            if WatchDemoSeed.isActive { return }
            #endif
            snapshot = decoded
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            isReachable = session.isReachable
            if session.isReachable { flushPending() }
        }
    }
}
