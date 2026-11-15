import Foundation
import Observation

/// A nursing session running on the watch: when it started, which side is
/// currently open, and how many seconds have already been banked for each
/// side from earlier segments (switching sides closes one segment and opens
/// another). Persisted as-is so the timer survives the app being closed.
struct WatchNursingSession: Codable, Equatable, Sendable {
    var kidID: String
    var startedAt: Date
    var leftSeconds: Double
    var rightSeconds: Double
    var currentSide: BrightDoorWatchFeedKind
    var segmentStartedAt: Date
}

/// Owns the one nursing session that can be running on the watch at a time —
/// started by a tap on Left/Right in `WatchQuickLogView`, kept alive across
/// app relaunches in `UserDefaults`, and resolved into a single
/// `BrightDoorWatchLogRequest` when stopped. Mirrors the phone's
/// `FeedLogEditorSheet` breast timer (`commitRunningElapsed`/`displaySeconds`),
/// just persisted instead of held in view `@State`.
@MainActor
@Observable
final class WatchNursingTimerStore {
    private(set) var session: WatchNursingSession?
    private static let key = "watch.nursingSession"

    init() {
        session = Self.load()
    }

    func start(kidID: String, side: BrightDoorWatchFeedKind) {
        let now = Date()
        session = WatchNursingSession(kidID: kidID, startedAt: now, leftSeconds: 0, rightSeconds: 0, currentSide: side, segmentStartedAt: now)
        save()
    }

    func switchSide() {
        guard var current = session else { return }
        commitOpenSegment(into: &current, until: Date())
        current.currentSide = current.currentSide == .breastLeft ? .breastRight : .breastLeft
        current.segmentStartedAt = Date()
        session = current
        save()
    }

    func cancel() {
        session = nil
        UserDefaults.standard.removeObject(forKey: Self.key)
    }

    /// Left plus right banked time, including the currently open segment —
    /// mirrors the phone's `NursingTimerStore.bankedSeconds`.
    func bankedSeconds(now: Date = Date()) -> Double {
        guard let session else { return 0 }
        let openElapsed = max(0, now.timeIntervalSince(session.segmentStartedAt))
        let left = session.leftSeconds + (session.currentSide == .breastLeft ? openElapsed : 0)
        let right = session.rightSeconds + (session.currentSide == .breastRight ? openElapsed : 0)
        return left + right
    }

    /// Closes the open segment, clears the persisted session, and returns
    /// the request to send to the phone — nil if there's nothing running.
    func stopAndSave() -> BrightDoorWatchLogRequest? {
        guard var current = session else { return nil }
        commitOpenSegment(into: &current, until: Date())
        session = nil
        UserDefaults.standard.removeObject(forKey: Self.key)
        return .breastFeed(
            kidID: current.kidID,
            leftSeconds: current.leftSeconds > 0 ? current.leftSeconds : nil,
            rightSeconds: current.rightSeconds > 0 ? current.rightSeconds : nil,
            at: current.startedAt
        )
    }

    private func commitOpenSegment(into session: inout WatchNursingSession, until now: Date) {
        let elapsed = max(0, now.timeIntervalSince(session.segmentStartedAt))
        if session.currentSide == .breastLeft {
            session.leftSeconds += elapsed
        } else {
            session.rightSeconds += elapsed
        }
    }

    private func save() {
        guard let session, let data = try? BrightDoorWatchCoding.encoder.encode(session) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }

    private static func load() -> WatchNursingSession? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? BrightDoorWatchCoding.decoder.decode(WatchNursingSession.self, from: data)
    }
}
