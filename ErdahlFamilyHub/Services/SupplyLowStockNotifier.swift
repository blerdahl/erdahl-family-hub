import Foundation
import UserNotifications

/// One-off local notification for a diaper/wipes dip below the household's
/// threshold — fires almost immediately, since there's no future dose or
/// digest time to wait for; the dip is already happening when this is
/// called. Independent of `TaskNotificationScheduler`'s reconciled
/// due/digest plan, same reasoning as `JackMedicineNotifier`.
enum SupplyLowStockNotifier {
    private static let identifierPrefix = "supply-low-"

    static func schedule(itemID: String, title: String, body: String) async {
        let center = UNUserNotificationCenter.current()
        let granted = try? await center.requestAuthorization(options: [.alert, .sound])
        guard granted == true else { return }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: identifier(itemID: itemID), content: content, trigger: trigger)
        try? await center.add(request)
    }

    static func cancel(itemID: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier(itemID: itemID)])
    }

    /// Cancels every pending supply-low notification, regardless of which
    /// item or kid — used when `HubSettings.supplyNudgesEnabled` is turned off.
    static func cancelAll() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let ids = pending.map(\.identifier).filter { $0.hasPrefix(identifierPrefix) }
        guard !ids.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    private static func identifier(itemID: String) -> String { "\(identifierPrefix)\(itemID)" }
}
