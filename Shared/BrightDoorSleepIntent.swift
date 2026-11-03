import ActivityKit
import AppIntents
import Foundation
import WidgetKit

/// Toggles sleep for BrightDoor's selected child from a widget button or the
/// sleep Live Activity's Stop button.
///
/// Conforms to `LiveActivityIntent` (where available) so the system runs
/// `perform()` in BrightDoor's own process rather than the widget
/// extension's — `Activity<BrightDoorTimerAttributes>.request` only
/// succeeds from the app itself. That's also why this file carries dual
/// target membership (app + `BrightDoorWidgets`, see project.pbxproj):
/// the OS needs this exact type compiled into the app to actually have
/// something to run there, while the widget target needs it too so
/// `Button(intent:)` can reference it from a widget or the Live Activity.
///
/// `perform()` only touches the app group snapshot, the pending-log queue,
/// and `LiveActivityManager` — never `JackNativeLogStore` or
/// `FamilySyncStore` directly, since those live only in the app target and
/// this file must also build standalone in the widget extension target.
/// The real, synced `NativeLogEntry` gets written when the app is next
/// foregrounded and drains the pending queue — see
/// `JackNativeLogStore.drainPendingWidgetLogs()`.
struct StartStopSleepIntent: AppIntent {
    static var title: LocalizedStringResource = "Start or Stop Sleep"
    static var description = IntentDescription("Starts or ends sleep for the chosen child.")
    static var openAppWhenRun = false

    /// Which kid to toggle sleep for. A widget configured with
    /// `SelectChildIntent` passes its chosen `ChildEntity` in; Siri/
    /// Shortcuts (or an unconfigured widget) leaves this nil, which falls
    /// back to `BrightDoorWidgetStore.defaultChildID()` — the app's
    /// currently-selected kid.
    @Parameter(title: "Child")
    var child: ChildEntity?

    init() {}

    init(child: ChildEntity?) {
        self.child = child
    }

    func perform() async throws -> some IntentResult {
        guard let childID = child?.id ?? BrightDoorWidgetStore.defaultChildID(),
              let snapshot = BrightDoorWidgetStore.read(childID: childID) else {
            return .result()
        }
        let now = Date()
        var updated = snapshot

        if let activeSleepEntryID = snapshot.activeSleepEntryID {
            await LiveActivityManager.shared.endSleepActivities(childID: childID)
            BrightDoorPendingLogStore.append(
                PendingWidgetLogEntry(id: activeSleepEntryID, kidID: childID, action: .sleepEnd, at: now)
            )
            updated.sleepStartedAt = nil
            updated.activeSleepEntryID = nil
            updated.confirmationText = "Woke up \(BrightDoorTimeText.short(now))"
        } else {
            let newID = UUID().uuidString
            await LiveActivityManager.shared.startSleep(childName: snapshot.childName, childID: childID, startedAt: now)
            BrightDoorPendingLogStore.append(
                PendingWidgetLogEntry(id: newID, kidID: childID, action: .sleepStart, at: now)
            )
            updated.sleepStartedAt = now
            updated.activeSleepEntryID = newID
            updated.confirmationText = "\(snapshot.childName) is asleep"
        }
        updated.updatedAt = now
        BrightDoorWidgetStore.write(updated, forChildID: childID)
        BrightDoorWidgetReload.reload([.status, .sleep, .quickLog])
        return .result()
    }
}

@available(iOS 17.2, *)
extension StartStopSleepIntent: LiveActivityIntent {}
