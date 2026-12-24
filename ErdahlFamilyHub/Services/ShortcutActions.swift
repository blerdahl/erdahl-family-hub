import EventKit
import Foundation

/// Work behind the Siri shortcuts. Reads and writes through a fresh
/// `ReminderStore`/`HouseholdListStore` pair — the app's own CloudKit-synced
/// Groceries/House lists (see `HouseholdListStore`), not Apple Reminders —
/// so these shortcuts need no Reminders permission and never touch the
/// family's real Reminders lists. Building a fresh `FamilySyncStore` each
/// call, rather than reaching for a shared instance, is the same pattern
/// `currentAdults()`/`currentOnDutyPersonName()` below already use: each one
/// reads the on-disk cache immediately and refreshes from CloudKit, so a
/// Siri call never needs the full `AppGraph` to already be running.
@MainActor
enum ShortcutActions {
    static func addGrocery(title rawTitle: String) async throws -> String {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            return "Say the grocery item to add."
        }
        let reminders = FamilyCloudAppDelegate.sharedReminders ?? makeReminderStore()
        await reminders.refresh()
        let key = PantryName.matchKey(title)
        if !key.isEmpty, reminders.groceryItems.contains(where: { !$0.isCompleted && PantryName.matchKey($0.title) == key }) {
            return "\(title) is already on the grocery list."
        }
        try await reminders.addGrocery(title: title)
        return "Added \(title) to groceries."
    }

    static func addTask(title rawTitle: String, assignee: HouseholdPerson?) async throws -> String {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            return "Say the task to add."
        }
        let reminders = makeReminderStore()
        await reminders.refresh()
        var draft = TodoDraft.create(bucket: .house)
        draft.title = title
        draft.assignee = assignee
        _ = try await reminders.saveTodo(draft)
        if let assignee {
            return "Added \(title) to the house list for \(assignee.name(in: currentAdults()))."
        }
        return "Added \(title) to the house list."
    }

    static func overdueMessage(onlyMine: Bool) async throws -> String {
        let settings = HubSettings()
        let adults = currentAdults()
        let identity = settings.householdPerson.flatMap { AssigneeTag.resolvedPerson(stored: $0.rawValue, adults: adults) }
        if let identity, identity.rawValue != settings.householdPerson?.rawValue {
            settings.setHouseholdPerson(identity)
        }
        if onlyMine, identity == nil {
            return "Set Who am I in BrightDoor to hear your overdue tasks."
        }
        let reminders = makeReminderStore(settings: settings)
        await reminders.refresh()
        var overdue = reminders.houseItems.filter(\.isOverdue)
        if onlyMine {
            overdue = overdue.filter { $0.assignee == identity }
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
    /// fills from the native log the Kids tab shows.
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
        return JackLastFeedSpeech.message(snapshot: BrightDoorWidgetStore.read(childID: nil), now: now)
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
    /// plus the first few titles, from the app's own Groceries bucket (see
    /// `HouseholdListStore`). No Reminders permission is needed, so unlike
    /// the old Reminders-backed version this never has to ask for access
    /// mid-answer.
    static func groceryListMessage() async -> String {
        let reminders = makeReminderStore()
        await reminders.refresh()
        let open = reminders.groceryItems.filter { !$0.isCompleted }.sortedForShopping()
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

    /// Every custom list this device currently knows about, for
    /// `FamilyListEntityQuery` to offer/match by name — a fresh
    /// `ReminderStore` read the same way every other Siri action here reads
    /// the app's own CloudKit-synced storage.
    static func currentCustomLists() async -> [HouseholdListDefinition] {
        let reminders = makeReminderStore()
        await reminders.refresh()
        return reminders.customLists
    }

    /// "Add to Costco in BrightDoor" (Siri asks for the item) — adds `rawTitle` to the custom list named
    /// `rawListName`, skipping an obvious duplicate the same way
    /// `addGrocery` does, and never touching the Groceries bucket.
    static func addToCustomList(title rawTitle: String, listName rawListName: String) async throws -> String {
        let listName = rawListName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !listName.isEmpty else {
            return "Say which list to add to."
        }
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            return "Say what to add to \(listName)."
        }
        let reminders = makeReminderStore()
        await reminders.refresh()
        guard let list = matchList(named: listName, in: reminders.customLists) else {
            return "I couldn’t find a list named \(listName) in BrightDoor."
        }
        if HouseholdCustomListPlanner.isDuplicate(title: title, listID: list.id, items: reminders.customListItems) {
            return "\(title) is already on \(list.name)."
        }
        try await reminders.addCustomListItem(title: title, listID: list.id)
        return "Added \(title) to \(list.name)."
    }

    private static func matchList(named rawName: String, in lists: [HouseholdListDefinition]) -> HouseholdListDefinition? {
        let query = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        if let exact = lists.first(where: { $0.name.compare(query, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
            return exact
        }
        return lists.first {
            $0.name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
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

    /// A standalone `ReminderStore`, wired to its own fresh `FamilyCloud`/
    /// `FamilySyncStore`/`FamilyProfileStore` rather than any instance the
    /// running app might also have — `HouseholdListStore` (and the
    /// `FamilySyncStore` underneath it) reads the same on-disk cache and
    /// CloudKit zone either way, so a second, independent instance here
    /// sees the same data without needing `AppGraph` to exist.
    ///
    /// `HubSettings()` is constructed in the function body (this type is
    /// `@MainActor`), not as a default argument — default-argument
    /// expressions are evaluated in a nonisolated context and cannot call
    /// a main-actor initializer.
    private static func makeReminderStore(settings: HubSettings? = nil) -> ReminderStore {
        let resolvedSettings = settings ?? HubSettings()
        let cloud = FamilyCloud()
        let sync = FamilySyncStore(familyCloud: cloud)
        let familyProfile = FamilyProfileStore(familySync: sync, familyCloud: cloud)
        return ReminderStore(eventStore: EKEventStore(), settings: resolvedSettings, familySync: sync, familyProfile: familyProfile)
    }
}
