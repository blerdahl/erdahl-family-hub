import BackgroundTasks
import Foundation
import Observation
import UserNotifications

/// Local notifications for due reminders and one daily digest. There is no server.
/// iOS runs a background refresh only when it wants to, so the digest list is
/// refreshed on launch, when the app becomes active, when Reminders changes,
/// and by `BGAppRefreshTask` when iOS allows it.
@MainActor
@Observable
final class TaskNotificationScheduler {
    @ObservationIgnored private var reminders: ReminderStore?
    @ObservationIgnored private var settings: HubSettings?
    @ObservationIgnored private var familyProfile: FamilyProfileStore?
    @ObservationIgnored private var jackNativeLog: JackNativeLogStore?
    @ObservationIgnored private weak var navigation: HubNavigation?
    private var didRegister = false
    @ObservationIgnored private let bridge = NotificationCenterBridge()

    func start(reminders: ReminderStore, settings: HubSettings, navigation: HubNavigation, familyProfile: FamilyProfileStore, jackNativeLog: JackNativeLogStore) {
        self.reminders = reminders
        self.settings = settings
        self.navigation = navigation
        self.familyProfile = familyProfile
        self.jackNativeLog = jackNativeLog
        bridge.owner = self
        UNUserNotificationCenter.current().delegate = bridge
        BrightDoorKidLogCategory.register()
        TaskRefreshBox.scheduler = self
        guard !didRegister else { return }
        didRegister = true
        let identifier = TaskNotificationPlan.refreshIdentifier
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            let scheduler = TaskRefreshBox.scheduler
            Task { @MainActor in
                await scheduler?.handleBackgroundRefresh(refreshTask)
            }
        }
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            return false
        }
    }

    func choosePerson(
        _ person: HouseholdPerson?,
        settings: HubSettings,
        reminders: ReminderStore
    ) async {
        settings.setHouseholdPerson(person)
        if person != nil && (settings.dueNotificationsEnabled || settings.digestNotificationsEnabled) {
            _ = await requestAuthorization()
        }
        await reschedule(reminders: reminders, settings: settings)
    }

    func reschedule(reminders: ReminderStore, settings: HubSettings) async {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        let allowed = status == .authorized || status == .provisional || status == .ephemeral
        let tasks = uniqueTasks(from: reminders)
        let useByItems = uniqueUseByItems(from: reminders)
        let desired: [PlannedAlert]
        if allowed {
            let adults = familyProfile?.profile?.adults ?? []
            let identityName = settings.householdPerson.flatMap { person in
                adults.first { $0.id == person.rawValue }?.name
            }
            desired = TaskNotificationPlan.make(
                tasks: tasks,
                useByItems: useByItems,
                identity: settings.householdPerson,
                identityName: identityName,
                dueAlertsEnabled: settings.dueNotificationsEnabled,
                digestEnabled: settings.digestNotificationsEnabled,
                digestHour: settings.digestHour,
                digestMinute: settings.digestMinute,
                now: Date(),
                calendar: .current
            )
        } else {
            desired = []
        }
        await reconcile(desired, owned: Self.isOwnedByDueDigest, center: center)
    }

    /// Computes the Sunday "Week in review" notification fresh — the body text
    /// bakes in this moment's stats, so this is called again on every launch
    /// and foreground, same as `reschedule` above.
    func rescheduleWeeklySummary(
        reminders: ReminderStore,
        schedule: CalendarStore,
        jack: JackStore,
        settings: HubSettings
    ) async {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        let allowed = status == .authorized || status == .provisional || status == .ephemeral
        guard allowed, settings.weeklySummaryNotificationsEnabled else {
            await reconcile([], owned: Self.isWeeklySummary, center: center)
            return
        }
        let now = Date()
        let adults = familyProfile?.profile?.adults ?? []
        let summary = await WeeklySummary.load(reminders: reminders, schedule: schedule, jack: jack, adults: adults, now: now)
        let desired = WeeklySummaryPlan.make(
            summary: summary,
            now: now,
            hour: settings.weeklySummaryHour,
            minute: settings.weeklySummaryMinute
        ).map { [$0] } ?? []
        await reconcile(desired, owned: Self.isWeeklySummary, center: center)
    }

    /// Settings > Notifications > Engagement "Morning brief": one-shot
    /// alerts for the next `MorningBrief.daysAhead` mornings, each baked
    /// with what's known now. Rebuilt on launch, foreground, and data
    /// changes (same call sites as the weekly summary), so the next one is
    /// usually fresh; later ones still arrive if the app isn't opened.
    func rescheduleMorningBrief(
        reminders: ReminderStore,
        schedule: CalendarStore,
        jack: JackStore,
        settings: HubSettings
    ) async {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        let allowed = status == .authorized || status == .provisional || status == .ephemeral
        guard allowed, settings.morningBriefEnabled else {
            await reconcile([], owned: Self.isMorningBrief, center: center)
            return
        }
        let now = Date()
        let calendar = Calendar.current
        guard let firstFire = TaskNotificationPlan.nextDigestDate(
            after: now,
            hour: settings.morningBriefHour,
            minute: settings.morningBriefMinute,
            timeZone: calendar.timeZone
        ) else {
            await reconcile([], owned: Self.isMorningBrief, center: center)
            return
        }
        let openTodos = reminders.todos.filter { !$0.isCompleted }
        let groceryCount = reminders.groceryItems.filter { !$0.isCompleted }.count
        var desired: [PlannedAlert] = []
        for offset in 0..<MorningBrief.daysAhead {
            guard let fireDate = calendar.date(byAdding: .day, value: offset, to: firstFire) else { continue }
            let day = calendar.startOfDay(for: fireDate)
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day) else { continue }
            let events = schedule.events(on: day)
            let firstTimed = events.first { !$0.isAllDay }
            var input = MorningBriefInput(
                eventCount: events.count,
                firstEventTitle: firstTimed?.displayTitle,
                firstEventStart: firstTimed?.start,
                todosDue: openTodos.filter { item in
                    guard let due = item.dueDate else { return false }
                    return due < nextDay
                }.count,
                groceryCount: groceryCount
            )
            // "Yesterday" is only fully known for the very next morning.
            if offset == 0, let yesterday = calendar.date(byAdding: .day, value: -1, to: day) {
                let feeds = briefFeedDates(jack: jack)
                let diapers = briefDiaperDates(jack: jack)
                if feeds != nil || diapers != nil {
                    input.feedsYesterday = (feeds ?? []).filter { calendar.isDate($0, inSameDayAs: yesterday) }.count
                    input.diapersYesterday = (diapers ?? []).filter { calendar.isDate($0, inSameDayAs: yesterday) }.count
                }
            }
            desired.append(PlannedAlert(
                id: MorningBrief.identifier(dayOffset: offset),
                title: MorningBrief.title,
                body: MorningBrief.body(input, calendar: calendar),
                fireDate: fireDate,
                repeatsDaily: false,
                hour: nil,
                minute: nil,
                weekday: nil,
                timeZoneIdentifier: nil,
                threadIdentifier: MorningBrief.identifierPrefix
            ))
        }
        await reconcile(desired, owned: Self.isMorningBrief, center: center)
    }

    /// Feed dates for the selected kid, or nil when no kid is tracked.
    private func briefFeedDates(jack: JackStore) -> [Date]? {
        guard let kid = familyProfile?.selectedKid else { return nil }
        let isFirst = familyProfile?.isFirstKid(kid.id) ?? true
        let feeds = isFirst ? jack.feedEvents : (jackNativeLog?.feedEvents(forKidID: kid.id) ?? [])
        return feeds.filter(\.countsTowardFeedTally).map(\.start)
    }

    /// Wet/dirty diaper dates for the selected kid, or nil when no kid is tracked.
    private func briefDiaperDates(jack: JackStore) -> [Date]? {
        guard let kid = familyProfile?.selectedKid else { return nil }
        let isFirst = familyProfile?.isFirstKid(kid.id) ?? true
        let diapers = isFirst ? jack.diaperEvents : (jackNativeLog?.diaperEvents(forKidID: kid.id) ?? [])
        return diapers.filter { $0.kind != .dry }.map(\.start)
    }

    /// Settings > Notifications > Engagement "Sunday reset": one repeating
    /// Sunday alert with fixed wording, so rescheduling is cheap.
    func rescheduleSundayReset(settings: HubSettings) async {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        let allowed = status == .authorized || status == .provisional || status == .ephemeral
        guard allowed, settings.sundayResetEnabled,
              let alert = SundayReset.plan(now: Date(), hour: settings.sundayResetHour, minute: settings.sundayResetMinute) else {
            await reconcile([], owned: Self.isSundayReset, center: center)
            return
        }
        await reconcile([alert], owned: Self.isSundayReset, center: center)
    }

    private static func isSundayReset(_ identifier: String) -> Bool {
        identifier == SundayReset.notificationID
    }

    private static func isMorningBrief(_ identifier: String) -> Bool {
        identifier.hasPrefix(MorningBrief.identifierPrefix)
    }

    private static func isOwnedByDueDigest(_ identifier: String) -> Bool {
        identifier == TaskNotificationPlan.digestID
            || identifier.hasPrefix(TaskNotificationPlan.duePrefix)
            || identifier.hasPrefix(TaskNotificationPlan.useByPrefix)
    }

    private static func isWeeklySummary(_ identifier: String) -> Bool {
        identifier == TaskNotificationPlan.weeklySummaryID
    }

    /// Asks iOS for a refresh window. The system may ignore the request.
    func scheduleAppRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: TaskNotificationPlan.refreshIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Background App Refresh can be off, or the identifier can be rejected.
            // The next launch still rebuilds notifications.
        }
    }

    func handleBackgroundRefresh(_ task: BGAppRefreshTask) async {
        let work = Task { @MainActor in
            self.scheduleAppRefresh()
            guard let reminders, let settings else { return }
            await reminders.refresh()
            await self.reschedule(reminders: reminders, settings: settings)
            // `reminders.refresh()` already calls `FamilySyncStore.fetchAll()`,
            // which picks up whatever the other parent synced since this
            // device last woke. Silent CloudKit push covers the family zone
            // sooner when it's working; a `BGAppRefreshTask` wake is still
            // a useful catch-up if a push was missed. Drain
            // first so a widget tap queued while this device was in the
            // background turns into a real entry before the snapshot rebuilds.
            if let jackNativeLog {
                await jackNativeLog.drainPendingWidgetLogs()
                jackNativeLog.refreshWidgetSnapshots()
            }
        }
        task.expirationHandler = {
            work.cancel()
        }
        await work.value
        task.setTaskCompleted(success: !work.isCancelled)
    }

    func openTodos() {
        navigation?.tab = .todos
    }

    func openSundayReset() {
        navigation?.tab = .home
        navigation?.showSundayReset = true
    }

    func openHome() {
        navigation?.tab = .home
    }

    func openGroceries() {
        navigation?.tab = .groceries
    }

    func openWeeklyReview() {
        navigation?.showWeeklyReview = true
    }

    private func uniqueTasks(from reminders: ReminderStore) -> [NotifiableTask] {
        var seen = Set<String>()
        var tasks: [NotifiableTask] = []
        for item in reminders.todos + reminders.groceryItems {
            guard seen.insert(item.id).inserted else { continue }
            tasks.append(item.notifiableTask())
        }
        return tasks
    }

    private func uniqueUseByItems(from reminders: ReminderStore) -> [NotifiableUseBy] {
        reminders.pantryItems.compactMap { item -> NotifiableUseBy? in
            guard !item.isCompleted, let useByDate = item.dueDate else { return nil }
            return NotifiableUseBy(id: item.id, title: item.displayTitle, useByDate: useByDate)
        }
    }

    private func reconcile(
        _ desired: [PlannedAlert],
        owned: (String) -> Bool,
        center: UNUserNotificationCenter
    ) async {
        let pending = await center.pendingNotificationRequests()
        let ours = pending.filter { owned($0.identifier) }
        var pendingByID: [String: UNNotificationRequest] = [:]
        for request in ours {
            pendingByID[request.identifier] = request
        }
        let desiredByID = Dictionary(desired.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var remove: [String] = []
        for request in ours where desiredByID[request.identifier] == nil {
            remove.append(request.identifier)
        }
        var add: [PlannedAlert] = []
        for alert in desired {
            if let existing = pendingByID[alert.id] {
                if needsUpdate(existing, alert) {
                    remove.append(alert.id)
                    add.append(alert)
                }
            } else {
                add.append(alert)
            }
        }
        if !remove.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: remove)
        }
        for alert in add {
            guard let request = makeRequest(alert) else { continue }
            try? await center.add(request)
        }
    }

    private func needsUpdate(_ request: UNNotificationRequest, _ alert: PlannedAlert) -> Bool {
        if request.content.title != alert.title || request.content.body != alert.body {
            return true
        }
        guard let stored = storedFire(request) else { return true }
        return abs(stored - alert.fireDate.timeIntervalSince1970) > 45
    }

    private func storedFire(_ request: UNNotificationRequest) -> Double? {
        let value = request.content.userInfo[TaskNotificationPlan.fireTimestampKey]
        if let number = value as? NSNumber {
            return number.doubleValue
        }
        return value as? Double
    }

    private func makeRequest(_ alert: PlannedAlert) -> UNNotificationRequest? {
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
        content.sound = .default
        content.userInfo = [TaskNotificationPlan.fireTimestampKey: alert.fireDate.timeIntervalSince1970]
        if let threadIdentifier = alert.threadIdentifier {
            content.threadIdentifier = threadIdentifier
        }
        if let summaryArgument = alert.summaryArgument {
            content.summaryArgument = summaryArgument
        }
        let trigger: UNNotificationTrigger
        if alert.repeatsDaily {
            var components = DateComponents()
            components.hour = alert.hour
            components.minute = alert.minute
            components.weekday = alert.weekday
            components.timeZone = TimeZone(identifier: alert.timeZoneIdentifier ?? TaskNotificationPlan.centralTimeZoneID)
            trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        } else {
            let interval = alert.fireDate.timeIntervalSinceNow
            guard interval > 1 else { return nil }
            trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        }
        return UNNotificationRequest(identifier: alert.id, content: content, trigger: trigger)
    }

}

/// The background-task callback cannot capture the main-actor scheduler directly.
private enum TaskRefreshBox {
    nonisolated(unsafe) static weak var scheduler: TaskNotificationScheduler?
}

/// Holds the system notification callback. The scheduler stays a plain class so
/// SwiftUI can place it in the environment.
private final class NotificationCenterBridge: NSObject, UNUserNotificationCenterDelegate {
    nonisolated(unsafe) weak var owner: TaskNotificationScheduler?

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        // A kid-log action identifier never collides with the system's
        // default/dismiss action identifiers, so matching it here is enough
        // to tell a "Log a feed"/"Log a diaper"/"Start sleep" tap apart from an
        // ordinary tap on the notification body.
        if let action = BrightDoorKidLogCategory.Action(rawValue: response.actionIdentifier) {
            let child = BrightDoorKidLogCategory.child(fromUserInfo: response.notification.request.content.userInfo)
            Task { @MainActor in
                await BrightDoorKidLogCategory.perform(action, child: child)
                completionHandler()
            }
            return
        }
        let identifier = response.notification.request.identifier
        let opensTodos = identifier == TaskNotificationPlan.digestID
            || identifier.hasPrefix(TaskNotificationPlan.duePrefix)
        let opensGroceries = identifier.hasPrefix(TaskNotificationPlan.useByPrefix)
        let opensWeeklyReview = identifier == TaskNotificationPlan.weeklySummaryID
        let opensHome = identifier.hasPrefix(MorningBrief.identifierPrefix)
        let opensSundayReset = identifier == SundayReset.notificationID
        let currentOwner = owner
        Task { @MainActor in
            if opensTodos {
                currentOwner?.openTodos()
            } else if opensGroceries {
                currentOwner?.openGroceries()
            } else if opensWeeklyReview {
                currentOwner?.openWeeklyReview()
            } else if opensHome {
                currentOwner?.openHome()
            } else if opensSundayReset {
                currentOwner?.openSundayReset()
            }
            completionHandler()
        }
    }
}
