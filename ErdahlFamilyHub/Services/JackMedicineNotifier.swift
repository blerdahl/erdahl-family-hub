import Foundation
import UserNotifications

/// Optional local notification for "next dose OK" — fired only when a parent
/// turns it on for a specific logged dose. Independent of
/// `TaskNotificationScheduler`'s reconciled digest/due alerts, since this is
/// a one-off reminder tied to a single dose rather than a recurring plan.
enum JackMedicineNotifier {
    /// `childID` lets the "Log a feed"/"Log a diaper"/"Start sleep" actions on
    /// this notification (see `BrightDoorKidLogCategory`) log to the right
    /// kid in a multi-kid family; `nil` falls back to the app's default
    /// child the same way every other quick-log entry point does.
    static func schedule(doseID: String, medicineName: String, childName: String, childID: String?, lastDoseTime: Date, at date: Date) async {
        guard date.timeIntervalSinceNow > 1 else { return }
        let center = UNUserNotificationCenter.current()
        let granted = try? await center.requestAuthorization(options: [.alert, .sound])
        guard granted == true else { return }

        let content = UNMutableNotificationContent()
        content.title = title(childName: childName, medicineName: medicineName)
        content.body = body(lastDoseTime: lastDoseTime)
        content.sound = .default
        content.categoryIdentifier = BrightDoorKidLogCategory.identifier
        content.threadIdentifier = threadIdentifier(childID: childID)
        content.summaryArgument = childName
        if let childID {
            content.userInfo = [BrightDoorKidLogCategory.childIDKey: childID]
        }

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: date.timeIntervalSinceNow, repeats: false)
        let request = UNNotificationRequest(identifier: identifier(doseID: doseID), content: content, trigger: trigger)
        try? await center.add(request)
    }

    static func cancel(doseID: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier(doseID: doseID)])
    }

    /// e.g. "Jack: Acetaminophen OK to give again" — names the kid and the
    /// medicine up front so the Lock Screen reads clearly with no app context.
    static func title(childName: String, medicineName: String) -> String {
        "\(childName): \(medicineName) OK to give again"
    }

    /// e.g. "Last dose was at 2:15 PM. You can give the next one now." —
    /// `JackMedicineSchedule.timeLabel` matches how this time is shown in the
    /// Health section, and this never suggests a dose amount.
    static func body(lastDoseTime: Date) -> String {
        "Last dose was at \(JackMedicineSchedule.timeLabel(lastDoseTime)). You can give the next one now."
    }

    private static func threadIdentifier(childID: String?) -> String {
        "medicine-\(childID ?? "default")"
    }

    private static func identifier(doseID: String) -> String { "medicine-dose-\(doseID)" }
}
