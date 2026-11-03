import Foundation

/// Live household data for Ask. The command parser and the on-device tools both
/// call this, so a phrase and a tool report the same facts.
@MainActor
final class AskToolHost {
    static var current: AskToolHost?

    let reminders: ReminderStore
    let schedule: CalendarStore
    let jack: JackStore
    let nativeLog: JackNativeLogStore
    let settings: HubSettings
    let familyProfile: FamilyProfileStore

    init(reminders: ReminderStore, schedule: CalendarStore, jack: JackStore, nativeLog: JackNativeLogStore, settings: HubSettings, familyProfile: FamilyProfileStore) {
        self.reminders = reminders
        self.schedule = schedule
        self.jack = jack
        self.nativeLog = nativeLog
        self.settings = settings
        self.familyProfile = familyProfile
    }

    private var adults: [FamilyAdultProfile] {
        familyProfile.profile?.adults ?? []
    }

    func reply(to command: AskCommand) async -> String {
        switch command {
        case .addGroceries(let titles):
            return await addGroceries(titles)
        case .addTask(let title, let assignee, let forMe):
            return await addTask(title: title, assignee: assignee, forMe: forMe)
        case .overdue(let scope):
            return overdueReply(scope)
        case .pantry(let query):
            return checkPantry(query: query)
        case .lastFeed:
            return jackSummary()
        case .todaySchedule:
            return scheduleReply(scope: "today")
        case .weekSchedule:
            return scheduleReply(scope: "week")
        case .unrecognized:
            return "Try “what’s overdue”, “do we have eggs”, or “add milk”."
        }
    }

    func openTasks(person raw: String?) -> String {
        let todos = reminders.todos.filter { !$0.isCompleted }
        let filtered = filter(todos, person: raw)
        if filtered.needsIdentity {
            return "Set who uses this phone first."
        }
        let overdue = filtered.items.filter(\.isOverdue)
        let open = filtered.items.filter { !$0.isOverdue }
        return AskSpeech.tasks(overdue: overdue, open: open, label: filtered.label, adults: adults)
    }

    func addTask(title: String, person raw: String?) async -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Say the task to add." }
        let resolved = resolveAssignee(raw)
        if resolved.needsIdentity {
            return "Set who uses this phone first."
        }
        return await saveTask(title: trimmed, assignee: resolved.person)
    }

    func addGrocery(title: String) async -> String {
        await addGroceries([title])
    }

    func listGroceries() -> String {
        let open = reminders.groceryItems.filter { !$0.isCompleted }
        return AskSpeech.groceries(open)
    }

    func checkPantry(query raw: String?) -> String {
        let open = reminders.pantryItems.filter { !$0.isCompleted }
        let query = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return AskSpeech.pantry(open, query: query)
    }

    func scheduleReply(scope raw: String?) -> String {
        let scope = (raw ?? "today").folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        switch schedule.access {
        case .notDetermined:
            return "Calendar access is needed."
        case .denied, .writeOnly:
            return "Calendar access is off."
        case .restricted:
            return "Calendar is restricted."
        case .granted:
            break
        }
        if scope.contains("week") {
            let events = schedule.eventsForAsk(in: WeekCalendar.interval(containing: Date()))
            return AskSpeech.schedule(events, heading: "This week", includeWeekday: true)
        }
        let events = schedule.eventsForAsk(on: Date())
        return AskSpeech.schedule(events, heading: "Today", includeWeekday: false)
    }

    /// Huckleberry only tracks one baby (`familyProfile.huckleberryKidID`),
    /// so `jack.summary` only applies to that kid; every other kid gets the
    /// same summary built from their own native log.
    func jackSummary() -> String {
        guard let kidID = familyProfile.selectedKid?.id else {
            return AskSpeech.jack(nil, childName: familyProfile.kidName)
        }
        if jack.isSignedIn, familyProfile.isHuckleberryKid(kidID) {
            return AskSpeech.jack(jack.summary, childName: familyProfile.kidName)
        }
        let summary = JackSummary.make(
            childName: familyProfile.kidName,
            birthdate: familyProfile.kidBirthday,
            preferredUnits: nil,
            feeds: nativeLog.feedEvents(forKidID: kidID),
            diapers: nativeLog.diaperEvents(forKidID: kidID),
            pumps: [],
            sleeps: nativeLog.sleepEvents(forKidID: kidID),
            skippedRecords: 0,
            now: jack.clock(),
            calendar: jack.calendar
        )
        return AskSpeech.jack(summary, childName: familyProfile.kidName)
    }

    private func addGroceries(_ titles: [String]) async -> String {
        let additions = titles.compactMap { raw -> GroceryAddition? in
            let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            return GroceryAddition(title: title, notes: "")
        }
        guard !additions.isEmpty else { return "Say the item to add." }
        do {
            let result = try await reminders.addGroceries(additions)
            return groceryReply(result, additions: additions)
        } catch {
            return error.localizedDescription
        }
    }

    private func groceryReply(_ result: GroceryAddResult, additions: [GroceryAddition]) -> String {
        if result.added == 0 {
            if additions.count == 1 {
                return "\(additions[0].title) is already on the grocery list."
            }
            return "Those items are already on the grocery list."
        }
        let names = additions.map(\.title).joined(separator: ", ")
        let inPantry = additions.contains { reminders.pantryContains(title: $0.title) }
        if result.skipped > 0 {
            return "Added \(result.added). Skipped \(result.skipped) already on the list."
        }
        if inPantry && additions.count == 1 {
            return "Added \(names) to groceries. It’s in the pantry too."
        }
        if additions.count == 1 {
            return "Added \(names) to groceries."
        }
        return "Added \(names) to groceries."
    }

    private func addTask(title: String, assignee: HouseholdPerson?, forMe: Bool) async -> String {
        if forMe, settings.householdPerson == nil {
            return "Set who uses this phone first."
        }
        let person = forMe ? settings.householdPerson : assignee
        return await saveTask(title: title, assignee: person)
    }

    private func saveTask(title: String, assignee: HouseholdPerson?) async -> String {
        var draft = TodoDraft.create(bucket: .house)
        draft.title = title
        draft.assignee = assignee
        draft.hasDueDate = false
        do {
            try await reminders.saveTodo(draft)
        } catch {
            return error.localizedDescription
        }
        if let assignee {
            return "Added \(title) for \(assignee.name(in: adults))."
        }
        return "Added \(title)."
    }

    private func overdueReply(_ scope: AskPersonScope) -> String {
        let raw: String?
        switch scope {
        case .everyone:
            raw = nil
        case .mine:
            raw = "me"
        case .person(let person):
            raw = person.rawValue
        }
        let todos = reminders.todos.filter(\.isOverdue)
        let filtered = filter(todos, person: raw)
        if filtered.needsIdentity {
            return "Set who uses this phone first."
        }
        return AskSpeech.overdue(filtered.items, label: filtered.label, adults: adults)
    }

    private func resolveAssignee(_ raw: String?) -> (person: HouseholdPerson?, needsIdentity: Bool) {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return (nil, false) }
        let folded = AskCommandParser.normalize(trimmed).folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        if folded == "me" || folded == "mine" {
            guard let person = settings.householdPerson else { return (nil, true) }
            return (person, false)
        }
        if let person = AssigneeTag.resolvedPerson(stored: trimmed, adults: adults) {
            return (person, false)
        }
        return (nil, false)
    }

    private func filter(_ items: [ReminderItem], person raw: String?) -> (items: [ReminderItem], label: String?, needsIdentity: Bool) {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return (items, nil, false) }
        let folded = AskCommandParser.normalize(trimmed).folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        if folded == "me" || folded == "mine" {
            guard let person = settings.householdPerson else { return ([], nil, true) }
            return (items.filter { $0.assignee == person }, person.name(in: adults), false)
        }
        if let person = AssigneeTag.resolvedPerson(stored: trimmed, adults: adults) {
            return (items.filter { $0.assignee == person }, person.name(in: adults), false)
        }
        return (items, nil, false)
    }
}

enum AskSpeech {
    static func tasks(overdue: [ReminderItem], open: [ReminderItem], label: String?, adults: [FamilyAdultProfile]) -> String {
        if overdue.isEmpty && open.isEmpty {
            if let label {
                return "Nothing open for \(label)."
            }
            return "Nothing open."
        }
        var parts: [String] = []
        if !overdue.isEmpty {
            parts.append("Overdue: \(names(overdue, includeAssignee: label == nil, adults: adults)).")
        }
        if !open.isEmpty {
            parts.append("Open: \(names(open, includeAssignee: label == nil, adults: adults)).")
        }
        return parts.joined(separator: " ")
    }

    static func overdue(_ items: [ReminderItem], label: String?, adults: [FamilyAdultProfile]) -> String {
        if items.isEmpty {
            if let label {
                return "Nothing overdue for \(label)."
            }
            return "Nothing overdue."
        }
        var sentence = "\(items.count) overdue"
        if let label {
            sentence += " for \(label)"
        }
        sentence += ": \(names(items, includeAssignee: label == nil, adults: adults))."
        return sentence
    }

    static func groceries(_ items: [ReminderItem]) -> String {
        if items.isEmpty {
            return "The grocery list is empty."
        }
        let titles = items.prefix(12).map(\.displayTitle)
        var sentence = titles.joined(separator: ", ")
        if items.count > 12 {
            sentence += ", +\(items.count - 12)"
        }
        sentence += "."
        return sentence
    }

    static func pantry(_ items: [ReminderItem], query: String) -> String {
        if query.isEmpty {
            if items.isEmpty {
                return "The pantry is empty."
            }
            return list(items) + "."
        }
        let key = PantryName.matchKey(query)
        let matches = items.filter { PantryName.matchKey($0.title) == key }
        if matches.isEmpty {
            return "No \(query) in the pantry."
        }
        return "Yes. " + list(matches) + "."
    }

    static func schedule(_ events: [CalendarEventItem], heading: String, includeWeekday: Bool) -> String {
        if events.isEmpty {
            return "\(heading): nothing."
        }
        let spoken = events.prefix(8).map { event in
            line(event, includeWeekday: includeWeekday)
        }
        var sentence = "\(heading): " + spoken.joined(separator: ". ") + "."
        if events.count > 8 {
            sentence += " +\(events.count - 8) more."
        }
        return sentence
    }

    static func jack(_ summary: JackSummary?, childName: String) -> String {
        guard let summary else {
            let name = childName.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank ?? "Kids"
            return "No Huckleberry summary yet. Open \(name) and sign in."
        }
        var parts: [String] = []
        if let ago = summary.lastFeedAgo?.nilIfBlank {
            var feed = "Last feed \(ago)"
            if let kind = summary.lastFeedText?.nilIfBlank {
                feed += " (\(kind))"
            }
            parts.append(feed + ".")
        } else {
            parts.append("No recent feed.")
        }
        if let ago = summary.lastDiaperAgo?.nilIfBlank {
            var diaper = "Last diaper \(ago)"
            if let kind = summary.lastDiaperText?.nilIfBlank {
                diaper += " (\(kind))"
            }
            parts.append(diaper + ".")
        }
        parts.append("Today: \(summary.feedCountToday) feeds, \(summary.diaperCountToday) diapers.")
        if let bottle = summary.bottleTotalText?.nilIfBlank {
            parts.append("Bottles \(bottle).")
        }
        return parts.joined(separator: " ")
    }

    private static func list(_ items: [ReminderItem]) -> String {
        items.prefix(12).map { item in
            if let detail = quantity(item) {
                return "\(item.displayTitle) (\(detail))"
            }
            return item.displayTitle
        }.joined(separator: ", ")
    }

    private static func quantity(_ item: ReminderItem) -> String? {
        let amount = PantryTag.quantity(in: item.notes)
        let unit = PantryTag.unit(in: item.notes)
        switch (amount, unit) {
        case let (amount?, unit?):
            return "\(PantryQuantityText.format(amount)) \(unit)"
        case let (amount?, nil):
            return PantryQuantityText.format(amount)
        case (nil, let unit?):
            return unit
        case (nil, nil):
            return nil
        }
    }

    private static func names(_ items: [ReminderItem], includeAssignee: Bool, adults: [FamilyAdultProfile]) -> String {
        let spoken = items.prefix(8).map { item in
            if includeAssignee, let person = item.assignee {
                return "\(item.displayTitle) (\(person.name(in: adults)))"
            }
            return item.displayTitle
        }
        var text = spoken.joined(separator: ", ")
        if items.count > 8 {
            text += ", +\(items.count - 8)"
        }
        return text
    }

    private static func line(_ event: CalendarEventItem, includeWeekday: Bool) -> String {
        let when: String
        if event.isAllDay {
            when = "All day"
        } else {
            when = event.start.formatted(date: .omitted, time: .shortened)
        }
        if includeWeekday {
            let day = event.start.formatted(.dateTime.weekday(.abbreviated))
            return "\(day) \(when) \(event.displayTitle)"
        }
        return "\(when) \(event.displayTitle)"
    }
}
