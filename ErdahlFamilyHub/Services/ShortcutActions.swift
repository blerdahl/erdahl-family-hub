import EventKit
import Foundation

/// Work behind the Siri shortcuts. Uses the same list names, dedupe key, and
/// note tags as the screens. A fresh event store is enough: saving posts the
/// EventKit change the open app already watches.
@MainActor
enum ShortcutActions {
    static func addGrocery(title rawTitle: String) async throws -> String {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            return "Say the grocery item to add."
        }
        let eventStore = EKEventStore()
        try await prepareReminders(eventStore)
        let settings = HubSettings()
        guard let list = calendar(id: settings.groceriesListID, name: settings.groceriesListName, eventStore: eventStore) else {
            throw HubError(message: "Can’t find a Reminders list named “\(settings.groceriesListName)”.")
        }
        guard list.allowsContentModifications else {
            throw HubError(message: "“\(list.title)” is read-only.")
        }
        let existing = await fetchReminders(in: list, eventStore: eventStore)
        let seen = Set(existing.filter { !$0.isCompleted }.compactMap { reminder -> String? in
            let key = PantryName.matchKey(reminder.title ?? "")
            return key.isEmpty ? nil : key
        })
        let key = PantryName.matchKey(title)
        if !key.isEmpty, seen.contains(key) {
            return "\(title) is already on the grocery list."
        }
        let reminder = EKReminder(eventStore: eventStore)
        reminder.calendar = list
        reminder.title = title
        try eventStore.save(reminder, commit: true)
        return "Added \(title) to groceries."
    }

    static func addTask(title rawTitle: String, assignee: HouseholdPerson?) async throws -> String {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            return "Say the task to add."
        }
        let eventStore = EKEventStore()
        try await prepareReminders(eventStore)
        let settings = HubSettings()
        guard let list = calendar(id: settings.houseListID, name: settings.houseListName, eventStore: eventStore) else {
            throw HubError(message: "Can’t find a Reminders list named “\(settings.houseListName)”.")
        }
        guard list.allowsContentModifications else {
            throw HubError(message: "“\(list.title)” is read-only.")
        }
        let reminder = EKReminder(eventStore: eventStore)
        reminder.calendar = list
        reminder.title = title
        let adults = currentAdults()
        let notes = AssigneeTag.notes(applying: assignee, to: "", adults: adults)
        reminder.notes = notes.nilIfBlank
        try eventStore.save(reminder, commit: true)
        if let assignee {
            return "Added \(title) to the house list for \(assignee.name(in: adults))."
        }
        return "Added \(title) to the house list."
    }

    static func overdueMessage(onlyMine: Bool) async throws -> String {
        let eventStore = EKEventStore()
        try await prepareReminders(eventStore)
        let settings = HubSettings()
        let adults = currentAdults()
        let identity = settings.householdPerson.flatMap { AssigneeTag.resolvedPerson(stored: $0.rawValue, adults: adults) }
        if let identity, identity.rawValue != settings.householdPerson?.rawValue {
            settings.setHouseholdPerson(identity)
        }
        if onlyMine, identity == nil {
            return "Set Who am I in BrightDoor to hear your overdue tasks."
        }
        guard let list = calendar(id: settings.houseListID, name: settings.houseListName, eventStore: eventStore) else {
            throw HubError(message: "Can’t find a Reminders list named “\(settings.houseListName)”.")
        }
        let reminders = await fetchReminders(in: list, eventStore: eventStore)
        var overdue: [ReminderItem] = []
        for reminder in reminders {
            let item = ReminderStore.item(from: reminder, calendar: list, bucket: .house, adults: adults)
            guard item.isOverdue else { continue }
            if onlyMine, item.assignee != identity {
                continue
            }
            overdue.append(item)
        }
        overdue.sort { lhs, rhs in
            let left = lhs.dueDate ?? .distantPast
            let right = rhs.dueDate ?? .distantPast
            if left != right {
                return left < right
            }
            return lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle) == .orderedAscending
        }
        return spokenOverdue(overdue, onlyMine: onlyMine, person: identity, adults: adults)
    }

    /// Latest feed for `childID`, or the app's selected kid when `childID`
    /// is nil. Reads the per-kid widget snapshot, which `JackNativeLogStore`
    /// fills with the same native-plus-Huckleberry merge the Kids tab shows.
    /// Falls back to the on-device Huckleberry summary only when no snapshot
    /// has been written yet and nobody asked about a specific child.
    static func lastFeedMessage(childID: String? = nil, now: Date = Date()) -> String {
        if let childID {
            if let snapshot = BrightDoorWidgetStore.readExact(childID: childID) {
                return JackLastFeedSpeech.message(snapshot: snapshot, now: now)
            }
            if let known = BrightDoorWidgetStore.readChildren().first(where: { $0.id == childID })?.name.nilIfBlank {
                return "Open BrightDoor once so it can read \(known)’s last feed."
            }
            return JackLastFeedSpeech.message(snapshot: nil, now: now)
        }
        if let defaultID = BrightDoorWidgetStore.defaultChildID() {
            if let snapshot = BrightDoorWidgetStore.readExact(childID: defaultID) {
                return JackLastFeedSpeech.message(snapshot: snapshot, now: now)
            }
            return JackLastFeedSpeech.message(snapshot: nil, now: now)
        }
        if let snapshot = BrightDoorWidgetStore.read(childID: nil) {
            return JackLastFeedSpeech.message(snapshot: snapshot, now: now)
        }
        return JackLastFeedSpeech.message(record: JackLastFeedStore.load(), now: now)
    }

    private static func spokenOverdue(_ items: [ReminderItem], onlyMine: Bool, person: HouseholdPerson?, adults: [FamilyAdultProfile]) -> String {
        if items.isEmpty {
            if onlyMine, let person {
                return "Nothing assigned to \(person.name(in: adults)) is overdue on the house list."
            }
            return "Nothing on the house list is overdue."
        }
        let spoken = items.prefix(8).map { item in
            if !onlyMine, let assignee = item.assignee {
                return "\(item.displayTitle) (\(assignee.name(in: adults)))"
            }
            return item.displayTitle
        }
        var sentence = "\(items.count) overdue"
        if onlyMine, let person {
            sentence += " for \(person.name(in: adults))"
        }
        sentence += ": \(spoken.joined(separator: ", "))"
        if items.count > 8 {
            sentence += ", and \(items.count - 8) more"
        }
        sentence += "."
        return sentence
    }

    private static func currentAdults() -> [FamilyAdultProfile] {
        let cloud = FamilyCloud()
        let sync = FamilySyncStore(familyCloud: cloud)
        return FamilyProfileStore(familySync: sync, familyCloud: cloud).profile?.adults ?? []
    }

    private static func prepareReminders(_ eventStore: EKEventStore) async throws {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        if AccessMapping.reminders(status) == .notDetermined {
            _ = try await eventStore.requestFullAccessToReminders()
        }
        let updated = EKEventStore.authorizationStatus(for: .reminder)
        guard AccessMapping.reminders(updated) == .granted else {
            throw HubError(message: "Allow full Reminders access in BrightDoor, then try again.")
        }
    }

    private static func calendar(id: String?, name: String, eventStore: EKEventStore) -> EKCalendar? {
        let calendars = eventStore.calendars(for: .reminder)
        if let id, let match = calendars.first(where: { $0.calendarIdentifier == id }) {
            return match
        }
        let target = ListDefaults.normalizeListName(name)
        return calendars.first { ListDefaults.normalizeListName($0.title) == target }
    }

    private static func fetchReminders(in calendar: EKCalendar, eventStore: EKEventStore) async -> [EKReminder] {
        let predicate = eventStore.predicateForReminders(in: [calendar])
        return await withCheckedContinuation { continuation in
            eventStore.fetchReminders(matching: predicate) { reminders in
                continuation.resume(returning: reminders ?? [])
            }
        }
    }
}
