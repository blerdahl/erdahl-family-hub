import Foundation
import Observation

/// Which side is open on the phone's nursing timer — kept separate from the
/// watch's `BrightDoorWatchFeedKind` so this store isn't coupled to watch
/// types.
enum NursingSide: String, Codable, Equatable, Sendable {
    case left
    case right
}

/// A nursing session running on the phone: when it started, which side is
/// currently open, and how many seconds have already been banked for each
/// side from earlier segments (switching sides closes one segment and opens
/// another). Persisted as-is so the timer survives the sheet being dismissed
/// or the app being backgrounded. Mirrors the watch's `WatchNursingSession`.
struct NursingSession: Codable, Equatable, Sendable {
    var kidID: String
    var startedAt: Date
    var leftSeconds: Double
    var rightSeconds: Double
    var currentSide: NursingSide
    var segmentStartedAt: Date
}

/// Owns the one nursing session that can be running on the phone at a time —
/// started by a tap on Left/Right from `QuickFeedAmountSheet`,
/// `FeedLogEditorSheet`, or the Home/Kids "Feeding in progress" chip, kept
/// alive across the sheet being dismissed or the app relaunching in
/// `UserDefaults`, and resolved into a single breast `NativeLogEntry.feed`
/// when stopped. Mirrors `WatchNursingTimerStore`.
@MainActor
@Observable
final class NursingTimerStore {
    private(set) var session: NursingSession?
    private let defaults: UserDefaults
    private static let key = "phone.nursingSession"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        session = Self.load(from: defaults)
    }

    func start(kidID: String, side: NursingSide) {
        let now = Date()
        session = NursingSession(kidID: kidID, startedAt: now, leftSeconds: 0, rightSeconds: 0, currentSide: side, segmentStartedAt: now)
        save()
    }

    /// Starts a session for `kidID`/`side` if nothing is running, switches
    /// to `side` if a session is running on the other side, or does nothing
    /// if `side` is already the running side — the shared behavior behind
    /// tapping Left/Right in the timer UI, whether or not a session exists
    /// yet.
    func selectSide(kidID: String, side: NursingSide) {
        guard let current = session else {
            start(kidID: kidID, side: side)
            return
        }
        guard current.currentSide != side else { return }
        switchSide()
    }

    func switchSide() {
        guard var current = session else { return }
        commitOpenSegment(into: &current, until: Date())
        current.currentSide = current.currentSide == .left ? .right : .left
        current.segmentStartedAt = Date()
        session = current
        save()
    }

    func cancel() {
        session = nil
        defaults.removeObject(forKey: Self.key)
    }

    /// Closes the open segment, clears the persisted session, and returns
    /// what to write as a breast `NativeLogEntry.feed` — nil if nothing is
    /// running.
    func stopAndSave() -> (kidID: String, startedAt: Date, leftSeconds: Double?, rightSeconds: Double?)? {
        guard var current = session else { return nil }
        commitOpenSegment(into: &current, until: Date())
        session = nil
        defaults.removeObject(forKey: Self.key)
        return (
            kidID: current.kidID,
            startedAt: current.startedAt,
            leftSeconds: current.leftSeconds > 0 ? current.leftSeconds : nil,
            rightSeconds: current.rightSeconds > 0 ? current.rightSeconds : nil
        )
    }

    /// Whole-session elapsed time (session start through now), including
    /// the currently open segment.
    func elapsedSeconds(now: Date = Date()) -> Double {
        guard let session else { return 0 }
        return max(0, now.timeIntervalSince(session.startedAt))
    }

    /// `side`'s running total, including the currently open segment if
    /// `side` is the active one.
    func seconds(for side: NursingSide, now: Date = Date()) -> Double {
        guard let session else { return 0 }
        let base = side == .left ? session.leftSeconds : session.rightSeconds
        guard session.currentSide == side else { return base }
        return base + max(0, now.timeIntervalSince(session.segmentStartedAt))
    }

    /// Left plus right banked time, including the currently open segment —
    /// the same total `stopAndSave` would write. Lets the UI decide whether
    /// to prompt before a short session is saved without having to call
    /// `stopAndSave` to find out.
    func bankedSeconds(now: Date = Date()) -> Double {
        seconds(for: .left, now: now) + seconds(for: .right, now: now)
    }

    private func commitOpenSegment(into session: inout NursingSession, until now: Date) {
        let elapsed = max(0, now.timeIntervalSince(session.segmentStartedAt))
        if session.currentSide == .left {
            session.leftSeconds += elapsed
        } else {
            session.rightSeconds += elapsed
        }
    }

    private func save() {
        guard let session, let data = try? JSONEncoder().encode(session) else { return }
        defaults.set(data, forKey: Self.key)
    }

    private static func load(from defaults: UserDefaults) -> NursingSession? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(NursingSession.self, from: data)
    }
}
