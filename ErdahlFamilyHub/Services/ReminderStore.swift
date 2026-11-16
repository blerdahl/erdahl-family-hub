import EventKit
import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
final class ReminderStore: HubErrorReporting {
    private let eventStore: EKEventStore
    private let settings: HubSettings
    private let familySync: FamilySyncStore
    private let familyProfile: FamilyProfileStore

    private(set) var authorization: EKAuthorizationStatus
    private(set) var lists: [ReminderListInfo] = []
    private(set) var groceryItems: [ReminderItem] = []
    private(set) var houseItems: [ReminderItem] = []
    private(set) var taskItems: [ReminderItem] = []
    private(set) var milestoneItems: [ReminderItem] = []
    private(set) var pantryItems: [ReminderItem] = []
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    /// Bumps after each reload so notifications can be rebuilt.
    private(set) var revision = 0
    var errorMessage: String?

    private var isRequestingAccess = false
    private var generation = 0
    private var reloadChain: Task<Void, Never>?

    init(eventStore: EKEventStore, settings: HubSettings, familySync: FamilySyncStore, familyProfile: FamilyProfileStore) {
        self.eventStore = eventStore
        self.settings = settings
        self.familySync = familySync
        self.familyProfile = familyProfile
        authorization = EKEventStore.authorizationStatus(for: .reminder)
    }

    /// The configured adults, in profile order. Assignment, filters, and
    /// chore rotation are all built from this rather than a fixed pair of
    /// people.
    private var adults: [FamilyAdultProfile] {
        familyProfile.profile?.adults ?? []
    }

    var access: HubAccess {
        AccessMapping.reminders(authorization)
    }

    var resolvedGroceries: ReminderListInfo? {
        resolveInfo(id: settings.groceriesListID, name: settings.groceriesListName)
    }

    var resolvedHouse: ReminderListInfo? {
        resolveInfo(id: settings.houseListID, name: settings.houseListName)
    }

    var resolvedTasks: ReminderListInfo? {
        resolveInfo(id: settings.tasksListID, name: settings.tasksListName)
    }

    var resolvedMilestones: ReminderListInfo? {
        resolveInfo(id: settings.milestonesListID, name: settings.milestonesListName)
    }

    var resolvedPantry: ReminderListInfo? {
        resolveInfo(id: settings.pantryListID, name: settings.pantryListName)
    }

    var todos: [ReminderItem] {
        var seen = Set<String>()
        return (houseItems + taskItems).filter { seen.insert($0.id).inserted }
    }

    var incompleteGroceryCount: Int {
        groceryItems.filter { !$0.isCompleted }.count
    }

    var incompletePantryCount: Int {
        pantryItems.filter { !$0.isCompleted }.count
    }

    func pantryContains(title: String) -> Bool {
        let key = PantryName.matchKey(title)
        guard !key.isEmpty else { return false }
        for item in pantryItems where !item.isCompleted {
            if PantryName.matchKey(item.title) == key {
                return true
            }
        }
        return false
    }

    var overdueCount: Int {
        todos.filter(\.isOverdue).count
    }

    func prepare() async {
        #if DEBUG
        if DemoSeed.isActive { return }
        #endif
        authorization = EKEventStore.authorizationStatus(for: .reminder)
        if access == .notDetermined {
            guard !isRequestingAccess else { return }
            isRequestingAccess = true
            do {
                _ = try await eventStore.requestFullAccessToReminders()
            } catch {
                errorMessage = error.localizedDescription
            }
            isRequestingAccess = false
            authorization = EKEventStore.authorizationStatus(for: .reminder)
        }
        if access == .granted {
            await refresh()
        }
    }

    func refresh() async {
        let previous = reloadChain
        let next = Task { @MainActor in
            await previous?.value
            await self.performReload()
        }
        reloadChain = next
        await next.value
    }

    func setCompleted(_ completed: Bool, id: String) async throws {
        if completed, let groceryItem = groceryItems.first(where: { $0.id == id }) {
            rememberNeedsStock(id)
            GroceryPurchaseHistory.record(titles: [groceryItem.displayTitle])
            markGroceryPurchaseRecorded(id)
        }
        var rotation: (choreID: String, assignee: HouseholdPerson?)?
        try await mutate {
            guard let reminder = eventStore.calendarItem(withIdentifier: id) as? EKReminder else {
                throw HubError(message: "That item is no longer in Reminders.")
            }
            try ensureWritable(reminder)
            let notes = reminder.notes ?? ""
            let isChore = ChoreTag.choreID(in: notes) != nil && reminder.recurrenceRules?.isEmpty == false
            if completed && isChore {
                rotation = try completeChore(reminder)
            } else {
                reminder.isCompleted = completed
                if !completed {
                    reminder.completionDate = nil
                }
                try eventStore.save(reminder, commit: true)
                replace(id) { $0.isCompleted = completed }
            }
        }
        if let rotation {
            await familySync.save(key: FamilySyncKey.choreAssignee(rotation.choreID), payload: Self.assigneePayload(rotation.assignee))
        }
    }

    func delete(id: String) async throws {
        try await mutate {
            guard let reminder = eventStore.calendarItem(withIdentifier: id) as? EKReminder else {
                removeLocal(id)
                return
            }
            try ensureWritable(reminder)
            try eventStore.remove(reminder, commit: true)
            removeLocal(id)
        }
    }

    func rename(_ item: ReminderItem, to newTitle: String) async throws {
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        try await mutate {
            guard let reminder = eventStore.calendarItem(withIdentifier: item.id) as? EKReminder else {
                throw HubError(message: "That item is no longer in Reminders.")
            }
            try ensureWritable(reminder)
            reminder.title = title
            try eventStore.save(reminder, commit: true)
            replace(item.id) { $0.title = title }
        }
    }

    func addGrocery(title rawTitle: String) async throws {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let calendar = try groceriesCalendar()
        try await mutate {
            let reminder = EKReminder(eventStore: eventStore)
            reminder.calendar = calendar
            reminder.title = title
            try eventStore.save(reminder, commit: true)
        }
    }

    func setAisle(_ aisle: GroceryAisle?, id: String) async throws {
        try await mutate {
            guard let reminder = eventStore.calendarItem(withIdentifier: id) as? EKReminder else {
                throw HubError(message: "That item is no longer in Reminders.")
            }
            try ensureWritable(reminder)
            let notes = AisleTag.notes(applying: aisle, to: reminder.notes ?? "")
            reminder.notes = notes.nilIfBlank
            try eventStore.save(reminder, commit: true)
        }
        await familySync.save(key: FamilySyncKey.aisle(id), payload: Self.aislePayload(aisle))
    }

    func setAssignee(_ person: HouseholdPerson?, id: String) async throws {
        try await mutate {
            guard let reminder = eventStore.calendarItem(withIdentifier: id) as? EKReminder else {
                throw HubError(message: "That item is no longer in Reminders.")
            }
            try ensureWritable(reminder)
            let notes = AssigneeTag.notes(applying: person, to: reminder.notes ?? "", adults: adults)
            reminder.notes = notes.nilIfBlank
            try eventStore.save(reminder, commit: true)
        }
        await familySync.save(key: FamilySyncKey.assignee(id), payload: Self.assigneePayload(person))
    }

    /// Adds grocery reminders, skipping titles that match an open item or an earlier line in this batch.
    func addGroceries(_ additions: [GroceryAddition]) async throws -> GroceryAddResult {
        let list = try groceriesCalendar()
        var seen = Set(groceryItems.filter { !$0.isCompleted }.compactMap { item -> String? in
            let key = PantryName.matchKey(item.title)
            return key.isEmpty ? nil : key
        })
        var pending: [EKReminder] = []
        var skipped = 0
        for addition in additions {
            let title = addition.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let key = PantryName.matchKey(title)
            guard !key.isEmpty else { continue }
            if seen.contains(key) {
                skipped += 1
                continue
            }
            seen.insert(key)
            let reminder = EKReminder(eventStore: eventStore)
            reminder.calendar = list
            reminder.title = title
            reminder.notes = addition.notes.nilIfBlank
            pending.append(reminder)
        }
        guard !pending.isEmpty else {
            return GroceryAddResult(added: 0, skipped: skipped)
        }
        generation += 1
        do {
            for reminder in pending {
                try eventStore.save(reminder, commit: false)
            }
            try eventStore.commit()
        } catch {
            await refresh()
            throw error
        }
        await refresh()
        return GroceryAddResult(added: pending.count, skipped: skipped, addedIDs: pending.map(\.calendarItemIdentifier))
    }

    func clearCompletedGroceries() async throws {
        let completed = groceryItems.filter(\.isCompleted)
        guard !completed.isEmpty else { return }
        generation += 1
        do {
            for item in completed {
                guard let reminder = eventStore.calendarItem(withIdentifier: item.id) as? EKReminder else { continue }
                try eventStore.remove(reminder, commit: false)
            }
            try eventStore.commit()
        } catch {
            await refresh()
            throw error
        }
        await refresh()
    }

    @discardableResult
    func saveTodo(_ draft: TodoDraft) async throws -> String {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw HubError(message: "Add a title first.")
        }
        let listName = draft.bucket == .tasks ? settings.tasksListName : settings.houseListName
        let listID = draft.bucket == .tasks ? settings.tasksListID : settings.houseListID
        guard let calendar = resolveCalendar(id: listID, name: listName) else {
            throw HubError(message: "Can’t find a Reminders list named “\(listName)”. Choose it in Settings.")
        }
        guard calendar.allowsContentModifications else {
            throw HubError(message: "“\(calendar.title)” is read-only.")
        }

        var savedID = ""
        try await mutate {
            let reminder: EKReminder
            let sourceNotes: String
            if let id = draft.id, let existing = eventStore.calendarItem(withIdentifier: id) as? EKReminder {
                reminder = existing
                sourceNotes = existing.notes ?? ""
            } else {
                reminder = EKReminder(eventStore: eventStore)
                sourceNotes = ""
            }
            reminder.calendar = calendar
            reminder.title = title
            let notes = ReminderNotes.merging(body: draft.notes, assignee: draft.assignee, source: sourceNotes, adults: adults)
            reminder.notes = notes.nilIfBlank
            if draft.hasDueDate {
                reminder.dueDateComponents = Self.components(for: draft.dueDate, hasTime: draft.dueHasTime)
            } else {
                reminder.dueDateComponents = nil
            }
            try eventStore.save(reminder, commit: true)
            savedID = reminder.calendarItemIdentifier
        }
        await familySync.save(key: FamilySyncKey.assignee(savedID), payload: Self.assigneePayload(draft.assignee))
        return savedID
    }

    func saveChore(_ draft: ChoreDraft) async throws {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw HubError(message: "Add a title first.")
        }
        guard let calendar = resolveCalendar(id: settings.houseListID, name: settings.houseListName) else {
            throw HubError(message: "Can’t find a Reminders list named “\(settings.houseListName)”. Choose it in Settings.")
        }
        guard calendar.allowsContentModifications else {
            throw HubError(message: "“\(calendar.title)” is read-only.")
        }
        var assignee = draft.assignee
        if draft.alternates && assignee == nil {
            assignee = adults.first.map { HouseholdPerson(adultID: $0.id) }
        }
        let frequency = draft.frequency
        let due = ChoreSchedule.initialDate(start: draft.start, frequency: frequency, hasTime: draft.hasTime)

        var savedChoreID = ""
        try await mutate {
            let reminder: EKReminder
            let existingNotes: String
            if let id = draft.reminderID, let existing = eventStore.calendarItem(withIdentifier: id) as? EKReminder {
                reminder = existing
                existingNotes = existing.notes ?? ""
            } else {
                reminder = EKReminder(eventStore: eventStore)
                existingNotes = ""
            }
            let choreID = ChoreTag.choreID(in: existingNotes) ?? draft.choreID ?? UUID().uuidString
            savedChoreID = choreID
            let notes = ChoreTag.choreNotes(
                id: choreID,
                alternates: draft.alternates,
                rotatedFrom: ChoreTag.rotatedFrom(in: existingNotes),
                assignee: assignee,
                kidID: draft.kidID,
                starValue: draft.starValue,
                body: ChoreTag.body(in: AssigneeTag.body(in: existingNotes)),
                adults: adults
            )
            reminder.calendar = calendar
            reminder.title = title
            reminder.notes = notes.nilIfBlank
            reminder.dueDateComponents = Self.components(for: due, hasTime: draft.hasTime)
            reminder.recurrenceRules = [frequency.makeRule()]
            try eventStore.save(reminder, commit: true)
        }
        await familySync.save(key: FamilySyncKey.choreAssignee(savedChoreID), payload: Self.assigneePayload(assignee))
    }

    func addMilestone(_ draft: MilestoneComposer, eventID: String?, kidID: String?) async throws {
        let value = draft.value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            throw HubError(message: "Add a value first.")
        }
        let list = try milestonesCalendar()
        let includesTime = draft.kind == .doctor
        let parsed = ParsedMilestone(
            kind: draft.kind,
            date: draft.date,
            includesTime: includesTime,
            value: value,
            note: draft.note,
            eventID: eventID,
            weightPounds: nil,
            kidID: kidID
        )
        let notes = MilestoneNote.notes(for: parsed)
        let title = MilestoneNote.reminderTitle(kind: draft.kind, value: value)
        var savedID = ""
        try await mutate {
            let reminder = EKReminder(eventStore: eventStore)
            reminder.calendar = list
            reminder.title = title
            reminder.notes = notes
            reminder.dueDateComponents = Self.components(for: draft.date, hasTime: includesTime)
            reminder.isCompleted = true
            reminder.completionDate = draft.date
            try eventStore.save(reminder, commit: true)
            savedID = reminder.calendarItemIdentifier
        }
        await familySync.save(key: FamilySyncKey.milestone(savedID), payload: notes)
    }

    /// Creates a missing list, or returns the one that already matches `name`.
    func provisionList(named name: String) throws -> (id: String, name: String, info: String?) {
        switch try createList(named: name) {
        case .created(let id, let createdName, let source):
            return (id, createdName, ListShareCopy.message(name: createdName, source: source))
        case .alreadyExists(let id, let existingName):
            return (id, existingName, nil)
        }
    }

    func createList(named name: String) throws -> ListCreateResult {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw HubError(message: "The list needs a name.")
        }
        guard access == .granted else {
            throw HubError(message: "Allow Reminders access first.")
        }
        if let existing = resolveCalendar(id: nil, name: trimmed) {
            return .alreadyExists(id: existing.calendarIdentifier, name: existing.title)
        }
        guard let source = preferredReminderSource() else {
            throw HubError(message: "No Reminders account was found. Turn on Reminders and try again.")
        }
        let calendar = EKCalendar(for: .reminder, eventStore: eventStore)
        calendar.title = trimmed
        calendar.source = source
        calendar.cgColor = UIColor(red: 0.106, green: 0.302, blue: 0.243, alpha: 1).cgColor
        do {
            try eventStore.saveCalendar(calendar, commit: true)
        } catch {
            throw HubError(message: "Couldn’t create “\(trimmed)” because “\(source.title)” doesn’t support reminders. Pick a different default Reminders account in Settings and try again.")
        }
        return .created(id: calendar.calendarIdentifier, name: calendar.title, source: source.title)
    }

    private func milestonesCalendar() throws -> EKCalendar {
        guard let calendar = resolveCalendar(id: settings.milestonesListID, name: settings.milestonesListName) else {
            throw HubError(message: "Can’t find a Reminders list named “\(settings.milestonesListName)”. Create it on the Kids tab.")
        }
        guard calendar.allowsContentModifications else {
            throw HubError(message: "“\(calendar.title)” is read-only.")
        }
        return calendar
    }

    /// Completes this occurrence and writes the next one, with the recurrence
    /// rule still attached. Alternating chores hand the next turn to the other
    /// person. Returns the chore series id and its new assignee so the caller
    /// can push the rotation to `FamilySyncStore`.
    private func completeChore(_ reminder: EKReminder) throws -> (choreID: String, assignee: HouseholdPerson?)? {
        let notes = reminder.notes ?? ""
        guard let choreID = ChoreTag.choreID(in: notes) else {
            reminder.isCompleted = true
            try eventStore.save(reminder, commit: true)
            return nil
        }
        let due = Self.dueInfo(from: reminder)
        let dueDate = due?.date ?? Date()
        let hasTime = due?.hasTime ?? false
        let frequency = ChoreFrequency.from(rules: reminder.recurrenceRules, due: dueDate) ?? .daily
        let nextDue = ChoreSchedule.nextDate(after: dueDate, frequency: frequency)
        let nextPerson = ChoreRotation.nextAssignee(
            current: AssigneeTag.person(in: notes, adults: adults),
            alternates: ChoreTag.alternates(in: notes),
            adults: adults
        )
        let body = ChoreTag.body(in: AssigneeTag.body(in: notes))
        reminder.recurrenceRules = nil
        reminder.isCompleted = true
        reminder.completionDate = Date()
        let next = EKReminder(eventStore: eventStore)
        next.calendar = reminder.calendar
        next.title = reminder.title
        next.notes = ChoreTag.choreNotes(
            id: choreID,
            alternates: ChoreTag.alternates(in: notes),
            rotatedFrom: reminder.calendarItemIdentifier,
            assignee: nextPerson,
            kidID: ChoreTag.kidID(in: notes),
            starValue: ChoreTag.starValue(in: notes),
            body: body,
            adults: adults
        ).nilIfBlank
        next.dueDateComponents = Self.components(for: nextDue, hasTime: hasTime)
        next.recurrenceRules = [frequency.makeRule()]
        try eventStore.save(reminder, commit: false)
        try eventStore.save(next, commit: false)
        try eventStore.commit()
        return (choreID, nextPerson)
    }

    /// Applies any pending rotations and returns the chore series ids and new
    /// assignees that changed, so the caller can push them to `FamilySyncStore`.
    private func reconcileChores(_ reminders: [EKReminder]) -> [(choreID: String, assignee: HouseholdPerson)] {
        let snapshots: [ChoreSnapshot] = reminders.compactMap { reminder in
            let notes = reminder.notes ?? ""
            guard let choreID = ChoreTag.choreID(in: notes) else { return nil }
            return ChoreSnapshot(
                id: reminder.calendarItemIdentifier,
                choreID: choreID,
                assignee: AssigneeTag.person(in: notes, adults: adults),
                alternates: ChoreTag.alternates(in: notes),
                isCompleted: reminder.isCompleted,
                completedAt: reminder.completionDate,
                rotatedFrom: ChoreTag.rotatedFrom(in: notes)
            )
        }
        let updates = ChoreRotation.updates(for: snapshots, adults: adults)
        guard !updates.isEmpty else { return [] }
        var changed = false
        var pushed: [(choreID: String, assignee: HouseholdPerson)] = []
        for update in updates {
            guard let reminder = reminders.first(where: { $0.calendarItemIdentifier == update.id }) else { continue }
            guard reminder.calendar?.allowsContentModifications != false else { continue }
            let choreID = ChoreTag.choreID(in: reminder.notes ?? "")
            let notes = ChoreTag.applyingRotation(
                assignee: update.assignee,
                rotatedFrom: update.rotatedFrom,
                to: reminder.notes ?? "",
                adults: adults
            )
            reminder.notes = notes.nilIfBlank
            do {
                try eventStore.save(reminder, commit: false)
                changed = true
                if let choreID {
                    pushed.append((choreID, update.assignee))
                }
            } catch {
                continue
            }
        }
        if changed {
            try? eventStore.commit()
        }
        return pushed
    }

    func addPantryItems(_ titles: [String]) async throws -> PantryChangeResult {
        let incoming = titles.compactMap { raw -> PantryStock? in
            let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            return PantryStock(id: "", name: title, quantity: nil, unit: nil, category: nil)
        }
        guard !incoming.isEmpty else {
            return PantryChangeResult(removed: 0, updated: 0, added: 0)
        }
        return try await changePantry { existing in
            var next = existing
            for stock in incoming {
                next = PantryMath.merge(next, incoming: stock)
            }
            return next
        }
    }

    func applyPantryUsage(_ usages: [PantryUsage]) async throws -> PantryChangeResult {
        guard !usages.isEmpty else {
            return PantryChangeResult(removed: 0, updated: 0, added: 0)
        }
        return try await changePantry { existing in
            return PantryMath.decrement(existing, usages: usages)
        }
    }

    func setPantryCategory(_ category: GroceryAisle?, id: String) async throws {
        try await mutate {
            guard let reminder = eventStore.calendarItem(withIdentifier: id) as? EKReminder else {
                throw HubError(message: "That item is no longer in Reminders.")
            }
            try ensureWritable(reminder)
            let notes = reminder.notes ?? ""
            let rewritten = PantryTag.notes(
                quantity: PantryTag.quantity(in: notes),
                unit: PantryTag.unit(in: notes),
                category: category,
                low: PantryTag.isLow(in: notes),
                body: PantryTag.body(in: notes)
            )
            reminder.notes = rewritten.nilIfBlank
            try eventStore.save(reminder, commit: true)
        }
    }

    func setPantryLow(_ low: Bool, id: String) async throws {
        try await mutate {
            guard let reminder = eventStore.calendarItem(withIdentifier: id) as? EKReminder else {
                throw HubError(message: "That item is no longer in Reminders.")
            }
            try ensureWritable(reminder)
            let notes = reminder.notes ?? ""
            let rewritten = PantryTag.notes(
                quantity: PantryTag.quantity(in: notes),
                unit: PantryTag.unit(in: notes),
                category: PantryTag.category(in: notes),
                low: low,
                body: PantryTag.body(in: notes)
            )
            reminder.notes = rewritten.nilIfBlank
            try eventStore.save(reminder, commit: true)
        }
    }

    func setPantryUseBy(_ date: Date?, id: String) async throws {
        try await mutate {
            guard let reminder = eventStore.calendarItem(withIdentifier: id) as? EKReminder else {
                throw HubError(message: "That item is no longer in Reminders.")
            }
            try ensureWritable(reminder)
            if let date {
                reminder.dueDateComponents = Self.components(for: date, hasTime: false)
            } else {
                reminder.dueDateComponents = nil
            }
            try eventStore.save(reminder, commit: true)
        }
        await familySync.save(key: FamilySyncKey.useBy(id), payload: Self.useByPayload(date))
    }

    /// Adds the item to Groceries, reusing the no-duplicates add and aisle
    /// tagging, and flags the pantry row as running low.
    func markPantryItemRunningLow(_ item: ReminderItem) async throws -> GroceryAddResult {
        let category = PantryTag.category(in: item.notes) ?? AisleClassifier.classify(item.displayTitle)
        let notes = AisleTag.notes(applying: category, to: "")
        let result = try await addGroceries([GroceryAddition(title: item.displayTitle, notes: notes)])
        try await setPantryLow(true, id: item.id)
        return result
    }

    private func groceriesCalendar() throws -> EKCalendar {
        guard let calendar = resolveCalendar(id: settings.groceriesListID, name: settings.groceriesListName) else {
            throw HubError(message: "Can’t find a Reminders list named “\(settings.groceriesListName)”. Choose it in Settings.")
        }
        guard calendar.allowsContentModifications else {
            throw HubError(message: "“\(calendar.title)” is read-only.")
        }
        return calendar
    }

    private func ensureWritable(_ reminder: EKReminder) throws {
        guard reminder.calendar?.allowsContentModifications != false else {
            throw HubError(message: "“\(reminder.calendar?.title ?? "This list")” is read-only.")
        }
    }

    /// Bumps the reload generation so an in-flight fetch cannot overwrite this edit,
    /// then reloads from Reminders either way.
    private func mutate(_ body: @MainActor () throws -> Void) async throws {
        generation += 1
        do {
            try body()
        } catch {
            await refresh()
            throw error
        }
        await refresh()
    }

    private func performReload() async {
        #if DEBUG
        if DemoSeed.isActive { return }
        #endif
        generation += 1
        let token = generation
        authorization = EKEventStore.authorizationStatus(for: .reminder)
        guard access == .granted else {
            if access != .notDetermined {
                lists = []
                groceryItems = []
                houseItems = []
                taskItems = []
                milestoneItems = []
                pantryItems = []
                hasLoaded = true
                revision += 1
                BrightDoorWidgetStore.writeGroceryRemainingCount(incompleteGroceryCount)
            }
            isLoading = false
            return
        }

        if !hasLoaded {
            isLoading = true
        }

        let ekLists = eventStore.calendars(for: .reminder)
        let mapped = ekLists.map(makeListInfo).sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }

        let groceriesCalendar = resolveCalendar(id: settings.groceriesListID, name: settings.groceriesListName, in: ekLists)
        let houseCalendar = resolveCalendar(id: settings.houseListID, name: settings.houseListName, in: ekLists)
        let tasksCalendar = resolveCalendar(id: settings.tasksListID, name: settings.tasksListName, in: ekLists)
        let milestonesCalendar = resolveCalendar(id: settings.milestonesListID, name: settings.milestonesListName, in: ekLists)
        let pantryCalendar = resolveCalendar(id: settings.pantryListID, name: settings.pantryListName, in: ekLists)

        var unique: [EKCalendar] = []
        for calendar in [groceriesCalendar, houseCalendar, tasksCalendar, milestonesCalendar, pantryCalendar].compactMap({ $0 }) {
            if !unique.contains(where: { $0.calendarIdentifier == calendar.calendarIdentifier }) {
                unique.append(calendar)
            }
        }

        // EventKit can drop a completion handler if two reminder fetches overlap.
        var fetched: [String: [EKReminder]] = [:]
        for calendar in unique {
            fetched[calendar.calendarIdentifier] = await fetchReminders(in: calendar)
            if token != generation { return }
        }

        guard token == generation else { return }

        await familySync.fetchAll()
        if token != generation { return }

        let houseAssignmentReminders: [EKReminder] = houseCalendar.flatMap { fetched[$0.calendarIdentifier] } ?? []
        let tasksAssignmentReminders: [EKReminder] = tasksCalendar.flatMap { fetched[$0.calendarIdentifier] } ?? []
        let groceriesAssignmentReminders: [EKReminder] = groceriesCalendar.flatMap { fetched[$0.calendarIdentifier] } ?? []
        let assignmentReminders = houseAssignmentReminders + tasksAssignmentReminders + groceriesAssignmentReminders
        await migrateLegacyAssigneeStorage(reminders: assignmentReminders)

        if let houseCalendar {
            let rotated = reconcileChores(fetched[houseCalendar.calendarIdentifier] ?? [])
            for rotation in rotated {
                await familySync.save(key: FamilySyncKey.choreAssignee(rotation.choreID), payload: Self.assigneePayload(rotation.assignee))
            }
        }

        lists = mapped
        let loadedGroceries = items(from: fetched, calendar: groceriesCalendar, bucket: .groceries).sortedForShopping()
        if groceriesCalendar != nil {
            recordNewGroceryPurchases(loadedGroceries)
            _ = await absorbCompletedGroceries(loadedGroceries)
            if token != generation { return }
        }
        groceryItems = loadedGroceries
        houseItems = items(from: fetched, calendar: houseCalendar, bucket: .house).sortedForTodos()
        taskItems = items(from: fetched, calendar: tasksCalendar, bucket: .tasks).sortedForTodos()
        milestoneItems = items(from: fetched, calendar: milestonesCalendar, bucket: .milestones)
        let pantrySource = resolveCalendar(id: settings.pantryListID, name: settings.pantryListName)
        var pantryReminders: [EKReminder] = []
        if let pantrySource {
            if let cached = fetched[pantrySource.calendarIdentifier] {
                pantryReminders = cached
            } else {
                pantryReminders = await fetchReminders(in: pantrySource)
                if token != generation { return }
            }
        }

        let assignable = (houseCalendar.flatMap { fetched[$0.calendarIdentifier] } ?? [])
            + (tasksCalendar.flatMap { fetched[$0.calendarIdentifier] } ?? [])
        await migrateToFamilySyncIfNeeded(assignableReminders: assignable, pantryReminders: pantryReminders)
        await migrateChoreAisleMilestoneIfNeeded(
            choreReminders: houseCalendar.flatMap { fetched[$0.calendarIdentifier] } ?? [],
            groceryReminders: groceriesCalendar.flatMap { fetched[$0.calendarIdentifier] } ?? [],
            milestoneReminders: milestonesCalendar.flatMap { fetched[$0.calendarIdentifier] } ?? []
        )

        if let pantrySource {
            pantryItems = pantryReminders.map { reminder in
                overlayFamilySync(Self.item(from: reminder, calendar: pantrySource, bucket: .pantry, adults: adults))
            }
        } else {
            pantryItems = []
        }
        isLoading = false
        hasLoaded = true
        revision += 1
        // Every mutate(_:) (complete/add/delete/rename) routes through
        // refresh() -> performReload(), so this one spot after the reload
        // covers "whenever groceries refresh or mutate" without a separate
        // hook at each call site.
        BrightDoorWidgetStore.writeGroceryRemainingCount(incompleteGroceryCount)
    }

    private func fetchReminders(in calendar: EKCalendar) async -> [EKReminder] {
        let predicate = eventStore.predicateForReminders(in: [calendar])
        return await withCheckedContinuation { continuation in
            eventStore.fetchReminders(matching: predicate) { reminders in
                continuation.resume(returning: reminders ?? [])
            }
        }
    }

    private func items(from fetched: [String: [EKReminder]], calendar: EKCalendar?, bucket: ReminderBucket) -> [ReminderItem] {
        guard let calendar else { return [] }
        return (fetched[calendar.calendarIdentifier] ?? []).map { reminder in
            overlayFamilySync(Self.item(from: reminder, calendar: calendar, bucket: bucket, adults: adults))
        }
    }

    /// Applies the latest `FamilySyncStore` record for a reminder's assignee,
    /// pantry use-by date, grocery aisle override, or milestone note over the
    /// value already parsed from Reminders, so a change synced from the other
    /// phone shows up even before this device's own Reminders copy catches up.
    /// A chore's assignee is keyed by its chore series id rather than the
    /// reminder id, since completing a chore rotates the assignee onto a new
    /// reminder each time.
    private func overlayFamilySync(_ item: ReminderItem) -> ReminderItem {
        var item = item
        if let choreID = ChoreTag.choreID(in: item.notes) {
            if let payload = familySync.value(for: FamilySyncKey.choreAssignee(choreID)) {
                let person = person(fromPayload: payload)
                item.notes = AssigneeTag.notes(applying: person, to: item.notes, adults: adults)
                item.assignee = person
            }
        } else if let payload = familySync.value(for: FamilySyncKey.assignee(item.id)) {
            let person = person(fromPayload: payload)
            item.notes = AssigneeTag.notes(applying: person, to: item.notes, adults: adults)
            item.assignee = person
        }
        if item.bucket == .pantry, let payload = familySync.value(for: FamilySyncKey.useBy(item.id)) {
            item.dueDate = payload == Self.clearedPayload ? nil : Self.isoFormatter.date(from: payload)
            item.dueHasTime = false
        }
        if item.bucket == .groceries, let payload = familySync.value(for: FamilySyncKey.aisle(item.id)) {
            let aisle = payload == Self.clearedPayload ? nil : AisleTag.aisle(named: payload)
            item.notes = AisleTag.notes(applying: aisle, to: item.notes)
        }
        if item.bucket == .milestones, let payload = familySync.value(for: FamilySyncKey.milestone(item.id)) {
            item.notes = payload
        }
        return item
    }

    /// Pushes the assignee and pantry use-by date that already live in
    /// Reminders into `FamilySyncStore`, once, the first time each reminder is
    /// seen. Guarded by a UserDefaults flag so it only runs once per install,
    /// and skips any reminder that already has a synced record (`performReload`
    /// already called `fetchAll()` for this pass) so a newer value from the
    /// other phone is never overwritten by this device's possibly-stale local copy.
    private func migrateToFamilySyncIfNeeded(assignableReminders: [EKReminder], pantryReminders: [EKReminder]) async {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.familySyncMigrationKey) else { return }
        for reminder in assignableReminders {
            let notes = reminder.notes ?? ""
            guard ChoreTag.choreID(in: notes) == nil, let person = AssigneeTag.person(in: notes, adults: adults) else { continue }
            let key = FamilySyncKey.assignee(reminder.calendarItemIdentifier)
            guard familySync.value(for: key) == nil else { continue }
            await familySync.save(key: key, payload: Self.assigneePayload(person))
        }
        for reminder in pantryReminders {
            guard let due = Self.dueInfo(from: reminder)?.date else { continue }
            let key = FamilySyncKey.useBy(reminder.calendarItemIdentifier)
            guard familySync.value(for: key) == nil else { continue }
            await familySync.save(key: key, payload: Self.useByPayload(due))
        }
        defaults.set(true, forKey: Self.familySyncMigrationKey)
    }

    /// Pushes chore rotation assignees, grocery aisle overrides, and Jack's
    /// milestone notes that already live in Reminders into `FamilySyncStore`,
    /// once, the first time each record is seen. Guarded by its own
    /// UserDefaults flag, and skips any record that already has a synced
    /// value so a newer value from the other phone is never overwritten by
    /// this device's possibly-stale local copy.
    private func migrateChoreAisleMilestoneIfNeeded(
        choreReminders: [EKReminder],
        groceryReminders: [EKReminder],
        milestoneReminders: [EKReminder]
    ) async {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.extendedFamilySyncMigrationKey) else { return }
        for reminder in choreReminders {
            let notes = reminder.notes ?? ""
            guard let choreID = ChoreTag.choreID(in: notes) else { continue }
            let key = FamilySyncKey.choreAssignee(choreID)
            guard familySync.value(for: key) == nil else { continue }
            await familySync.save(key: key, payload: Self.assigneePayload(AssigneeTag.person(in: notes, adults: adults)))
        }
        for reminder in groceryReminders {
            guard let aisle = AisleTag.aisle(in: reminder.notes ?? "") else { continue }
            let key = FamilySyncKey.aisle(reminder.calendarItemIdentifier)
            guard familySync.value(for: key) == nil else { continue }
            await familySync.save(key: key, payload: Self.aislePayload(aisle))
        }
        for reminder in milestoneReminders {
            guard let notes = reminder.notes?.nilIfBlank else { continue }
            let key = FamilySyncKey.milestone(reminder.calendarItemIdentifier)
            guard familySync.value(for: key) == nil else { continue }
            await familySync.save(key: key, payload: notes)
        }
        defaults.set(true, forKey: Self.extendedFamilySyncMigrationKey)
    }

    private static let familySyncMigrationKey = "familySyncMigratedAssigneeAndUseBy"
    private static let extendedFamilySyncMigrationKey = "familySyncMigratedChoreAisleMilestone"
    private static let legacyAssigneeMigrationKey = "legacyAssigneeIDsMigrated"
    private static let clearedPayload = "none"

    /// Rewrites stored `Ben` / `Jordyn` assignment values (and any assignment
    /// still stored as a display name) to the adult's id, in both reminder
    /// notes and `FamilySyncStore` payloads. Skips until a profile exists so
    /// a launch before onboarding does not freeze the flag.
    private func migrateLegacyAssigneeStorage(reminders: [EKReminder]) async {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.legacyAssigneeMigrationKey) else { return }
        guard !adults.isEmpty else { return }

        let storedAssignments = familySync.records.filter { entry in
            entry.key.hasPrefix("assignee:") || entry.key.hasPrefix("chore:")
        }
        for (key, record) in storedAssignments {
            guard record.payload != Self.clearedPayload else { continue }
            guard let person = AssigneeTag.resolvedPerson(stored: record.payload, adults: adults) else { continue }
            guard person.rawValue != record.payload else { continue }
            await familySync.save(key: key, payload: person.rawValue)
        }

        var changed = false
        for reminder in reminders {
            let notes = reminder.notes ?? ""
            guard let token = AssigneeTag.assignmentToken(in: notes),
                  let person = AssigneeTag.resolvedPerson(stored: token, adults: adults),
                  person.rawValue != token else { continue }
            guard reminder.calendar?.allowsContentModifications != false else { continue }
            let rewritten = AssigneeTag.notes(applying: person, to: notes, adults: adults)
            guard rewritten != notes else { continue }
            reminder.notes = rewritten.nilIfBlank
            do {
                try eventStore.save(reminder, commit: false)
                changed = true
            } catch {
                continue
            }
        }
        if changed {
            try? eventStore.commit()
        }
        defaults.set(true, forKey: Self.legacyAssigneeMigrationKey)
    }
    private static let isoFormatter = ISO8601DateFormatter()

    private static func assigneePayload(_ person: HouseholdPerson?) -> String {
        person?.rawValue ?? clearedPayload
    }

    private func person(fromPayload payload: String) -> HouseholdPerson? {
        guard payload != Self.clearedPayload else { return nil }
        if let resolved = AssigneeTag.resolvedPerson(stored: payload, adults: adults) {
            return resolved
        }
        // Profile not loaded yet: keep the raw token so a refresh does not
        // clear an assignment we cannot resolve.
        return adults.isEmpty ? HouseholdPerson(rawValue: payload) : nil
    }

    private static func useByPayload(_ date: Date?) -> String {
        date.map(isoFormatter.string(from:)) ?? clearedPayload
    }

    private static func aislePayload(_ aisle: GroceryAisle?) -> String {
        aisle?.rawValue ?? clearedPayload
    }

    static func item(from reminder: EKReminder, calendar: EKCalendar, bucket: ReminderBucket, adults: [FamilyAdultProfile]) -> ReminderItem {
        let due = dueInfo(from: reminder)
        let notes = reminder.notes ?? ""
        return ReminderItem(
            id: reminder.calendarItemIdentifier,
            title: reminder.title ?? "",
            notes: notes,
            isCompleted: reminder.isCompleted,
            dueDate: due?.date,
            dueHasTime: due?.hasTime ?? false,
            completionDate: reminder.completionDate,
            createdAt: reminder.creationDate ?? .distantPast,
            listID: calendar.calendarIdentifier,
            listName: calendar.title,
            bucket: bucket,
            hasAlarm: reminder.hasAlarms,
            choreFrequency: ChoreFrequency.from(rules: reminder.recurrenceRules, due: due?.date),
            assignee: AssigneeTag.person(in: notes, adults: adults),
            kidID: ChoreTag.kidID(in: notes),
            starValue: ChoreTag.starValue(in: notes)
        )
    }

    private func resolveInfo(id: String?, name: String) -> ReminderListInfo? {
        if let id, let match = lists.first(where: { $0.id == id }) {
            return match
        }
        let targets = Set(ListDefaults.matchNames(for: name).map(ListDefaults.normalizeListName))
        return lists.first { targets.contains(ListDefaults.normalizeListName($0.title)) }
    }

    private func resolveCalendar(id: String?, name: String, in calendars: [EKCalendar]? = nil) -> EKCalendar? {
        let calendars = calendars ?? eventStore.calendars(for: .reminder)
        if let id, let match = calendars.first(where: { $0.calendarIdentifier == id }) {
            return match
        }
        let targets = Set(ListDefaults.matchNames(for: name).map(ListDefaults.normalizeListName))
        return calendars.first { targets.contains(ListDefaults.normalizeListName($0.title)) }
    }

    /// Prefers the Groceries list’s own account so Pantry lands alongside it, then
    /// the system’s default reminders account, then any account that can actually
    /// hold reminders. Exchange, subscribed, and birthday sources never qualify.
    private func preferredReminderSource() -> EKSource? {
        if let groceries = resolveCalendar(id: settings.groceriesListID, name: settings.groceriesListName),
           canHoldReminders(groceries.source) {
            return groceries.source
        }
        if let defaultSource = eventStore.defaultCalendarForNewReminders()?.source,
           canHoldReminders(defaultSource) {
            return defaultSource
        }
        let sources = eventStore.sources
        if let iCloud = sources.first(where: { source in
            source.sourceType == .calDAV
                && source.title.localizedCaseInsensitiveContains("icloud")
                && canHoldReminders(source)
        }) {
            return iCloud
        }
        if let local = sources.first(where: { $0.sourceType == .local && canHoldReminders($0) }) {
            return local
        }
        return nil
    }

    private func canHoldReminders(_ source: EKSource) -> Bool {
        if !source.calendars(for: .reminder).isEmpty {
            return true
        }
        switch source.sourceType {
        case .calDAV, .local:
            return true
        default:
            return false
        }
    }

    private func makeListInfo(_ calendar: EKCalendar) -> ReminderListInfo {
        ReminderListInfo(
            id: calendar.calendarIdentifier,
            title: calendar.title,
            source: calendar.source.title,
            allowsModifications: calendar.allowsContentModifications,
            tint: Color(cgColor: calendar.cgColor)
        )
    }

    private func replace(_ id: String, _ update: (inout ReminderItem) -> Void) {
        func apply(_ items: inout [ReminderItem]) {
            guard let index = items.firstIndex(where: { $0.id == id }) else { return }
            update(&items[index])
        }
        apply(&groceryItems)
        apply(&houseItems)
        apply(&taskItems)
        apply(&milestoneItems)
        apply(&pantryItems)
    }

    private func removeLocal(_ id: String) {
        groceryItems.removeAll { $0.id == id }
        houseItems.removeAll { $0.id == id }
        taskItems.removeAll { $0.id == id }
        milestoneItems.removeAll { $0.id == id }
        pantryItems.removeAll { $0.id == id }
    }

    private func changePantry(_ transform: ([PantryStock]) -> [PantryStock]) async throws -> PantryChangeResult {
        guard access == .granted else {
            throw HubError(message: "Allow Reminders access first.")
        }
        let calendar = try pantryCalendarCreatingIfNeeded()
        let reminders = await fetchReminders(in: calendar)
        let before = Self.stocks(from: reminders)
        let after = transform(before)
        generation += 1
        let result: PantryChangeResult
        do {
            result = try applyStockChange(from: before, to: after, calendar: calendar)
        } catch {
            await refresh()
            throw error
        }
        await refresh()
        return result
    }

    /// Checking off a grocery, including on the other phone, stocks the pantry once.
    /// The first refresh records groceries that were already complete so old history is not imported.
    private func absorbCompletedGroceries(_ items: [ReminderItem]) async -> Bool {
        let defaults = UserDefaults.standard
        let completed = items.filter(\.isCompleted)
        let forced = Set(defaults.stringArray(forKey: PantryStockMemory.forced) ?? [])
        var stocked = Set(defaults.stringArray(forKey: PantryStockMemory.stocked) ?? [])
        if defaults.bool(forKey: PantryStockMemory.seeded) == false {
            for item in completed where forced.contains(item.id) == false {
                stocked.insert(item.id)
            }
            defaults.set(true, forKey: PantryStockMemory.seeded)
        }
        let completedIDs = Set(completed.map(\.id))
        stocked = stocked.intersection(completedIDs)
        let pending = completed.filter { stocked.contains($0.id) == false }
        guard !pending.isEmpty else {
            defaults.set(Array(stocked), forKey: PantryStockMemory.stocked)
            return false
        }
        do {
            let calendar = try pantryCalendarCreatingIfNeeded()
            let reminders = await fetchReminders(in: calendar)
            let before = Self.stocks(from: reminders)
            var next = before
            for item in pending {
                let incoming = PantryStock(
                    id: "",
                    name: item.title,
                    quantity: nil,
                    unit: nil,
                    category: AisleTag.aisle(in: item.notes)
                )
                next = PantryMath.merge(next, incoming: incoming)
                stocked.insert(item.id)
            }
            _ = try applyStockChange(from: before, to: next, calendar: calendar)
            var stillForced = forced
            for item in pending {
                stillForced.remove(item.id)
            }
            defaults.set(Array(stocked), forKey: PantryStockMemory.stocked)
            defaults.set(Array(stillForced), forKey: PantryStockMemory.forced)
            return true
        } catch {
            errorMessage = error.localizedDescription
            let pendingIDs = Set(pending.map(\.id))
            defaults.set(Array(stocked.subtracting(pendingIDs)), forKey: PantryStockMemory.stocked)
            return false
        }
    }

    private func rememberNeedsStock(_ id: String) {
        var ids = Set(UserDefaults.standard.stringArray(forKey: PantryStockMemory.forced) ?? [])
        ids.insert(id)
        UserDefaults.standard.set(Array(ids), forKey: PantryStockMemory.forced)
    }

    /// Feeds `GroceryPurchaseHistory` from any grocery completed outside this
    /// app's own checkbox — Siri, the Reminders app, Apple Watch, another
    /// device — using the same "newly completed since last reload" detection
    /// `absorbCompletedGroceries` uses for pantry auto-stock, but with its
    /// own recorded-id set so an in-app completion (already recorded by
    /// `setCompleted`/`markGroceryPurchaseRecorded`) isn't recorded twice.
    /// The first run seeds from every already-completed grocery instead of
    /// starting the purchase log from zero.
    private func recordNewGroceryPurchases(_ items: [ReminderItem]) {
        let defaults = UserDefaults.standard
        let completions = items.filter(\.isCompleted).map {
            GroceryPurchaseHistorySeeder.Completion(id: $0.id, title: $0.displayTitle, date: $0.completionDate ?? Date())
        }
        if defaults.bool(forKey: GroceryHistoryMemory.seeded) == false {
            for item in completions {
                GroceryPurchaseHistory.record(titles: [item.title], date: item.date)
            }
            defaults.set(true, forKey: GroceryHistoryMemory.seeded)
            defaults.set(Array(completions.map(\.id)), forKey: GroceryHistoryMemory.recorded)
            return
        }
        let recorded = Set(defaults.stringArray(forKey: GroceryHistoryMemory.recorded) ?? [])
        let result = GroceryPurchaseHistorySeeder.pending(completions: completions, recorded: recorded)
        for item in result.pending {
            GroceryPurchaseHistory.record(titles: [item.title], date: item.date)
        }
        defaults.set(Array(result.recorded), forKey: GroceryHistoryMemory.recorded)
    }

    /// Marks a grocery completed in-app as already recorded, so the
    /// reload-time detection in `recordNewGroceryPurchases` doesn't record it
    /// again right after `setCompleted` already did.
    private func markGroceryPurchaseRecorded(_ id: String) {
        var ids = Set(UserDefaults.standard.stringArray(forKey: GroceryHistoryMemory.recorded) ?? [])
        ids.insert(id)
        UserDefaults.standard.set(Array(ids), forKey: GroceryHistoryMemory.recorded)
    }

    private func pantryCalendarCreatingIfNeeded() throws -> EKCalendar {
        if let calendar = resolveCalendar(id: settings.pantryListID, name: settings.pantryListName) {
            guard calendar.allowsContentModifications else {
                throw HubError(message: "“\(calendar.title)” is read-only.")
            }
            return calendar
        }
        let created = try createList(named: settings.pantryListName)
        let id: String
        let name: String
        switch created {
        case .created(let createdID, let createdName, _):
            id = createdID
            name = createdName
        case .alreadyExists(let existingID, let existingName):
            id = existingID
            name = existingName
        }
        settings.setPantryList(id: id, name: name)
        guard let calendar = resolveCalendar(id: id, name: name) else {
            throw HubError(message: "Pantry couldn’t be created.")
        }
        guard calendar.allowsContentModifications else {
            throw HubError(message: "“\(calendar.title)” is read-only.")
        }
        return calendar
    }

    private func applyStockChange(from before: [PantryStock], to after: [PantryStock], calendar: EKCalendar) throws -> PantryChangeResult {
        let beforeByID = Dictionary(before.compactMap { stock -> (String, PantryStock)? in
            guard !stock.id.isEmpty else { return nil }
            return (stock.id, stock)
        }, uniquingKeysWith: { first, _ in first })
        let afterIDs = Set(after.compactMap { stock -> String? in
            guard !stock.id.isEmpty else { return nil }
            return stock.id
        })
        var removed = 0
        var updated = 0
        var added = 0
        for stock in before where !stock.id.isEmpty && afterIDs.contains(stock.id) == false {
            if let reminder = eventStore.calendarItem(withIdentifier: stock.id) as? EKReminder {
                try eventStore.remove(reminder, commit: false)
                removed += 1
            }
        }
        for stock in after {
            if stock.id.isEmpty || beforeByID[stock.id] == nil {
                let reminder = EKReminder(eventStore: eventStore)
                reminder.calendar = calendar
                reminder.title = stock.name
                reminder.notes = PantryTag.notes(
                    quantity: stock.quantity,
                    unit: stock.unit,
                    category: stock.category,
                    low: stock.isLow,
                    body: ""
                ).nilIfBlank
                try eventStore.save(reminder, commit: false)
                added += 1
                continue
            }
            guard let previous = beforeByID[stock.id], previous != stock else { continue }
            guard let reminder = eventStore.calendarItem(withIdentifier: stock.id) as? EKReminder else { continue }
            try ensureWritable(reminder)
            reminder.title = stock.name
            let body = PantryTag.body(in: reminder.notes ?? "")
            reminder.notes = PantryTag.notes(
                quantity: stock.quantity,
                unit: stock.unit,
                category: stock.category,
                low: stock.isLow,
                body: body
            ).nilIfBlank
            try eventStore.save(reminder, commit: false)
            updated += 1
        }
        if removed == 0 && updated == 0 && added == 0 {
            return PantryChangeResult(removed: 0, updated: 0, added: 0)
        }
        try eventStore.commit()
        return PantryChangeResult(removed: removed, updated: updated, added: added)
    }

    private static func stocks(from reminders: [EKReminder]) -> [PantryStock] {
        reminders.filter { !$0.isCompleted }.map { reminder in
            let notes = reminder.notes ?? ""
            return PantryStock(
                id: reminder.calendarItemIdentifier,
                name: reminder.title ?? "",
                quantity: PantryTag.quantity(in: notes),
                unit: PantryTag.unit(in: notes),
                category: PantryTag.category(in: notes),
                isLow: PantryTag.isLow(in: notes)
            )
        }
    }

    private enum PantryStockMemory {
        static let seeded = "pantryCompletionSeeded"
        static let stocked = "pantryStockedGroceryIDs"
        static let forced = "pantryNeedsStockIDs"
    }

    private enum GroceryHistoryMemory {
        static let seeded = "groceryPurchaseHistorySeeded"
        static let recorded = "groceryPurchaseHistoryRecordedIDs"
    }

    private static func dueInfo(from reminder: EKReminder) -> (date: Date, hasTime: Bool)? {
        guard var components = reminder.dueDateComponents else { return nil }
        if components.calendar == nil {
            components.calendar = .current
        }
        guard let date = components.date else { return nil }
        return (date, components.hour != nil)
    }

    private static func components(for date: Date, hasTime: Bool) -> DateComponents {
        var calendar = Calendar.current
        calendar.timeZone = .current
        let units: Set<Calendar.Component> = hasTime
            ? [.year, .month, .day, .hour, .minute]
            : [.year, .month, .day]
        var components = calendar.dateComponents(units, from: date)
        components.calendar = calendar
        components.timeZone = hasTime ? .current : nil
        return components
    }
}

#if DEBUG
extension ReminderStore {
    /// `DemoSeed`'s entry point: sets every published collection directly
    /// and marks authorization as granted, so Groceries/To-Dos/Milestones
    /// render the sample rows immediately instead of a "connect Reminders"
    /// empty state or permission wall. `prepare()`/`performReload()` are
    /// both guarded to no-op while `DemoSeed.isActive`, so a later refresh
    /// (pull-to-refresh, EventKit change notification, scene activation)
    /// never overwrites this with a real — and, in a CI simulator, empty or
    /// permission-walled — EventKit read.
    func applyDemoData(
        lists: [ReminderListInfo],
        groceryItems: [ReminderItem],
        houseItems: [ReminderItem],
        taskItems: [ReminderItem],
        milestoneItems: [ReminderItem]
    ) {
        authorization = .fullAccess
        self.lists = lists
        self.groceryItems = groceryItems
        self.houseItems = houseItems
        self.taskItems = taskItems
        self.milestoneItems = milestoneItems
        self.pantryItems = []
        isLoading = false
        hasLoaded = true
        revision += 1
    }
}
#endif
