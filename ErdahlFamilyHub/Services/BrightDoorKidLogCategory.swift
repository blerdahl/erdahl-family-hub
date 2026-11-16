import UserNotifications

/// Actionable notification category that lets a parent log a feed, diaper,
/// or sleep straight from the Lock Screen or Notification Center, without
/// opening BrightDoor. Attached to the "next dose OK" medicine reminder
/// (`JackMedicineNotifier`) — the only kid-related local notification
/// BrightDoor schedules today — since giving a dose and logging a feed or
/// diaper often happen in the same moment.
///
/// Each action runs the exact same logging code the Lock Screen widgets and
/// Siri Shortcuts do (`BrightDoorFeedLogging`/`BrightDoorDiaperLogging`/
/// `BrightDoorSleepLogging`, all in `Shared/`), so a log from a notification
/// queues through the same app-group pending-log path and reloads the same
/// widget timelines.
enum BrightDoorKidLogCategory {
    static let identifier = "BRIGHTDOOR_KID_LOG"
    /// Key a kid-related notification stores the child id under, so a
    /// multi-kid family's notification logs to the right child rather than
    /// whichever kid happens to be selected in the app.
    static let childIDKey = "brightDoorChildID"

    enum Action: String {
        case logFeed = "BRIGHTDOOR_LOG_FEED"
        case logDiaper = "BRIGHTDOOR_LOG_DIAPER"
        case startSleep = "BRIGHTDOOR_START_SLEEP"
    }

    /// Registers the category with iOS. Safe to call every launch —
    /// `setNotificationCategories` replaces BrightDoor's whole category set,
    /// and this is the only one BrightDoor defines today.
    static func register() {
        let logFeed = UNNotificationAction(identifier: Action.logFeed.rawValue, title: "Log a feed", options: [])
        let logDiaper = UNNotificationAction(identifier: Action.logDiaper.rawValue, title: "Log a diaper", options: [])
        let startSleep = UNNotificationAction(identifier: Action.startSleep.rawValue, title: "Start sleep", options: [])
        let category = UNNotificationCategory(
            identifier: identifier,
            actions: [logFeed, logDiaper, startSleep],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    /// The child id a kid-related notification should log for, read back
    /// from the tapped notification's `userInfo`. `nil` (no id stored, or
    /// an older notification scheduled before this existed) falls back to
    /// the app's default child the same way every quick-log `AppIntent`
    /// already does — see `BrightDoorIntentChild.resolve`.
    static func child(fromUserInfo userInfo: [AnyHashable: Any]) -> ChildEntity? {
        guard let id = childID(fromUserInfo: userInfo) else { return nil }
        // Only `id` matters here — `BrightDoorIntentChild.resolve` looks up
        // the real snapshot (and name) by id, this is just a carrier.
        return ChildEntity(id: id, name: "")
    }

    static func childID(fromUserInfo userInfo: [AnyHashable: Any]) -> String? {
        guard let id = userInfo[childIDKey] as? String, !id.isEmpty else { return nil }
        return id
    }

    /// Runs the action through the same shared logging helpers the widgets
    /// and Siri Shortcuts use, including the widget-timeline reload each
    /// one already does internally.
    static func perform(_ action: Action, child: ChildEntity?) async {
        switch action {
        case .logFeed:
            _ = BrightDoorFeedLogging.perform(child: child, ounces: 0)
        case .logDiaper:
            _ = BrightDoorDiaperLogging.perform(kind: .wet, child: child)
        case .startSleep:
            _ = await BrightDoorSleepLogging.perform(child: child, command: .toggle)
        }
    }
}
