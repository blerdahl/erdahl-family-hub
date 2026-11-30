import ActivityKit
import Foundation

/// Starts and ends the Lock Screen / Dynamic Island Live Activities that
/// mirror an in-progress sleep or a running feed (nursing) timer. Best-effort
/// by design: a denied or unavailable Live Activity never blocks logging a
/// sleep in `JackNativeLogStore`, or the on-phone nursing timer.
@MainActor
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    private init() {}

    func startSleep(childName: String, childID: String?, startedAt: Date) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // A widget's `StartStopSleepIntent` starts the activity itself (so it
        // appears the instant the button is tapped, before the app has even
        // run) and `JackNativeLogStore` starts one too once it saves the
        // matching entry — guard against ending up with two for the same
        // child's sleep. Scoped to `childID` (rather than "any sleep
        // activity") so two kids can each have their own running at once.
        let state = BrightDoorTimerAttributes.ContentState(startedAt: startedAt)
        let existing = Activity<BrightDoorTimerAttributes>.activities.filter { $0.attributes.kind == .sleep && $0.attributes.childID == childID }
        guard existing.isEmpty else {
            // Same sleep saved again, e.g. its start time was edited: move
            // the running timer to the saved start instead of leaving it
            // counting from the old one.
            Task {
                for activity in existing where activity.content.state.startedAt != startedAt {
                    await activity.update(ActivityContent(state: state, staleDate: nil))
                }
            }
            return
        }
        let attributes = BrightDoorTimerAttributes(kind: .sleep, childName: childName, childID: childID)
        do {
            _ = try Activity<BrightDoorTimerAttributes>.request(
                attributes: attributes,
                content: ActivityContent(state: state, staleDate: nil)
            )
        } catch {
            // Live Activities are optional; logging still succeeds without one.
        }
    }

    /// Ends the running sleep activity for `childID`, or every running sleep
    /// activity when `childID` is nil (used for best-effort cleanup where the
    /// caller doesn't know which kid's sleep just ended).
    func endSleepActivities(childID: String? = nil) {
        Task {
            for activity in Activity<BrightDoorTimerAttributes>.activities where activity.attributes.kind == .sleep {
                if let childID, activity.attributes.childID != childID { continue }
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    /// Starts the Lock Screen / Dynamic Island timer for a running nursing
    /// session (Settings > Notifications > Engagement "Feed timer Live
    /// Activity"). Best-effort, and never more than one per kid.
    ///
    /// Ending an existing activity is async, so a quick stop-then-start (or
    /// a session that replaces another) can still see the old one in
    /// `Activity.activities`. The previous version returned early in that
    /// case and never started the new timer, and the in-flight end then
    /// dismissed whatever was left. End any feed activity that isn't this
    /// exact session, then start if needed.
    func startFeed(childName: String, childID: String?, startedAt: Date) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        Task {
            var alreadyShowing = false
            for activity in Activity<BrightDoorTimerAttributes>.activities where activity.attributes.kind == .feed {
                let sameSession = activity.attributes.childID == childID && activity.content.state.startedAt == startedAt
                if sameSession, !alreadyShowing {
                    alreadyShowing = true
                    continue
                }
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            guard !alreadyShowing else { return }
            let attributes = BrightDoorTimerAttributes(kind: .feed, childName: childName, childID: childID)
            let state = BrightDoorTimerAttributes.ContentState(startedAt: startedAt)
            do {
                _ = try Activity<BrightDoorTimerAttributes>.request(
                    attributes: attributes,
                    content: ActivityContent(state: state, staleDate: nil)
                )
            } catch {
                // Live Activities are optional; the nursing timer works without one.
            }
        }
    }

    /// Ends every running feed Live Activity (only one nursing session can
    /// run on the phone at a time).
    func endFeedActivities() {
        Task {
            for activity in Activity<BrightDoorTimerAttributes>.activities where activity.attributes.kind == .feed {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    /// Ends every BrightDoor Live Activity (used when this phone's data is
    /// deleted or it leaves the family).
    func endAllActivities() {
        Task {
            for activity in Activity<BrightDoorTimerAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    /// Called once at launch: a sleep Live Activity can outlive the sleep it
    /// tracked if the app was killed before the matching "end" ran, so this
    /// clears out any activity whose kid isn't actually asleep anymore —
    /// each kid's activity is judged independently rather than all-or-nothing.
    ///
    /// Also runs whenever synced records change, so a sleep a partner ended
    /// on their phone stops ticking here too. Kids with a widget-queued
    /// sleep start that the app hasn't drained yet count as asleep, and a
    /// just-started activity gets a short grace period: a widget's
    /// `StartStopSleepIntent` starts the activity before it queues the log.
    func endStaleActivities(
        activeKidIDs: Set<String>,
        activeFeed: (childID: String, startedAt: Date)? = nil,
        now: Date = Date()
    ) {
        let asleep = activeKidIDs.union(BrightDoorPendingLogStore.pendingSleepKidIDs())
        Task {
            for activity in Activity<BrightDoorTimerAttributes>.activities {
                if now.timeIntervalSince(activity.content.state.startedAt) < 120 { continue }
                switch activity.attributes.kind {
                case .sleep:
                    guard let childID = activity.attributes.childID, asleep.contains(childID) else {
                        await activity.end(nil, dismissalPolicy: .immediate)
                        continue
                    }
                case .feed:
                    let sameSession = activity.attributes.childID == activeFeed?.childID
                        && activity.content.state.startedAt == activeFeed?.startedAt
                    if !sameSession {
                        await activity.end(nil, dismissalPolicy: .immediate)
                    }
                }
            }
        }
    }
}
