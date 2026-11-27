import ActivityKit
import AppIntents
import Foundation

/// What a sleep intent should do. The widget button and the Action Button's
/// "Start or Stop Sleep" shortcut toggle. Siri says "start" or "stop" so
/// those phrases never do the opposite of what was asked.
enum BrightDoorSleepCommand: Equatable {
    case toggle
    case start
    case stop
}

enum BrightDoorSleepLogging {
    enum Decision: Equatable {
        case start
        case end(entryID: String)
        case alreadyAsleep
        case notAsleep
    }

    static func decision(activeSleepEntryID: String?, command: BrightDoorSleepCommand) -> Decision {
        switch command {
        case .toggle:
            if let activeSleepEntryID {
                return .end(entryID: activeSleepEntryID)
            }
            return .start
        case .start:
            if activeSleepEntryID != nil {
                return .alreadyAsleep
            }
            return .start
        case .stop:
            if let activeSleepEntryID {
                return .end(entryID: activeSleepEntryID)
            }
            return .notAsleep
        }
    }

    static func message(for decision: Decision, leadingName: String, timeText: String) -> String {
        switch decision {
        case .start:
            return "\(leadingName) is asleep."
        case .end:
            return "\(leadingName) woke up at \(timeText)."
        case .alreadyAsleep:
            return "\(leadingName) is already asleep."
        case .notAsleep:
            return "\(leadingName) isn’t asleep."
        }
    }

    /// Queues a sleep start or end through the app group, the same path the
    /// widget button uses, and returns the sentence Siri should speak.
    /// Already-asleep / not-asleep return without writing.
    static func perform(child: ChildEntity?, command: BrightDoorSleepCommand, now: Date = Date()) async -> String {
        guard let resolved = BrightDoorIntentChild.resolve(child) else {
            return BrightDoorIntentChild.unavailableMessage(for: child)
        }
        let decision = decision(activeSleepEntryID: resolved.snapshot.activeSleepEntryID, command: command)
        let message = message(for: decision, leadingName: resolved.leadingName, timeText: BrightDoorTimeText.short(now))
        var updated = resolved.snapshot
        updated.childID = updated.childID ?? resolved.id
        switch decision {
        case .alreadyAsleep, .notAsleep:
            return message
        case .start:
            let newID = UUID().uuidString
            await LiveActivityManager.shared.startSleep(childName: resolved.snapshot.childName, childID: resolved.id, startedAt: now)
            BrightDoorPendingLogStore.append(
                PendingWidgetLogEntry(id: newID, kidID: resolved.id, action: .sleepStart, at: now)
            )
            updated.sleepStartedAt = now
            updated.activeSleepEntryID = newID
        case .end(let entryID):
            await LiveActivityManager.shared.endSleepActivities(childID: resolved.id)
            BrightDoorPendingLogStore.append(
                PendingWidgetLogEntry(id: entryID, kidID: resolved.id, action: .sleepEnd, at: now)
            )
            updated.sleepStartedAt = nil
            updated.activeSleepEntryID = nil
        }
        updated.updatedAt = now
        updated.confirmationText = message
        BrightDoorWidgetStore.write(updated, forChildID: resolved.id)
        BrightDoorWidgetReload.reload([.status, .sleep, .quickLog])
        return message
    }
}

/// Toggles sleep for a child from a widget button, Shortcuts, or the
/// Action Button.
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
    static var description = IntentDescription("Starts sleep for the chosen child, or ends it if that child is already asleep.")
    static var openAppWhenRun = false

    /// Which kid to toggle sleep for. A widget configured with
    /// `SelectChildIntent` passes its chosen `ChildEntity` in. Siri,
    /// Shortcuts, and an unconfigured widget leave this nil, which uses
    /// the app's currently selected kid.
    @Parameter(title: "Child", requestValueDialog: IntentDialog("Which child?"))
    var child: ChildEntity?

    init() {}

    init(child: ChildEntity?) {
        self.child = child
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Start or stop sleep") {
            \.$child
        }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = await BrightDoorSleepLogging.perform(child: child, command: .toggle)
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

@available(iOS 17.2, *)
extension StartStopSleepIntent: LiveActivityIntent {}
