import Foundation

/// The outcome of a mutating Ask action — an in-chat undo, and, when a
/// matching tab exists, a way to jump straight to it. Read once, right
/// after `AskToolHost.reply(to:)` or a tool call finishes, by whichever
/// surface is driving the conversation (`AskView`) — stashed here rather
/// than returned directly, since the on-device model's `Tool.call` can only
/// hand back the `String` it reads out loud.
struct AskActionResult: Equatable {
    var undo: (() async -> Void)?
    var openTab: HubTab?

    static func == (lhs: AskActionResult, rhs: AskActionResult) -> Bool {
        lhs.openTab == rhs.openTab && (lhs.undo != nil) == (rhs.undo != nil)
    }
}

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
    /// Optional so a host can be built with just the logging stores; Ask
    /// passes both so the model's facts cover growth, milestones and memories.
    let growth: JackGrowthStore?
    let memories: JackMemoryStore?

    /// The sentence being answered right now. Lets a read question or a log
    /// request find the child it names even when the parser or the model's
    /// tool call left the name out.
    var currentQuestion: String?

    /// A logging request Ask stopped on to ask "which kid?" — finished by
    /// the next message when it's just a child's name.
    enum PendingKidAction {
        case feed(amountOz: Double?)
        case diaper(JackDiaperKind)
        case startSleep
        case stopSleep
    }
    private(set) var pendingKidAction: PendingKidAction?

    /// Set by whichever mutating method last ran; consumed once by
    /// `consumeLastActionResult()` right after a reply finishes.
    private(set) var lastActionResult: AskActionResult?

    init(
        reminders: ReminderStore,
        schedule: CalendarStore,
        jack: JackStore,
        nativeLog: JackNativeLogStore,
        settings: HubSettings,
        familyProfile: FamilyProfileStore,
        growth: JackGrowthStore? = nil,
        memories: JackMemoryStore? = nil
    ) {
        self.growth = growth
        self.memories = memories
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

    func consumeLastActionResult() -> AskActionResult? {
        defer { lastActionResult = nil }
        return lastActionResult
    }

    /// Open to-do, grocery, pantry, and remaining-event titles for the
    /// on-device model's facts block — to-dos overdue-first, then due
    /// today, then everything else; events as "Title 3:00 PM" lines.
    func factsLists(now: Date) -> (todos: [String], groceries: [String], pantry: [String], events: [String]) {
        let calendar = Calendar.current
        let openTodos = reminders.todos.filter { !$0.isCompleted }
        let overdue = openTodos.filter(\.isOverdue)
        let overdueIDs = Set(overdue.map(\.id))
        let dueToday = openTodos.filter { todo in
            guard !overdueIDs.contains(todo.id), let due = todo.dueDate else { return false }
            return calendar.isDate(due, inSameDayAs: now)
        }
        let dueTodayIDs = Set(dueToday.map(\.id))
        let rest = openTodos.filter { !overdueIDs.contains($0.id) && !dueTodayIDs.contains($0.id) }
        let todos = (overdue + dueToday + rest).map(\.displayTitle)

        let groceries = reminders.groceryItems.filter { !$0.isCompleted }.map(\.displayTitle)
        let pantry = reminders.pantryItems.filter { !$0.isCompleted }.map(\.displayTitle)

        var events: [String] = []
        if schedule.access == .granted {
            events = schedule.eventsForAsk(on: now)
                .filter { !$0.isAllDay && $0.end > now }
                .map { "\($0.displayTitle) \($0.start.formatted(date: .omitted, time: .shortened))" }
        }
        return (todos, groceries, pantry, events)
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
        case .logFeed(let amountOz, let kidName):
            return await logFeed(amountOz: amountOz, kidName: kidName)
        case .logDiaper(let kind, let kidName):
            return await logDiaper(kind: kind, kidName: kidName)
        case .startSleep(let kidName):
            return await startSleep(kidName: kidName)
        case .stopSleep(let kidName):
            return await stopSleep(kidName: kidName)
        case .addReminder(let title, let due):
            return await addReminder(title: title, due: due)
        case .addEvent(let title, let start):
            return await addEvent(title: title, start: start)
        case .unrecognized:
            return "Try “log a feed”, “start sleep”, “what’s overdue”, or “add milk”."
        }
    }

    // MARK: - Logging

    /// Logs a feed for `kidName` (the only kid, or the one named; with several
    /// kids and no clear name it asks which)
    /// through the same `JackNativeLogStore` write `FeedLogSection` and
    /// `HearthNowCard`'s quick Feed button use, so the entry and its
    /// widgets stay consistent regardless of whether it was tapped or typed.
    func logFeed(amountOz: Double?, kidName: String?) async -> String {
        let kid: FamilyKidProfile
        switch resolveKid(named: kidName, pending: .feed(amountOz: amountOz)) {
        case .reply(let text): return text
        case .kid(let resolved): kid = resolved
        }
        // The model's tool call (or a misheard number) can hand over
        // anything; only a real, bounded amount is stored.
        let amountOz = amountOz.flatMap { $0.isFinite && $0 > 0 && $0 <= DecimalInput.maxFeedAmount ? $0 : nil }
        var fields = NativeFeedFields(feedKind: .bottle)
        if let amountOz, amountOz > 0 {
            fields.bottleAmount = amountOz
            fields.bottleUnit = .oz
        }
        let entry = NativeLogEntry.feed(kidID: kid.id, fields: fields)
        await nativeLog.save(entry)
        jack.recomputeFromCache()
        let name = displayName(kid)
        lastActionResult = AskActionResult(
            undo: { [nativeLog, jack] in
                await nativeLog.delete(id: entry.id)
                jack.recomputeFromCache()
            },
            openTab: .kids
        )
        if let amountOz, amountOz > 0 {
            return "Logged a feed for \(name) (\(Self.formattedOz(amountOz)) oz)."
        }
        return "Logged a feed for \(name)."
    }

    func logDiaper(kind: JackDiaperKind, kidName: String?) async -> String {
        let kid: FamilyKidProfile
        switch resolveKid(named: kidName, pending: .diaper(kind)) {
        case .reply(let text): return text
        case .kid(let resolved): kid = resolved
        }
        let entry = NativeLogEntry.diaper(kidID: kid.id, kind: kind)
        await nativeLog.save(entry)
        jack.recomputeFromCache()
        let name = displayName(kid)
        lastActionResult = AskActionResult(
            undo: { [nativeLog, jack] in
                await nativeLog.delete(id: entry.id)
                jack.recomputeFromCache()
            },
            openTab: .kids
        )
        return "Logged a \(diaperWord(kind)) diaper for \(name)."
    }

    /// For the on-device model's `log_diaper` tool, whose `kind` argument is
    /// free text ("wet", "dirty", "both") rather than an already-resolved
    /// `JackDiaperKind`.
    func logDiaper(kindText raw: String?, kidName: String?) async -> String {
        await logDiaper(kind: diaperKind(fromText: raw), kidName: kidName)
    }

    func startSleep(kidName: String?) async -> String {
        let kid: FamilyKidProfile
        switch resolveKid(named: kidName, pending: .startSleep) {
        case .reply(let text): return text
        case .kid(let resolved): kid = resolved
        }
        let name = displayName(kid)
        if nativeLog.activeSleep(forKidID: kid.id) != nil {
            return "\(name) is already asleep."
        }
        let entry = NativeLogEntry.sleep(kidID: kid.id)
        await nativeLog.save(entry)
        lastActionResult = AskActionResult(
            undo: { [nativeLog] in await nativeLog.delete(id: entry.id) },
            openTab: .kids
        )
        return "Started sleep for \(name)."
    }

    func stopSleep(kidName: String?) async -> String {
        let kid: FamilyKidProfile
        switch resolveKid(named: kidName, pending: .stopSleep) {
        case .reply(let text): return text
        case .kid(let resolved): kid = resolved
        }
        let name = displayName(kid)
        guard let active = nativeLog.activeSleep(forKidID: kid.id) else {
            return "\(name) isn’t asleep right now."
        }
        var updated = active
        updated.sleep?.end = Date()
        await nativeLog.save(updated)
        jack.recomputeFromCache()
        lastActionResult = AskActionResult(
            undo: { [nativeLog, jack] in
                await nativeLog.save(active)
                jack.recomputeFromCache()
            },
            openTab: .kids
        )
        return "Ended sleep for \(name)."
    }

    // MARK: - Reminders and calendar events

    /// Adds a reminder through the same `ReminderStore.saveTodo` write the
    /// To-Dos tab uses (bucket `.tasks`, so it shows up alongside other
    /// personal reminders there) — the app has no separate "Reminders"
    /// concept apart from a to-do with a due date.
    func addReminder(title: String, due: Date?) async -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Say what to remind you about." }
        var draft = TodoDraft.create(bucket: .tasks)
        draft.title = trimmed
        if let due {
            draft.hasDueDate = true
            draft.dueDate = due
            draft.dueHasTime = true
        }
        let id: String
        do {
            id = try await reminders.saveTodo(draft)
        } catch {
            return error.localizedDescription
        }
        lastActionResult = AskActionResult(
            undo: { [reminders] in try? await reminders.delete(id: id) },
            openTab: .todos
        )
        if let due {
            return "Reminder set: \(trimmed) — \(due.formatted(date: .abbreviated, time: .shortened))."
        }
        return "Reminder set: \(trimmed)."
    }

    /// Adds a calendar event through the same `CalendarStore.save` write the
    /// Schedule tab's editor uses, defaulting to a one-hour block starting
    /// at `start`.
    func addEvent(title: String, start: Date) async -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Say the event to add." }
        guard schedule.access == .granted else { return "Calendar access is off." }
        var draft = EventDraft.create(on: start, calendarID: schedule.preferredCalendarID())
        draft.title = trimmed
        draft.start = start
        draft.end = Calendar.current.date(byAdding: .hour, value: 1, to: start) ?? start.addingTimeInterval(3600)
        let id: String
        do {
            id = try schedule.save(draft)
        } catch {
            return error.localizedDescription
        }
        lastActionResult = AskActionResult(
            undo: { [schedule] in schedule.deleteCalendarItem(id: id) },
            openTab: .schedule
        )
        return "Added \(trimmed) to the calendar — \(start.formatted(date: .abbreviated, time: .shortened))."
    }

    // MARK: - Small helpers

    private enum KidResolution {
        case kid(FamilyKidProfile)
        case reply(String)
    }

    private var kidProfiles: [FamilyKidProfile] {
        familyProfile.profile?.kids ?? []
    }

    private var kidRefs: [AskKidRef] {
        kidProfiles.map { AskKidRef(id: $0.id, name: displayName($0)) }
    }

    /// The child a logging request is for. One child: that child. Several:
    /// the one named (in the request or the sentence); otherwise stop and ask
    /// which, remembering `pending` so the next message can finish it.
    private func resolveKid(named raw: String?, pending: PendingKidAction) -> KidResolution {
        switch AskKidResolver.actionTarget(named: raw, question: currentQuestion, kids: kidRefs) {
        case .noKids:
            return .reply("Add a kid first.")
        case .kid(let ref):
            pendingKidAction = nil
            guard let kid = kidProfiles.first(where: { $0.id == ref.id }) else { return .reply("Add a kid first.") }
            return .kid(kid)
        case .askWhich(let names):
            pendingKidAction = pending
            return .reply(AskKidResolver.askWhichMessage(names: names))
        }
    }

    /// Finishes a logging request Ask asked "which kid?" about, when `text`
    /// is just a child's name ("Sam", "for Sam"). Any other message drops the
    /// pending request. Nil when there was nothing to finish.
    func completePendingAction(with text: String) async -> String? {
        guard let pending = pendingKidAction else { return nil }
        pendingKidAction = nil
        guard let kid = AskKidResolver.bareAnswer(text, kids: kidRefs) else { return nil }
        switch pending {
        case .feed(let amountOz): return await logFeed(amountOz: amountOz, kidName: kid.name)
        case .diaper(let kind): return await logDiaper(kind: kind, kidName: kid.name)
        case .startSleep: return await startSleep(kidName: kid.name)
        case .stopSleep: return await stopSleep(kidName: kid.name)
        }
    }

    // MARK: - Every child's data

    /// Every child's current state — feeds, diapers, sleep, growth, recent
    /// milestones and memories — for the on-device model's facts, instant
    /// answers, and `.lastFeed`. Not tied to any "selected" child.
    func kidFacts(now: Date) -> [AskKidFacts] {
        let calendar = Calendar.current
        let firstKidID = familyProfile.firstKidID
        let milestoneEntries = MilestoneNote.entries(from: reminders.milestoneItems)
        return kidProfiles.map { kid in
            let isFirst = familyProfile.isFirstKid(kid.id)
            let latest = growth?.entries(forKidID: kid.id).max(by: { $0.date < $1.date })
            var highlights: [(text: String, date: Date)] = []
            for entry in milestoneEntries where (entry.kidID ?? firstKidID) == kid.id {
                let detail = entry.value.nilIfBlank.map { ": \($0)" } ?? ""
                highlights.append((text: "\(entry.kind.title)\(detail)", date: entry.date))
            }
            for memory in memories?.entries(forKidID: kid.id) ?? [] {
                highlights.append((text: memory.title, date: memory.date))
            }
            return AskKidFacts.make(
                id: kid.id,
                name: displayName(kid),
                birthday: kid.birthday,
                feeds: isFirst ? jack.feedEvents : nativeLog.feedEvents(forKidID: kid.id),
                diapers: isFirst ? jack.diaperEvents : nativeLog.diaperEvents(forKidID: kid.id),
                sleeps: isFirst ? jack.sleepEvents : nativeLog.sleepEvents(forKidID: kid.id),
                activeSleepStart: nativeLog.activeSleep(forKidID: kid.id)?.start,
                latestGrowth: latest.map { (date: $0.date, weightOunces: $0.weightOunces, lengthInches: $0.lengthInches) },
                highlights: highlights,
                now: now,
                calendar: calendar
            )
        }
    }

    /// The children a read question is about: the ones it names, or all.
    func kidFacts(for question: String, now: Date) -> [AskKidFacts] {
        let all = kidFacts(now: now)
        let ids = Set(AskKidResolver.readTargets(for: question, kids: all.map(\.ref)).map(\.id))
        return all.filter { ids.contains($0.id) }
    }

    private func displayName(_ kid: FamilyKidProfile) -> String {
        kid.name.nilIfBlank ?? "the baby"
    }

    private func diaperWord(_ kind: JackDiaperKind) -> String {
        switch kind {
        case .pee: return "wet"
        case .poo: return "dirty"
        case .both: return "wet and dirty"
        case .dry: return "dry"
        }
    }

    private func diaperKind(fromText raw: String?) -> JackDiaperKind {
        diaperKind(in: fold(raw ?? ""))
    }

    private func diaperKind(in folded: String) -> JackDiaperKind {
        if folded.contains("both") { return .both }
        if folded.contains("dirty") || folded.contains("poo") || folded.contains("bm") { return .poo }
        return .pee
    }

    private func fold(_ text: String) -> String {
        AskCommandParser.normalize(text).folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
    }

    private static func formattedOz(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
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

    /// "When did <kid> last eat" across children: the kid named in the
    /// question, or every kid with one labelled line each. `jack` only tracks
    /// the family's first kid (`familyProfile.firstKidID`), so every other kid
    /// gets the same summary built from their own native log.
    func jackSummary() -> String {
        let kids = kidProfiles
        guard !kids.isEmpty else {
            return AskSpeech.jack(nil, childName: familyProfile.kidName)
        }
        let all = kids.map { AskKidRef(id: $0.id, name: displayName($0)) }
        let targets = AskKidResolver.readTargets(for: currentQuestion ?? "", kids: all)
        let lines = targets.compactMap { ref -> String? in
            guard let kid = kids.first(where: { $0.id == ref.id }) else { return nil }
            let text = AskSpeech.jack(summary(for: kid), childName: ref.name)
            return kids.count > 1 ? "\(ref.name): \(text)" : text
        }
        return lines.joined(separator: "\n")
    }

    private func summary(for kid: FamilyKidProfile) -> JackSummary? {
        if familyProfile.isFirstKid(kid.id) {
            return jack.summary
        }
        return JackSummary.make(
            childName: displayName(kid),
            birthdate: kid.birthday,
            preferredUnits: nil,
            feeds: nativeLog.feedEvents(forKidID: kid.id),
            diapers: nativeLog.diaperEvents(forKidID: kid.id),
            pumps: [],
            sleeps: nativeLog.sleepEvents(forKidID: kid.id),
            skippedRecords: 0,
            now: jack.clock(),
            calendar: jack.calendar
        )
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
            if !result.addedIDs.isEmpty {
                lastActionResult = AskActionResult(
                    undo: { [reminders] in
                        for id in result.addedIDs {
                            try? await reminders.delete(id: id)
                        }
                    },
                    openTab: .groceries
                )
            }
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
        let id: String
        do {
            id = try await reminders.saveTodo(draft)
        } catch {
            return error.localizedDescription
        }
        lastActionResult = AskActionResult(
            undo: { [reminders] in try? await reminders.delete(id: id) },
            openTab: .todos
        )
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

    static func overdue(
        _ items: [ReminderItem],
        label: String?,
        adults: [FamilyAdultProfile],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        if items.isEmpty {
            if let label {
                return "Nothing overdue for \(label)."
            }
            return "Nothing overdue."
        }
        var heading = "\(items.count) overdue"
        if let label {
            heading += " for \(label)"
        }
        let includeAssignee = label == nil
        if items.count == 1, let item = items.first {
            return "\(heading): \(taskLine(item, includeAssignee: includeAssignee, adults: adults, now: now, calendar: calendar))."
        }
        return bulleted(heading: heading, lines: items.prefix(8).map {
            taskLine($0, includeAssignee: includeAssignee, adults: adults, now: now, calendar: calendar)
        }, extra: items.count > 8 ? items.count - 8 : 0)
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

    static func schedule(
        _ events: [CalendarEventItem],
        heading: String,
        includeWeekday: Bool,
        calendar: Calendar = .current
    ) -> String {
        if events.isEmpty {
            switch heading {
            case "Today":
                return "Nothing on the calendar today."
            case "This week":
                return "Nothing on the calendar this week."
            default:
                return "Nothing on the calendar."
            }
        }
        if events.count == 1, let event = events.first {
            return eventLine(event, includeWeekday: includeWeekday, calendar: calendar) + "."
        }
        return bulleted(heading: heading, lines: events.prefix(8).map {
            eventLine($0, includeWeekday: includeWeekday, calendar: calendar)
        }, extra: events.count > 8 ? events.count - 8 : 0)
    }

    static func jack(_ summary: JackSummary?, childName: String) -> String {
        guard let summary else {
            let name = childName.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank ?? "Kids"
            return "No feeds, sleep, or diapers logged yet for \(name)."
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

    private static func bulleted(heading: String, lines: [String], extra: Int) -> String {
        var text = heading + ":\n" + lines.map { "• \($0)" }.joined(separator: "\n")
        if extra > 0 {
            text += "\n+\(extra) more."
        }
        return text
    }

    /// Title plus a short due phrase, so an overdue item never reads as a
    /// bare name dump ("1 overdue: Today's reminder.").
    private static func taskLine(
        _ item: ReminderItem,
        includeAssignee: Bool,
        adults: [FamilyAdultProfile],
        now: Date,
        calendar: Calendar
    ) -> String {
        var text = item.displayTitle
        if includeAssignee, let person = item.assignee {
            text += " (\(person.name(in: adults)))"
        }
        if let due = duePhrase(item, now: now, calendar: calendar) {
            text += " (\(due))"
        }
        return text
    }

    private static func dateFormat(date: Date.FormatStyle.DateStyle = .omitted, time: Date.FormatStyle.TimeStyle = .omitted, weekday: Bool = false, calendar: Calendar) -> Date.FormatStyle {
        var style = Date.FormatStyle(date: date, time: time)
        if weekday {
            style = style.weekday(.abbreviated)
        }
        style.locale = calendar.locale ?? .current
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return style
    }

    private static func duePhrase(_ item: ReminderItem, now: Date, calendar: Calendar) -> String? {
        guard let due = item.dueDate else { return nil }
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)
        let day: String
        if calendar.isDate(due, inSameDayAs: now) {
            day = "due today"
        } else if let yesterday, calendar.isDate(due, inSameDayAs: yesterday) {
            day = "due yesterday"
        } else if let tomorrow, calendar.isDate(due, inSameDayAs: tomorrow) {
            day = "due tomorrow"
        } else {
            let date = due.formatted(dateFormat(date: .abbreviated, calendar: calendar))
            day = "due \(date)"
        }
        guard item.dueHasTime else { return day }
        let time = due.formatted(dateFormat(time: .shortened, calendar: calendar))
        return "\(day), \(time)"
    }

    /// One short event line: "Sun · Rosie’s birthday (all day)" or, for a
    /// timed event today, "Swim lesson at 3:00 PM".
    private static func eventLine(_ event: CalendarEventItem, includeWeekday: Bool, calendar: Calendar) -> String {
        let title = event.displayTitle
        if includeWeekday {
            let day = event.start.formatted(dateFormat(weekday: true, calendar: calendar))
            if event.isAllDay {
                return "\(day) · \(title) (all day)"
            }
            let time = spokenTime(event.start, calendar: calendar)
            return "\(day) · \(title) (\(time))"
        }
        if event.isAllDay {
            return "\(title) (all day)"
        }
        let time = spokenTime(event.start, calendar: calendar)
        return "\(title) at \(time)"
    }

    /// `Date.formatted` uses a narrow no-break space before AM/PM
    /// (U+202F). Ask speaks and tests compare against a regular space.
    private static func spokenTime(_ date: Date, calendar: Calendar) -> String {
        date.formatted(dateFormat(time: .shortened, calendar: calendar))
            .replacingOccurrences(of: "\u{202F}", with: " ")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
    }
}
