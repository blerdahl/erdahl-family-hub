import Foundation
import UserNotifications

/// Single local notification ~10 minutes before the next predicted nap
/// window opens, scoped per kid. Scheduling again with the same identifier
/// (e.g. once a new sleep is logged and the estimate moves) replaces the
/// pending request outright — `UNUserNotificationCenter.add` does this for
/// a matching identifier — so there's never more than one pending per kid.
enum NapWindowNotifier {
    static let leadMinutes: Double = 10
    private static let identifierPrefix = "nap-window-"

    static func schedule(windowStart: Date, kidID: String, body: String) async {
        let fireDate = windowStart.addingTimeInterval(-leadMinutes * 60)
        guard fireDate.timeIntervalSinceNow > 1 else {
            cancel(kidID: kidID)
            return
        }
        let center = UNUserNotificationCenter.current()
        let granted = try? await center.requestAuthorization(options: [.alert, .sound])
        guard granted == true else { return }

        let content = UNMutableNotificationContent()
        content.title = "Nap window coming up"
        content.body = body
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: fireDate.timeIntervalSinceNow, repeats: false)
        let request = UNNotificationRequest(identifier: identifier(kidID: kidID), content: content, trigger: trigger)
        try? await center.add(request)
    }

    static func cancel(kidID: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier(kidID: kidID)])
    }

    /// Cancels every pending nap-window notification, regardless of kid —
    /// used when `HubSettings.napWindowNudgesEnabled` is turned off.
    static func cancelAll() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let ids = pending.map(\.identifier).filter { $0.hasPrefix(identifierPrefix) }
        guard !ids.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    private static func identifier(kidID: String) -> String { "\(identifierPrefix)\(kidID)" }
}
