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

    /// Spoken status for "How's the baby doing" — today's feed count/last
    /// feed, today's sleep total, last diaper, and who's on duty. Reads the
    /// same per-kid widget snapshot `lastFeedMessage` does, plus a fresh
    /// on-duty read (same locally-cached-first `FamilySyncStore` pattern as
    /// `currentAdults()`) — never touches `JackNativeLogStore`/CloudKit
    /// directly, so it answers instantly even right after a cold Siri launch.
    static func babyStatusMessage(childID: String? = nil, now: Date = Date()) -> String {
        guard let snapshot = resolvedSnapshot(childID: childID) else {
            return "Open BrightDoor once so it can read the baby's status."
        }
        let name = snapshot.childName.nilIfBlank ?? "Your child"
        var parts: [String] = []

        if snapshot.todayFeedCount > 0, let lastFeedAt = snapshot.lastFeedAt {
            let count = snapshot.todayFeedCount
            parts.append("\(count) feed\(count == 1 ? "" : "s") today, last \(spokenAgo(JackSummary.timeSince(from: lastFeedAt, to: now)))")
        } else {
            parts.append("no feeds logged today")
        }

        if snapshot.todaySleepSeconds > 0 {
            parts.append("\(spokenDuration(snapshot.todaySleepSeconds)) of sleep today")
        }

        if let lastDiaperAt = snapshot.lastDiaperAt {
            let when = spokenAgo(JackSummary.timeSince(from: lastDiaperAt, to: now))
            if let kind = snapshot.lastDiaperKind?.nilIfBlank {
                parts.append("last diaper was \(kind.lowercased()) \(when)")
            } else {
                parts.append("last diaper \(when)")
            }
        }

        if let onDutyName = currentOnDutyPersonName(at: now) {
            parts.append("\(onDutyName) is on duty")
        }

        return "\(name): \(parts.joined(separator: ". "))."
    }

    /// Spoken grocery list summary for "What's on the grocery list" — count
    /// plus the first few titles, from the same Groceries `EKCalendar`
    /// `addGrocery` writes to. Read-only, so unlike `addGrocery` this never
    /// requests access mid-answer — if Reminders access isn't already
    /// granted, it just says so.
    static func groceryListMessage() async -> String {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        guard AccessMapping.reminders(status) == .granted else {
            return "Open BrightDoor and allow Reminders access, then ask again."
        }
        let eventStore = EKEventStore()
        let settings = HubSettings()
        guard let list = calendar(id: settings.groceriesListID, name: settings.groceriesListName, eventStore: eventStore) else {
            return "Can’t find a Reminders list named “\(settings.groceriesListName)”."
        }
        let adults = currentAdults()
        let fetched = await fetchReminders(in: list, eventStore: eventStore)
        let open = fetched
            .map { ReminderStore.item(from: $0, calendar: list, bucket: .groceries, adults: adults) }
            .filter { !$0.isCompleted }
            .sortedForShopping()
        guard !open.isEmpty else {
            return "The grocery list is empty."
        }
        let shown = open.prefix(5)
        var sentence = "\(open.count) item\(open.count == 1 ? "" : "s") on the grocery list: "
        sentence += shown.map(\.displayTitle).joined(separator: ", ")
        if open.count > shown.count {
            sentence += ", and \(open.count - shown.count) more"
        }
        sentence += "."
        return sentence
    }

    private static func resolvedSnapshot(childID: String?) -> BrightDoorWidgetSnapshot? {
        if let childID {
            return BrightDoorWidgetStore.readExact(childID: childID)
        }
        if let defaultID = BrightDoorWidgetStore.defaultChildID() {
            return BrightDoorWidgetStore.readExact(childID: defaultID)
        }
        return BrightDoorWidgetStore.read(childID: nil)
    }

    private static func currentOnDutyPersonName(at date: Date) -> String? {
        let cloud = FamilyCloud()
        let sync = FamilySyncStore(familyCloud: cloud)
        guard let shift = OnDutyShiftStore(familySync: sync).activeShift(at: date) else { return nil }
        let adults = FamilyProfileStore(familySync: sync, familyCloud: cloud).profile?.adults ?? []
        let name = HouseholdPerson(adultID: shift.personID).name(in: adults)
        return name == "Someone" ? nil : name
    }

    /// Lowercases the two non-"ago"-suffixed `JackSummary.timeSince` outputs
    /// ("Just now", "Yesterday") so they read naturally mid-sentence — same
    /// fix-up `JackLastFeedSpeech.spoken` applies for the last-feed answer.
    private static func spokenAgo(_ ago: String) -> String {
        if ago == "Just now" { return "just now" }
        if ago == "Yesterday" { return "yesterday" }
        return ago
    }

    private static func spokenDuration(_ seconds: Double) -> String {
        let totalMinutes = Int((seconds / 60).rounded())
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours == 0 {
            return minutes == 1 ? "1 minute" : "\(minutes) minutes"
        }
        let hourPart = hours == 1 ? "1 hour" : "\(hours) hours"
        guard minutes > 0 else { return hourPart }
        let minutePart = minutes == 1 ? "1 minute" : "\(minutes) minutes"
        return "\(hourPart) \(minutePart)"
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
