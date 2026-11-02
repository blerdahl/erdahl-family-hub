import ActivityKit
import Foundation

/// Starts and ends the Lock Screen / Dynamic Island Live Activity that
/// mirrors an in-progress sleep, so it's best-effort by design: a denied or
/// unavailable Live Activity never blocks logging a sleep in
/// `JackNativeLogStore`, the only caller.
@MainActor
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    private init() {}

    func startSleep(childName: String, childID: String?, startedAt: Date) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = BrightDoorTimerAttributes(kind: .sleep, childName: childName, childID: childID)
        let state = BrightDoorTimerAttributes.ContentState(startedAt: startedAt)
        do {
            _ = try Activity<BrightDoorTimerAttributes>.request(
                attributes: attributes,
                content: ActivityContent(state: state, staleDate: nil)
            )
        } catch {
            // Live Activities are optional; logging still succeeds without one.
        }
    }

    /// Ends every running sleep activity. There should only ever be one, but
    /// ending "all" keeps this correct even if a previous launch left more
    /// than one running.
    func endSleepActivities() {
        Task {
            for activity in Activity<BrightDoorTimerAttributes>.activities where activity.attributes.kind == .sleep {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    /// Called once at launch: a sleep Live Activity can outlive the sleep it
    /// tracked if the app was killed before the matching "end" ran, so this
    /// clears it out when nothing is actually asleep anymore.
    func endStaleActivitiesIfNoSleepInProgress(sleepInProgress: Bool) {
        guard !sleepInProgress else { return }
        endSleepActivities()
    }
}
