import Foundation
import UserNotifications

/// Optional local notification for "next dose OK" — fired only when a parent
/// turns it on for a specific logged dose. Independent of
/// `TaskNotificationScheduler`'s reconciled digest/due alerts, since this is
/// a one-off reminder tied to a single dose rather than a recurring plan.
enum JackMedicineNotifier {
    static func schedule(doseID: String, medicineName: String, at date: Date) async {
        guard date.timeIntervalSinceNow > 1 else { return }
        let center = UNUserNotificationCenter.current()
        let granted = try? await center.requestAuthorization(options: [.alert, .sound])
        guard granted == true else { return }

        let content = UNMutableNotificationContent()
        content.title = "Next dose OK"
        content.body = "\(medicineName)'s next dose can be given now."
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: date.timeIntervalSinceNow, repeats: false)
        let request = UNNotificationRequest(identifier: identifier(doseID: doseID), content: content, trigger: trigger)
        try? await center.add(request)
    }

    static func cancel(doseID: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier(doseID: doseID)])
    }

    private static func identifier(doseID: String) -> String { "medicine-dose-\(doseID)" }
}
