import EventKit
import Observation
import SwiftUI
import UIKit

/// Groceries, Pantry, House/Tasks to-dos (including chores), and Milestones
/// — backed by `HouseholdListStore`, the app's own CloudKit-synced storage,
/// rather than Apple Reminders. Every bucket exists automatically for a new
/// install; no Reminders permission is requested for any of this.
///
/// Kept as the class every existing view, Ask action, widget, and Siri
/// intent already depends on — same name, same published properties, same
/// method signatures, same `ReminderItem` model — so none of those callers
/// needed to change for the storage swap. `eventStore` survives for the
/// one-time, read-only migration out of Reminders (`runMigrationIfNeeded`),
/// for `provisionList`/`createList` (kept for `SettingsListsView`'s "create
/// a list to sync to" affordance), and for the optional one-way app ->
/// Reminders mirror (`reconcileRemindersMirror`) — none of which core use
/// needs, since every bucket already exists on its own.
@MainActor
@Observable
final class ReminderStore: HubErrorReporting {
    private let eventStore: EKEventStore
    private let settings: HubSettings
    private let familyProfile: FamilyProfileStore
    private let household: HouseholdListStore

    /// Real EventKit authorization, tracked for `lists`/the Reminders
    /// migration and a future optional per-list Reminders sync — never
    /// requested by `prepare()` any more, since core use needs none of it.
    private(set) var authorization: EKAuthorizationStatus
    private(set) var lists: [ReminderListInfo] = []
    private(set) var groceryItems: [ReminderItem] = []
    private(set) var houseItems: [ReminderItem] = []
    private(set) var taskItems: [ReminderItem] = []
    private(set) var milestoneItems: [ReminderItem] = []
    private(set) var pantryItems: [ReminderItem] = []
    /// User-created lists on top of the five built-in buckets — see
    /// `HouseholdListDefinition`. Sorted by name; `customListItems` is every
    /// custom-list item across every list, unsorted — use
    /// `customListItems(for:)` for one list's own, sorted rows.
    private(set) var customLists: [HouseholdListDefinition] = []
    private(set) var customListItems: [HouseholdCustomListItem] = []
    /// Display name/icon/hidden flag for House and Tasks — see
    /// `BuiltInListMeta`. `HubSettings.houseListName`/`tasksListName` stay
    /// the names used to find/mirror into an Apple Reminders list; these
    /// are what the To-Dos tab actually displays.
    private(set) var houseMeta = BuiltInListMeta(name: BuiltInListDefaults.name(for: .house), icon: BuiltInListDefaults.icon(for: .house))
    private(set) var tasksMeta = BuiltInListMeta(name: BuiltInListDefaults.name(for: .tasks), icon: BuiltInListDefaults.icon(for: .tasks))
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    /// Bumps after each reload so notifications can be rebuilt.
    private(set) var revision = 0
    var errorMessage: String?

    private var reloadChain: Task<Void, Never>?
    /// Batch-added groceries from this session. If a later sync drops one of
    /// these keys entirely (a normal delete leaves a tombstone), the next
    /// reload writes it back so a recipe/meal/Ask batch doesn't vanish
    /// after it briefly appeared.
    private var recentBatchAdds: [HouseholdListRecord] = []

    init(eventStore: EKEventStore, settings: HubSettings, familySync: FamilySyncStore, familyProfile: FamilyProfileStore) {
        self.eventStore = eventStore
        self.settings = settings
        self.familyProfile = familyProfile
        self.household = HouseholdListStore(familySync: familySync)
        authorization = EKEventStore.authorizationStatus(for: .reminder)
    }

    /// The configured adults, in profile order. Assignment, filters, and
    /// chore rotation are all built from this rather than a fixed pair of
    /// people.
    private var adults: [FamilyAdultProfile] {
        familyProfile.profile?.adults ?? []
    }

    /// Always granted: every bucket this store manages lives in the app's
    /// own CloudKit storage, which needs no system permission.
    var access: HubAccess { .granted }

    var resolvedGroceries: ReminderListInfo? {
        Self.appOwnedList(bucket: .groceries, name: settings.groceriesListName)
    }

    var resolvedHouse: ReminderListInfo? {
        Self.appOwnedList(bucket: .house, name: houseMeta.name)
    }

    var resolvedTasks: ReminderListInfo? {
        Self.appOwnedList(bucket: .tasks, name: tasksMeta.name)
    }

    /// Whether House currently shows in the To-Dos tab — hidden only once a
    /// family has deleted it *and* it has no open items (see
    /// `BuiltInListVisibility`), so it reappears on its own the moment Siri
    /// or a chore adds something back to it.
    var houseListVisible: Bool {
        BuiltInListVisibility.isVisible(isHidden: houseMeta.isHidden, hasOpenItems: houseItems.contains { !$0.isCompleted })
    }

    var tasksListVisible: Bool {
        BuiltInListVisibility.isVisible(isHidden: tasksMeta.isHidden, hasOpenItems: taskItems.contains { !$0.isCompleted })
    }

    /// Every custom-list item, converted to the same `ReminderItem` shape
    /// House/Tasks rows use, so `TodosView` can render every list with the
    /// exact same row/actions. Deliberately kept out of `todos`/
    /// `overdueCount`/widgets/digests — those only ever read `houseItems`/
    /// `taskItems`.
    var customListReminderItems: [ReminderItem] {
        let namesByID = Dictionary(customLists.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return customListItems.map { makeItem(from: $0, listName: namesByID[$0.listID] ?? "") }
    }

    var resolvedMilestones: ReminderListInfo? {
        Self.appOwnedList(bucket: .milestones, name: settings.milestonesListName)
    }

    var resolvedPantry: ReminderListInfo? {
        Self.appOwnedList(bucket: .pantry, name: settings.pantryListName)
    }

    /// Real Reminders lists only — excludes the synthetic app-owned entries
    /// `buildLists()` adds for `TodosView`'s section grouping — since the
    /// optional sync picker in `SettingsListsView` needs an actual Reminders
    /// list to mirror into.
    var mirrorableLists: [ReminderListInfo] {
        lists.filter { $0.allowsModifications && $0.source != "BrightDoor" }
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
        await refresh()
    }

    /// Requests Reminders access only when the optional sync toggle in
    /// `SettingsListsView` is turned on — core use never calls this, and
    /// `prepare()` never requests it either. Returns whether access ended
    /// up granted; the caller decides what to show if it didn't.
    func requestRemindersSyncAccess() async -> Bool {
        authorization = EKEventStore.authorizationStatus(for: .reminder)
        if AccessMapping.reminders(authorization) == .granted { return true }
        if AccessMapping.reminders(authorization) == .notDetermined {
            do {
                _ = try await eventStore.requestFullAccessToReminders()
            } catch {
                report(error)
            }
            authorization = EKEventStore.authorizationStatus(for: .reminder)
        }
        return AccessMapping.reminders(authorization) == .granted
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
        if completed {
            PartnerHeadsUpMonitor.shared.noteLocalCompletion(id: id)
        }
        if household.freshCustomListItems.contains(where: { $0.id == id }) {
            try await setCustomListItemCompleted(completed, id: id)
            return
        }
        try await mutate {
            guard let record = household.item(id: id) else {
                throw HubError(message: "That item is no longer available.")
            }
            if completed, record.bucket == .groceries {
                rememberNeedsStock(id)
                GroceryPurchaseHistory.record(titles: [makeItem(from: record).displayTitle])
                markGroceryPurchaseRecorded(id)
            }
            let isChore = ChoreTag.choreID(in: record.notes) != nil && record.recurrence != nil
            if completed, isChore {
                await completeChore(record)
            } else if !completed,
                      let reopen = ChoreReopen.plan(reopening: record, among: household.freshItems) {
                // Undo / uncheck of a repeating chore: put the repeat back on
                // this occurrence and drop the next one it created.
                await household.save(reopen.restored)
                await household.delete(id: reopen.removeNextID)
            } else if !completed,
                      ChoreReopen.wouldDuplicate(reopening: record, among: household.freshItems) {
                throw HubError(message: "This chore has already moved on to its next turn, so this one stays checked off.")
            } else {
                var next = record
                next.isCompleted = completed
                next.completionDate = completed ? (next.completionDate ?? Date()) : nil
                await household.save(next)
            }
        }
    }

    func delete(id: String) async throws {
        if household.freshCustomListItems.contains(where: { $0.id == id }) {
            try await deleteCustomListItem(id: id)
            return
        }
        try await mutate {
            await household.delete(id: id)
        }
    }

    func rename(_ item: ReminderItem, to newTitle: String) async throws {
        if let custom = household.freshCustomListItems.first(where: { $0.id == item.id }) {
            try await renameCustomListItem(custom, to: newTitle)
            return
        }
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        try await mutate {
            guard var record = household.item(id: item.id) else {
                throw HubError(message: "That item is no longer available.")
            }
            record.title = title
            await household.save(record)
        }
    }

    /// Adds one grocery item unless an open item with the same name (any
    /// case, singular or plural) is already on the list — the same match the
    /// batch, Siri and recipe paths use, so a double tap or a repeat entry
    /// never makes a second row.
    func addGrocery(title rawTitle: String) async throws {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        try await mutate {
            let openTitles = household.freshItems
                .filter { $0.bucket == .groceries && !$0.isCompleted }
                .map(\.title)
            guard !PantryName.isAlreadyListed(title, openTitles: openTitles) else { return }
            await household.save(HouseholdListRecord(bucket: .groceries, title: title))
        }
    }

    func setAisle(_ aisle: GroceryAisle?, id: String) async throws {
        try await mutate {
            guard var record = household.item(id: id) else {
                throw HubError(message: "That item is no longer available.")
            }
            record.notes = AisleTag.notes(applying: aisle, to: record.notes)
            await household.save(record)
        }
    }

    func setAssignee(_ person: HouseholdPerson?, id: String) async throws {
        if household.freshCustomListItems.contains(where: { $0.id == id }) {
            try await setCustomListItemAssignee(person, id: id)
            return
        }
        try await mutate {
            guard var record = household.item(id: id) else {
                throw HubError(message: "That item is no longer available.")
            }
            record.notes = AssigneeTag.notes(applying: person, to: record.notes, adults: adults)
            await household.save(record)
        }
    }

    /// Quick assign/reassign for a chore. An adult keeps any existing kid
    /// star credit. A kid becomes both the responsible person and the one
    /// who earns stars. Anyone clears both the assignee and the kid credit
    /// so the chore lands in the unassigned group.
    func setChoreResponsibility(_ target: ChoreResponsibility, id: String) async throws {
        try await mutate {
            guard var record = household.item(id: id) else {
                throw HubError(message: "That item is no longer available.")
            }
            switch target {
            case .adult(let person):
                record.notes = AssigneeTag.notes(applying: person, to: record.notes, adults: adults)
            case .kid(let kidID):
                let cleared = ChoreTag.removingAlternates(from: AssigneeTag.notes(applying: nil, to: record.notes, adults: adults))
                record.notes = ChoreTag.applyingKidID(kidID, to: cleared)
            case .unassigned:
                let cleared = ChoreTag.removingAlternates(from: AssigneeTag.notes(applying: nil, to: record.notes, adults: adults))
                record.notes = ChoreTag.applyingKidID(nil, to: cleared)
            }
            await household.save(record)
        }
    }

    /// Adds grocery items, skipping titles that match an open item or an earlier line in this batch.
    /// Duplicate checks read straight from storage (`freshItems`), the same
    /// source `addGrocery(title:)` uses, rather than the published
    /// `groceryItems`, which can lag a write made moments earlier.
    func addGroceries(_ additions: [GroceryAddition]) async throws -> GroceryAddResult {
        let storedOpenTitles = household.freshItems
            .filter { $0.bucket == .groceries && !$0.isCompleted }
            .map(\.title)
        let shownOpenTitles = groceryItems.filter { !$0.isCompleted }.map(\.title)
        var seen = Set((storedOpenTitles + shownOpenTitles).compactMap { title -> String? in
            let key = PantryName.matchKey(title)
            return key.isEmpty ? nil : key
        })
        var pending: [HouseholdListRecord] = []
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
            pending.append(HouseholdListRecord(bucket: .groceries, title: title, notes: addition.notes))
        }
        guard !pending.isEmpty else {
            return GroceryAddResult(added: 0, skipped: skipped)
        }
        try await mutate {
            await household.saveAll(pending)
        }
        // Confirm every item actually landed in storage before reporting it
        // as added; rewrite any that didn't, and say so if it still fails
        // instead of closing the recipe review as if it worked.
        var savedIDs = Set(household.freshItems.map(\.id))
        let missing = pending.filter { !savedIDs.contains($0.id) }
        if !missing.isEmpty {
            try await mutate {
                await household.saveAll(missing)
            }
            savedIDs = Set(household.freshItems.map(\.id))
        }
        let addedIDs = pending.map(\.id).filter { savedIDs.contains($0) }
        guard !addedIDs.isEmpty else {
            throw HubError(message: "Couldn’t save to Groceries. Please try again.")
        }
        let addedSet = Set(addedIDs)
        recentBatchAdds.append(contentsOf: pending.filter { addedSet.contains($0.id) })
        return GroceryAddResult(added: addedIDs.count, skipped: skipped + (pending.count - addedIDs.count), addedIDs: addedIDs)
    }

    func clearCompletedGroceries() async throws {
        let completed = groceryItems.filter(\.isCompleted)
        guard !completed.isEmpty else { return }
        await household.deleteAll(ids: completed.map(\.id))
        await refresh()
    }

    /// Saves to `draft.customListID`'s list when set, otherwise to
    /// `draft.bucket` — and if the id being edited currently lives in the
    /// *other* storage (a custom item being moved to House/Tasks, or vice
    /// versa), drops it from there first so the move doesn't leave a
    /// duplicate behind. Both branches are plain in-place saves (bucket or
    /// `listID` changes without a storage move) the rest of the time.
    @discardableResult
    func saveTodo(_ draft: TodoDraft) async throws -> String {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw HubError(message: "Add a title first.")
        }
        if let customListID = draft.customListID {
            return try await saveCustomTodo(draft, title: title, listID: customListID)
        }
        var savedID = ""
        try await mutate {
            if let id = draft.id, household.freshCustomListItems.contains(where: { $0.id == id }) {
                await household.deleteCustomListItem(id: id)
            }
            var record = draft.id.flatMap { household.item(id: $0) } ?? HouseholdListRecord(bucket: draft.bucket, title: "")
            record.bucket = draft.bucket
            record.title = title
            record.notes = ReminderNotes.merging(body: draft.notes, assignee: draft.assignee, source: record.notes, adults: adults)
            if draft.hasDueDate {
                record.dueDate = draft.dueDate
                record.dueHasTime = draft.dueHasTime
            } else {
                record.dueDate = nil
                record.dueHasTime = false
            }
            savedID = record.id
            await household.save(record)
        }
        return savedID
    }

    @discardableResult
    private func saveCustomTodo(_ draft: TodoDraft, title: String, listID: String) async throws -> String {
        var savedID = ""
        try await mutate {
            if let id = draft.id, household.item(id: id) != nil {
                await household.delete(id: id)
            }
            var item = draft.id.flatMap { id in household.freshCustomListItems.first { $0.id == id } }
                ?? HouseholdCustomListItem(listID: listID, title: "")
            item.listID = listID
            item.title = title
            item.notes = AssigneeTag.notes(applying: draft.assignee, to: draft.notes, adults: adults)
            if draft.hasDueDate {
                item.dueDate = draft.dueDate
                item.dueHasTime = draft.dueHasTime
            } else {
                item.dueDate = nil
                item.dueHasTime = false
            }
            savedID = item.id
            await household.saveCustomListItem(item)
        }
        return savedID
    }

    func saveChore(_ draft: ChoreDraft) async throws {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw HubError(message: "Add a title first.")
        }
        var assignee = draft.assignee
        if draft.alternates && assignee == nil {
            assignee = adults.first.map { HouseholdPerson(adultID: $0.id) }
        }
        let frequency = draft.frequency
        let due = ChoreSchedule.initialDate(start: draft.start, frequency: frequency, hasTime: draft.hasTime)

        try await mutate {
            var record = draft.reminderID.flatMap { household.item(id: $0) } ?? HouseholdListRecord(bucket: .house, title: "")
            let existingNotes = record.notes
            let choreID = ChoreTag.choreID(in: existingNotes) ?? draft.choreID ?? UUID().uuidString
            record.bucket = .house
            record.title = title
            record.notes = ChoreTag.choreNotes(
                id: choreID,
                alternates: draft.alternates,
                rotatedFrom: ChoreTag.rotatedFrom(in: existingNotes),
                assignee: assignee,
                kidID: draft.kidID,
                starValue: draft.starValue,
                body: ChoreTag.body(in: AssigneeTag.body(in: existingNotes)),
                adults: adults
            )
            record.dueDate = due
            record.dueHasTime = draft.hasTime
            record.recurrence = HouseholdRecurrence(frequency)
            await household.save(record)
        }
    }

    func addMilestone(_ draft: MilestoneComposer, eventID: String?, kidID: String?) async throws {
        let value = draft.value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            throw HubError(message: "Add a value first.")
        }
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
        try await mutate {
            await household.save(HouseholdListRecord(
                bucket: .milestones,
                title: title,
                notes: notes,
                isCompleted: true,
                dueDate: draft.date,
                dueHasTime: includesTime,
                completionDate: draft.date
            ))
        }
    }

    /// Creates a missing Reminders list, or returns the one that already matches `name`.
    /// No longer needed for core use — every bucket already exists in `HouseholdListStore`
    /// — kept only for `SettingsListsView`'s Reminders list pickers.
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
        guard AccessMapping.reminders(authorization) == .granted else {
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

    /// Completes this occurrence and saves the next one, with its recurrence
    /// still attached. Alternating chores hand the next turn to the other
    /// person. The series id (`Chore-ID:`) carries across occurrences so
    /// `ChoreStars`/`reconcileChores` can still follow the whole history.
    private func completeChore(_ record: HouseholdListRecord) async {
        guard let choreID = ChoreTag.choreID(in: record.notes) else {
            var completedRecord = record
            completedRecord.isCompleted = true
            completedRecord.completionDate = Date()
            await household.save(completedRecord)
            return
        }
        let dueDate = record.dueDate ?? Date()
        let hasTime = record.dueHasTime
        let frequency = record.recurrence?.choreFrequency ?? .daily
        let nextDue = ChoreSchedule.nextDueAfterCompletion(dueDate: dueDate, hasTime: hasTime, frequency: frequency, now: Date())
        let nextPerson = ChoreRotation.nextAssignee(
            current: AssigneeTag.person(in: record.notes, adults: adults),
            alternates: ChoreTag.alternates(in: record.notes),
            adults: adults
        )
        let body = ChoreTag.body(in: AssigneeTag.body(in: record.notes))

        var completedRecord = record
        completedRecord.isCompleted = true
        completedRecord.completionDate = Date()
        completedRecord.recurrence = nil

        let nextRecord = HouseholdListRecord(
            bucket: .house,
            title: record.title,
            notes: ChoreTag.choreNotes(
                id: choreID,
                alternates: ChoreTag.alternates(in: record.notes),
                rotatedFrom: record.id,
                assignee: nextPerson,
                kidID: ChoreTag.kidID(in: record.notes),
                starValue: ChoreTag.starValue(in: record.notes),
                body: body,
                adults: adults
            ),
            dueDate: nextDue,
            dueHasTime: hasTime,
            recurrence: HouseholdRecurrence(frequency)
        )
        await household.save(completedRecord)
        await household.save(nextRecord)
    }

    /// Fixes up a chore series stuck mid-rotation — the open occurrence still
    /// carries the same assignee as the latest completion, rather than the
    /// rotated one — which the other phone's completion could have left
    /// behind if its own `completeChore` write landed here before this
    /// device ever saw it. Pure logic lives in `ChoreRotation.updates`; this
    /// just gathers today's house-bucket records and pushes any fix.
    private func reconcileChores() async {
        let houseRecords = household.freshItems.filter { $0.bucket == .house }
        let snapshots: [ChoreSnapshot] = houseRecords.compactMap { record in
            guard let choreID = ChoreTag.choreID(in: record.notes) else { return nil }
            return ChoreSnapshot(
                id: record.id,
                choreID: choreID,
                assignee: AssigneeTag.person(in: record.notes, adults: adults),
                alternates: ChoreTag.alternates(in: record.notes),
                isCompleted: record.isCompleted,
                completedAt: record.completionDate,
                rotatedFrom: ChoreTag.rotatedFrom(in: record.notes)
            )
        }
        let updates = ChoreRotation.updates(for: snapshots, adults: adults)
        guard !updates.isEmpty else { return }
        var changed: [HouseholdListRecord] = []
        for update in updates {
            guard var record = houseRecords.first(where: { $0.id == update.id }) else { continue }
            record.notes = ChoreTag.applyingRotation(assignee: update.assignee, rotatedFrom: update.rotatedFrom, to: record.notes, adults: adults)
            changed.append(record)
        }
        guard !changed.isEmpty else { return }
        await household.saveAll(changed)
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
            PantryMath.decrement(existing, usages: usages)
        }
    }

    func setPantryCategory(_ category: GroceryAisle?, id: String) async throws {
        try await mutate {
            guard var record = household.item(id: id) else {
                throw HubError(message: "That item is no longer available.")
            }
            record.notes = PantryTag.notes(
                quantity: PantryTag.quantity(in: record.notes),
                unit: PantryTag.unit(in: record.notes),
                category: category,
                low: PantryTag.isLow(in: record.notes),
                body: PantryTag.body(in: record.notes)
            )
            await household.save(record)
        }
    }

    func setPantryLow(_ low: Bool, id: String) async throws {
        try await mutate {
            guard var record = household.item(id: id) else {
                throw HubError(message: "That item is no longer available.")
            }
            record.notes = PantryTag.notes(
                quantity: PantryTag.quantity(in: record.notes),
                unit: PantryTag.unit(in: record.notes),
                category: PantryTag.category(in: record.notes),
                low: low,
                body: PantryTag.body(in: record.notes)
            )
            await household.save(record)
        }
    }

    func setPantryUseBy(_ date: Date?, id: String) async throws {
        try await mutate {
            guard var record = household.item(id: id) else {
                throw HubError(message: "That item is no longer available.")
            }
            record.dueDate = date
            record.dueHasTime = false
            await household.save(record)
        }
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

    // MARK: - Custom lists

    /// Sorted, open-then-completed rows for one custom list — what the
    /// detail screen shows. Reads `customListItems` (refreshed on every
    /// `reload`) rather than `household.freshCustomListItems`, matching how
    /// the view already observes this store for the built-in buckets.
    func customListItems(for listID: String) -> [HouseholdCustomListItem] {
        HouseholdCustomListPlanner.sortedItems(customListItems.filter { $0.listID == listID })
    }

    func openCustomListItemCount(listID: String) -> Int {
        HouseholdCustomListPlanner.openItemCount(listID: listID, items: customListItems)
    }

    @discardableResult
    func createCustomList(name: String, icon: String) async throws -> HouseholdListDefinition {
        let definition: HouseholdListDefinition
        switch HouseholdCustomListPlanner.create(name: name, icon: icon, existing: household.freshCustomListDefinitions) {
        case .success(let value):
            definition = value
        case .failure(let conflict):
            throw HubError(message: conflict.message)
        }
        try await mutate {
            await household.saveCustomListDefinition(definition)
        }
        return definition
    }

    func renameCustomList(id: String, to newName: String, icon: String?) async throws {
        guard let definition = household.customListDefinition(id: id) else {
            throw HubError(message: "That list is no longer available.")
        }
        let updated: HouseholdListDefinition
        switch HouseholdCustomListPlanner.rename(definition, to: newName, icon: icon, existing: household.freshCustomListDefinitions) {
        case .success(let value):
            updated = value
        case .failure(let conflict):
            throw HubError(message: conflict.message)
        }
        try await mutate {
            await household.saveCustomListDefinition(updated)
        }
    }

    /// Tombstones the list definition and every item that belongs to it.
    func deleteCustomList(id: String) async throws {
        try await mutate {
            let itemIDs = HouseholdCustomListPlanner.itemIDsToDelete(forListID: id, items: household.freshCustomListItems)
            await household.deleteCustomListItems(ids: itemIDs)
            await household.deleteCustomListDefinition(id: id)
        }
    }

    func addCustomListItem(title rawTitle: String, listID: String) async throws {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        try await mutate {
            await household.saveCustomListItem(HouseholdCustomListItem(listID: listID, title: title))
        }
    }

    func setCustomListItemCompleted(_ completed: Bool, id: String) async throws {
        try await mutate {
            guard var item = household.freshCustomListItems.first(where: { $0.id == id }) else {
                throw HubError(message: "That item is no longer available.")
            }
            item.isCompleted = completed
            item.completionDate = completed ? (item.completionDate ?? Date()) : nil
            await household.saveCustomListItem(item)
        }
    }

    func renameCustomListItem(_ item: HouseholdCustomListItem, to newTitle: String) async throws {
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        try await mutate {
            guard var current = household.freshCustomListItems.first(where: { $0.id == item.id }) else {
                throw HubError(message: "That item is no longer available.")
            }
            current.title = title
            await household.saveCustomListItem(current)
        }
    }

    func deleteCustomListItem(id: String) async throws {
        try await mutate {
            await household.deleteCustomListItem(id: id)
        }
    }

    func setCustomListItemAssignee(_ person: HouseholdPerson?, id: String) async throws {
        try await mutate {
            guard var item = household.freshCustomListItems.first(where: { $0.id == id }) else {
                throw HubError(message: "That item is no longer available.")
            }
            item.notes = AssigneeTag.notes(applying: person, to: item.notes, adults: adults)
            await household.saveCustomListItem(item)
        }
    }

    // MARK: - Built-in list metadata (House/Tasks name, icon, hidden)

    /// Renames/re-icons House or Tasks the same way a custom list can be —
    /// checked against the *other* built-in list's name and every custom
    /// list's name (see `HouseholdCustomListPlanner.validateBuiltInName`),
    /// not against `bucket`'s own current name, so renaming it back to
    /// what it's already called keeps working.
    func renameBuiltInList(_ bucket: ReminderBucket, name: String, icon: String?) async throws {
        let other: ReminderBucket = bucket == .house ? .tasks : .house
        let otherName = household.freshBuiltInListMeta(bucket: other).name
        let updatedName: String
        switch HouseholdCustomListPlanner.validateBuiltInName(name, otherListNames: [otherName], existing: household.freshCustomListDefinitions) {
        case .success(let value):
            updatedName = value
        case .failure(let conflict):
            throw HubError(message: conflict.message)
        }
        var meta = household.freshBuiltInListMeta(bucket: bucket)
        meta.name = updatedName
        if let icon {
            meta.icon = HouseholdCustomListIcon.sanitized(icon)
        }
        meta.updatedAt = Date()
        try await mutate {
            await household.saveBuiltInListMeta(meta, bucket: bucket)
        }
    }

    /// Clears House's or Tasks's non-chore items and marks it hidden — chore
    /// templates stay (they have their own recurrence, independent of the
    /// list they're displayed under), and the list itself reappears
    /// automatically once it has an open item again (see
    /// `houseListVisible`/`tasksListVisible`).
    func hideBuiltInList(_ bucket: ReminderBucket) async throws {
        var meta = household.freshBuiltInListMeta(bucket: bucket)
        meta.isHidden = true
        meta.updatedAt = Date()
        try await mutate {
            let toDelete = household.freshItems.filter { $0.bucket == bucket && ChoreTag.choreID(in: $0.notes) == nil }
            await household.deleteAll(ids: toDelete.map(\.id))
            await household.saveBuiltInListMeta(meta, bucket: bucket)
        }
    }

    /// Runs a household-store write, then reloads either way so every
    /// published collection reflects it — including on failure, since a
    /// partial write (e.g. one `saveAll` in a batch) still needs a refresh.
    private func mutate(_ body: @MainActor () async throws -> Void) async throws {
        do {
            try await body()
        } catch {
            await refresh()
            throw error
        }
        await refresh()
    }

    private func performReload() async {
        #if DEBUG
        if DemoSeed.isActive {
            applyDemoHouseholdMutations()
            return
        }
        #endif
        authorization = EKEventStore.authorizationStatus(for: .reminder)
        if !hasLoaded {
            isLoading = true
        }

        await household.fetchAll()
        await restoreMissingBatchAdds()
        await runMigrationIfNeeded()
        await reconcileChores()

        houseMeta = household.freshBuiltInListMeta(bucket: .house)
        tasksMeta = household.freshBuiltInListMeta(bucket: .tasks)
        lists = buildLists()
        groceryItems = reminderItems(bucket: .groceries).sortedForShopping()
        houseItems = reminderItems(bucket: .house).sortedForTodos()
        taskItems = reminderItems(bucket: .tasks).sortedForTodos()
        milestoneItems = reminderItems(bucket: .milestones)

        recordNewGroceryPurchases(groceryItems)
        _ = await absorbCompletedGroceries(groceryItems)

        pantryItems = reminderItems(bucket: .pantry)
        let previousCustomListKeys = customLists.map { "\($0.id)|\($0.name)" }
        customLists = HouseholdCustomListPlanner.sortedLists(household.freshCustomListDefinitions)
        if customLists.map({ "\($0.id)|\($0.name)" }) != previousCustomListKeys {
            // Lets Siri learn new/renamed list names for "Add to <list> in BrightDoor".
            ErdahlShortcuts.updateAppShortcutParameters()
        }
        customListItems = household.freshCustomListItems
        await reconcileRemindersMirror()
        await reconcileCustomListRemindersMirror()
        isLoading = false
        hasLoaded = true
        revision += 1
        // Every mutate(_:) (complete/add/delete/rename) routes through
        // refresh() -> performReload(), so this one spot after the reload
        // covers "whenever groceries refresh or mutate" without a separate
        // hook at each call site.
        BrightDoorWidgetStore.writeGroceryRemainingCount(incompleteGroceryCount)
    }

    /// The app-owned entry for every bucket, always present, plus whatever
    /// real Reminders lists this device can see — surfaced for
    /// `SettingsListsView`'s pickers (via `mirrorableLists`), though core
    /// use needs none of them; `TodosView` reads `houseMeta`/`tasksMeta`/
    /// `customLists` directly rather than this synthetic list.
    private func buildLists() -> [ReminderListInfo] {
        let buckets: [ReminderBucket] = [.groceries, .house, .tasks, .milestones, .pantry]
        let synthetic = buckets.map { Self.appOwnedList(bucket: $0, name: listName(for: $0)) }
        guard AccessMapping.reminders(authorization) == .granted else { return synthetic }
        let real = eventStore.calendars(for: .reminder).map(makeListInfo)
        return (synthetic + real).sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
    }

    /// Current household-store rows for `bucket`, converted to `ReminderItem`
    /// — read straight from `familySync.records` (see `HouseholdListStore.freshItems`)
    /// rather than `household.items`, so a write earlier this same reload
    /// (chore rotation, migration) is always reflected here.
    private func reminderItems(bucket: ReminderBucket) -> [ReminderItem] {
        household.freshItems.filter { $0.bucket == bucket }.map(makeItem(from:))
    }

    private func makeItem(from record: HouseholdListRecord) -> ReminderItem {
        ReminderItem(
            id: record.id,
            title: record.title,
            notes: record.notes,
            isCompleted: record.isCompleted,
            dueDate: record.dueDate,
            dueHasTime: record.dueHasTime,
            completionDate: record.completionDate,
            createdAt: record.createdAt,
            listID: record.bucket.appListID,
            listName: listName(for: record.bucket),
            bucket: record.bucket,
            hasAlarm: false,
            choreFrequency: record.recurrence?.choreFrequency,
            assignee: AssigneeTag.person(in: record.notes, adults: adults),
            kidID: ChoreTag.kidID(in: record.notes),
            starValue: ChoreTag.starValue(in: record.notes)
        )
    }

    /// Same shape as `makeItem(from: HouseholdListRecord)`, for a custom
    /// list's own item — `bucket` is `.tasks` as a placeholder (custom
    /// items have no `ReminderBucket` of their own); `customListID` is what
    /// every caller must check first.
    private func makeItem(from item: HouseholdCustomListItem, listName: String) -> ReminderItem {
        ReminderItem(
            id: item.id,
            title: item.title,
            notes: item.notes,
            isCompleted: item.isCompleted,
            dueDate: item.dueDate,
            dueHasTime: item.dueHasTime,
            completionDate: item.completionDate,
            createdAt: item.createdAt,
            listID: TodoListID.custom(item.listID),
            listName: listName,
            bucket: .tasks,
            hasAlarm: false,
            choreFrequency: nil,
            assignee: AssigneeTag.person(in: item.notes, adults: adults),
            kidID: nil,
            starValue: 1,
            customListID: item.listID
        )
    }

    private func listName(for bucket: ReminderBucket) -> String {
        switch bucket {
        case .groceries: return settings.groceriesListName
        case .house: return houseMeta.name
        case .tasks: return tasksMeta.name
        case .milestones: return settings.milestonesListName
        case .pantry: return settings.pantryListName
        }
    }

    private static func appOwnedList(bucket: ReminderBucket, name: String) -> ReminderListInfo {
        ReminderListInfo(id: bucket.appListID, title: name, source: "BrightDoor", allowsModifications: true, tint: HubColor.sage)
    }

    /// Puts back batch-added groceries whose CloudKit key disappeared
    /// without a tombstone. A user delete writes `deleted`, so those stay
    /// gone.
    private func restoreMissingBatchAdds() async {
        guard !recentBatchAdds.isEmpty else { return }
        let missing = recentBatchAdds.filter { household.isMissingFromStore(id: $0.id) }
        guard !missing.isEmpty else { return }
        for record in missing {
            await household.save(record)
        }
    }

    // MARK: - One-time Reminders migration (read-only on Reminders)

    private static let migrationDoneKey = "householdListMigratedFromRemindersV1"

    /// Imports whatever is still in the family's configured Groceries,
    /// House, Tasks, Milestones, and Pantry Reminders lists into
    /// `HouseholdListStore`, once per device, and only if Reminders access
    /// is already granted — never requests it. Read-only: nothing in
    /// Reminders is ever modified or deleted here. Safe to call on every
    /// reload; the first line makes every call after the first one (or
    /// every call at all, for an install that never had Reminders access)
    /// a single `Bool` check.
    private func runMigrationIfNeeded() async {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.migrationDoneKey) else { return }
        guard AccessMapping.reminders(authorization) == .granted else { return }

        let calendars = eventStore.calendars(for: .reminder)
        let configuredLists: [(ReminderBucket, String?, String)] = [
            (.groceries, settings.groceriesListID, settings.groceriesListName),
            (.house, settings.houseListID, settings.houseListName),
            (.tasks, settings.tasksListID, settings.tasksListName),
            (.milestones, settings.milestonesListID, settings.milestonesListName),
            (.pantry, settings.pantryListID, settings.pantryListName)
        ]
        var candidates: [HouseholdListMigration.Candidate] = []
        for (bucket, id, name) in configuredLists {
            guard let calendar = resolveCalendar(id: id, name: name, in: calendars) else { continue }
            let reminders = await fetchReminders(in: calendar)
            candidates.append(contentsOf: reminders.map { Self.candidate(from: $0, bucket: bucket) })
        }
        guard !candidates.isEmpty else {
            defaults.set(true, forKey: Self.migrationDoneKey)
            return
        }
        let planned = HouseholdListMigration.plan(candidates: candidates, existing: household.freshItems)
        if !planned.isEmpty {
            await household.saveAll(planned)
            await household.recordMigrationDone(importedCount: planned.count)
        }
        defaults.set(true, forKey: Self.migrationDoneKey)
    }

    private static func candidate(from reminder: EKReminder, bucket: ReminderBucket) -> HouseholdListMigration.Candidate {
        let due = dueInfo(from: reminder)
        let recurrence = ChoreFrequency.from(rules: reminder.recurrenceRules, due: due?.date).map(HouseholdRecurrence.init)
        return HouseholdListMigration.Candidate(
            externalID: reminder.calendarItemExternalIdentifier ?? reminder.calendarItemIdentifier,
            bucket: bucket,
            title: reminder.title ?? "",
            notes: reminder.notes ?? "",
            isCompleted: reminder.isCompleted,
            dueDate: due?.date,
            dueHasTime: due?.hasTime ?? false,
            completionDate: reminder.completionDate,
            createdAt: reminder.creationDate ?? .distantPast,
            recurrence: recurrence
        )
    }

    private func fetchReminders(in calendar: EKCalendar) async -> [EKReminder] {
        let predicate = eventStore.predicateForReminders(in: [calendar])
        return await withCheckedContinuation { continuation in
            eventStore.fetchReminders(matching: predicate) { reminders in
                continuation.resume(returning: reminders ?? [])
            }
        }
    }

    // MARK: - Optional one-way app -> Reminders mirror

    private static let remindersMirrorMappingsKey = "remindersMirrorMappingsV1"

    /// Pushes Groceries/Pantry/House/Tasks/Milestones changes into whichever
    /// existing Reminders list Settings has chosen for each one, when the
    /// optional "Sync with Apple Reminders" toggle is on — never requests
    /// access itself (see `requestRemindersSyncAccess()`), and never reads
    /// from Reminders here. Runs after every reload so a change synced in
    /// from the other phone's CloudKit write (chore rotation, a completed
    /// grocery) mirrors out too, not just this device's own edits. Safe to
    /// call when sync is off or access isn't granted — both just no-op.
    private func reconcileRemindersMirror() async {
        guard settings.remindersSyncEnabled else { return }
        guard AccessMapping.reminders(authorization) == .granted else { return }
        let buckets: [ReminderBucket] = [.groceries, .house, .tasks, .milestones, .pantry]
        let enabledBuckets = Set(buckets.filter { settings.mirrorListID(for: $0) != nil })
        guard !enabledBuckets.isEmpty else { return }

        let records = household.freshItems
        var mappings = Self.loadMirrorMappings()
        let actions = RemindersMirrorPlanner.plan(records: records, mappings: mappings, enabledBuckets: enabledBuckets)
        guard !actions.isEmpty else { return }

        let recordsByID = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for action in actions {
            switch action.kind {
            case .create:
                guard let record = recordsByID[action.appID],
                      let listID = settings.mirrorListID(for: action.bucket),
                      let calendar = eventStore.calendar(withIdentifier: listID) else { continue }
                let reminder = EKReminder(eventStore: eventStore)
                reminder.calendar = calendar
                Self.apply(record, to: reminder)
                do {
                    try eventStore.save(reminder, commit: true)
                    mappings.append(RemindersMirrorMapping(appID: record.id, bucket: record.bucket, reminderID: reminder.calendarItemIdentifier))
                } catch {
                    report(error)
                }
            case .sync(let reminderID):
                guard let record = recordsByID[action.appID] else { continue }
                guard let reminder = eventStore.calendarItem(withIdentifier: reminderID) as? EKReminder else {
                    // Removed from Reminders outside the app — drop the
                    // mapping so the next reconcile re-creates it.
                    mappings.removeAll { $0.appID == action.appID }
                    continue
                }
                let targetCalendar = settings.mirrorListID(for: action.bucket).flatMap { eventStore.calendar(withIdentifier: $0) }
                // Skip reminders that already match: every save fires
                // EKEventStoreChanged, which triggers another reload and
                // reconcile, so re-saving every mirrored item on each pass
                // kept the app reloading (and writing to Reminders) in a loop.
                if Self.mirrorIsCurrent(reminder, title: record.title, notes: record.notes, isCompleted: record.isCompleted, dueDate: record.dueDate, dueHasTime: record.dueHasTime, calendar: targetCalendar) {
                    continue
                }
                if let targetCalendar {
                    reminder.calendar = targetCalendar
                }
                Self.apply(record, to: reminder)
                do {
                    try eventStore.save(reminder, commit: true)
                } catch {
                    report(error)
                }
            case .delete(let reminderID):
                mappings.removeAll { $0.appID == action.appID }
                guard let reminder = eventStore.calendarItem(withIdentifier: reminderID) as? EKReminder else { continue }
                do {
                    try eventStore.remove(reminder, commit: true)
                } catch {
                    report(error)
                }
            }
        }
        Self.saveMirrorMappings(mappings)
    }

    // MARK: - Optional one-way app -> Reminders mirror (custom lists)

    private static let customListMirrorMappingsKey = "customListMirrorMappingsV1"

    /// Same idea as `reconcileRemindersMirror()`, for custom lists — a
    /// separate pass (rather than folding into that one) since custom
    /// lists have no `ReminderBucket` to key off of; see
    /// `HouseholdCustomListMirrorPlanner`/`CustomListMirrorMapping`.
    private func reconcileCustomListRemindersMirror() async {
        guard settings.remindersSyncEnabled else { return }
        guard AccessMapping.reminders(authorization) == .granted else { return }
        let enabledListIDs = Set(
            household.freshCustomListDefinitions.compactMap { settings.customMirrorListID(for: $0.id) != nil ? $0.id : nil }
        )
        guard !enabledListIDs.isEmpty else { return }

        let items = household.freshCustomListItems
        var mappings = Self.loadCustomListMirrorMappings()
        let actions = HouseholdCustomListMirrorPlanner.plan(items: items, mappings: mappings, enabledListIDs: enabledListIDs)
        guard !actions.isEmpty else { return }

        let itemsByID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for action in actions {
            switch action.kind {
            case .create:
                guard let item = itemsByID[action.appID],
                      let listID = settings.customMirrorListID(for: action.listID),
                      let calendar = eventStore.calendar(withIdentifier: listID) else { continue }
                let reminder = EKReminder(eventStore: eventStore)
                reminder.calendar = calendar
                Self.apply(item, to: reminder)
                do {
                    try eventStore.save(reminder, commit: true)
                    mappings.append(CustomListMirrorMapping(appID: item.id, listID: item.listID, reminderID: reminder.calendarItemIdentifier))
                } catch {
                    report(error)
                }
            case .sync(let reminderID):
                guard let item = itemsByID[action.appID] else { continue }
                guard let reminder = eventStore.calendarItem(withIdentifier: reminderID) as? EKReminder else {
                    mappings.removeAll { $0.appID == action.appID }
                    continue
                }
                let targetCalendar = settings.customMirrorListID(for: action.listID).flatMap { eventStore.calendar(withIdentifier: $0) }
                // Skip reminders that already match: every save fires
                // EKEventStoreChanged, which triggers another reload and
                // reconcile, so re-saving every mirrored item on each pass
                // kept the app reloading (and writing to Reminders) in a loop.
                if Self.mirrorIsCurrent(reminder, title: item.title, notes: item.notes, isCompleted: item.isCompleted, dueDate: item.dueDate, dueHasTime: item.dueHasTime, calendar: targetCalendar) {
                    continue
                }
                if let targetCalendar {
                    reminder.calendar = targetCalendar
                }
                Self.apply(item, to: reminder)
                do {
                    try eventStore.save(reminder, commit: true)
                } catch {
                    report(error)
                }
            case .delete(let reminderID):
                mappings.removeAll { $0.appID == action.appID }
                guard let reminder = eventStore.calendarItem(withIdentifier: reminderID) as? EKReminder else { continue }
                do {
                    try eventStore.remove(reminder, commit: true)
                } catch {
                    report(error)
                }
            }
        }
        Self.saveCustomListMirrorMappings(mappings)
    }

    private static func apply(_ item: HouseholdCustomListItem, to reminder: EKReminder) {
        reminder.title = item.title
        reminder.notes = item.notes.nilIfBlank
        reminder.isCompleted = item.isCompleted
        if let due = item.dueDate {
            reminder.dueDateComponents = components(for: due, hasTime: item.dueHasTime)
        } else {
            reminder.dueDateComponents = nil
        }
    }

    private static func loadCustomListMirrorMappings() -> [CustomListMirrorMapping] {
        guard let data = UserDefaults.standard.data(forKey: customListMirrorMappingsKey) else { return [] }
        return (try? JSONDecoder().decode([CustomListMirrorMapping].self, from: data)) ?? []
    }

    private static func saveCustomListMirrorMappings(_ mappings: [CustomListMirrorMapping]) {
        guard let data = try? JSONEncoder().encode(mappings) else { return }
        UserDefaults.standard.set(data, forKey: customListMirrorMappingsKey)
    }

    private static func apply(_ record: HouseholdListRecord, to reminder: EKReminder) {
        reminder.title = record.title
        reminder.notes = record.notes.nilIfBlank
        reminder.isCompleted = record.isCompleted
        if let due = record.dueDate {
            reminder.dueDateComponents = components(for: due, hasTime: record.dueHasTime)
        } else {
            reminder.dueDateComponents = nil
        }
    }

    /// Whether `reminder` already reflects the app's copy (list, title,
    /// notes, done state, due date), so the mirror can skip re-saving it.
    private static func mirrorIsCurrent(
        _ reminder: EKReminder,
        title: String,
        notes: String,
        isCompleted: Bool,
        dueDate: Date?,
        dueHasTime: Bool,
        calendar: EKCalendar?
    ) -> Bool {
        if let calendar, reminder.calendar?.calendarIdentifier != calendar.calendarIdentifier {
            return false
        }
        guard reminder.title == title,
              (reminder.notes ?? "").nilIfBlank == notes.nilIfBlank,
              reminder.isCompleted == isCompleted else {
            return false
        }
        let expected = dueDate.map { components(for: $0, hasTime: dueHasTime) }
        switch (expected, reminder.dueDateComponents) {
        case (nil, nil):
            return true
        case let (want?, have?):
            return want.year == have.year && want.month == have.month && want.day == have.day
                && want.hour == have.hour && want.minute == have.minute
        default:
            return false
        }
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

    private static func loadMirrorMappings() -> [RemindersMirrorMapping] {
        guard let data = UserDefaults.standard.data(forKey: remindersMirrorMappingsKey) else { return [] }
        return (try? JSONDecoder().decode([RemindersMirrorMapping].self, from: data)) ?? []
    }

    private static func saveMirrorMappings(_ mappings: [RemindersMirrorMapping]) {
        guard let data = try? JSONEncoder().encode(mappings) else { return }
        UserDefaults.standard.set(data, forKey: remindersMirrorMappingsKey)
    }

    private func changePantry(_ transform: ([PantryStock]) -> [PantryStock]) async throws -> PantryChangeResult {
        let before = Self.stocks(from: household.freshItems.filter { $0.bucket == .pantry })
        let after = transform(before)
        let result = await applyPantryStockChange(from: before, to: after)
        await refresh()
        return result
    }

    /// Checking off a grocery, including on the other phone, stocks the
    /// pantry once. The first reload records groceries that were already
    /// complete so old history is not imported.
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
        let before = Self.stocks(from: household.freshItems.filter { $0.bucket == .pantry })
        var next = before
        for item in pending {
            let incoming = PantryStock(id: "", name: item.title, quantity: nil, unit: nil, category: AisleTag.aisle(in: item.notes))
            next = PantryMath.merge(next, incoming: incoming)
            stocked.insert(item.id)
        }
        _ = await applyPantryStockChange(from: before, to: next)
        var stillForced = forced
        for item in pending {
            stillForced.remove(item.id)
        }
        defaults.set(Array(stocked), forKey: PantryStockMemory.stocked)
        defaults.set(Array(stillForced), forKey: PantryStockMemory.forced)
        return true
    }

    private func rememberNeedsStock(_ id: String) {
        var ids = Set(UserDefaults.standard.stringArray(forKey: PantryStockMemory.forced) ?? [])
        ids.insert(id)
        UserDefaults.standard.set(Array(ids), forKey: PantryStockMemory.forced)
    }

    /// Feeds `GroceryPurchaseHistory` from any grocery completed outside this
    /// app's own checkbox — the other phone, syncing in through CloudKit —
    /// using the same "newly completed since last reload" detection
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

    private func applyPantryStockChange(from before: [PantryStock], to after: [PantryStock]) async -> PantryChangeResult {
        let beforeByID = Dictionary(before.compactMap { stock -> (String, PantryStock)? in
            guard !stock.id.isEmpty else { return nil }
            return (stock.id, stock)
        }, uniquingKeysWith: { first, _ in first })
        let afterIDs = Set(after.compactMap { stock -> String? in
            stock.id.isEmpty ? nil : stock.id
        })

        var removedIDs: [String] = []
        var toSave: [HouseholdListRecord] = []
        var removed = 0
        var updated = 0
        var added = 0

        for stock in before where !stock.id.isEmpty && afterIDs.contains(stock.id) == false {
            removedIDs.append(stock.id)
            removed += 1
        }
        for stock in after {
            if stock.id.isEmpty || beforeByID[stock.id] == nil {
                toSave.append(HouseholdListRecord(
                    bucket: .pantry,
                    title: stock.name,
                    notes: PantryTag.notes(quantity: stock.quantity, unit: stock.unit, category: stock.category, low: stock.isLow, body: "")
                ))
                added += 1
                continue
            }
            guard let previous = beforeByID[stock.id], previous != stock else { continue }
            guard var record = household.item(id: stock.id) else { continue }
            record.title = stock.name
            let body = PantryTag.body(in: record.notes)
            record.notes = PantryTag.notes(quantity: stock.quantity, unit: stock.unit, category: stock.category, low: stock.isLow, body: body)
            toSave.append(record)
            updated += 1
        }
        if removed == 0 && updated == 0 && added == 0 {
            return PantryChangeResult(removed: 0, updated: 0, added: 0)
        }
        if !removedIDs.isEmpty {
            await household.deleteAll(ids: removedIDs)
        }
        if !toSave.isEmpty {
            await household.saveAll(toSave)
        }
        return PantryChangeResult(removed: removed, updated: updated, added: added)
    }

    private static func stocks(from records: [HouseholdListRecord]) -> [PantryStock] {
        records.filter { !$0.isCompleted }.map { record in
            PantryStock(
                id: record.id,
                name: record.title,
                quantity: PantryTag.quantity(in: record.notes),
                unit: PantryTag.unit(in: record.notes),
                category: PantryTag.category(in: record.notes),
                isLow: PantryTag.isLow(in: record.notes)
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
        let hasTime = components.hour != nil
        // A date-only Reminders due date names a calendar day; read its
        // year/month/day directly so a time zone on the components (or a
        // different zone on this phone) can't move it to the day before or after.
        if !hasTime, let year = components.year, let month = components.month, let day = components.day,
           let noon = DateOnlyDue.inMemory(year: year, month: month, day: day) {
            return (noon, false)
        }
        guard let date = components.date else { return nil }
        return (date, hasTime)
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
}

#if DEBUG
extension ReminderStore {
    /// Merges in-memory `HouseholdListStore` writes made during a seeded UI
    /// test (`addGrocery`, `saveTodo`, `setCompleted`) into the demo arrays so
    /// UI smoke tests see items they add or complete without touching EventKit
    /// or CloudKit.
    private func applyDemoHouseholdMutations() {
        let fresh = household.freshItems
        guard !fresh.isEmpty else { return }
        let freshIDs = Set(fresh.map(\.id))
        func merged(_ current: [ReminderItem], bucket: ReminderBucket) -> [ReminderItem] {
            current.filter { !freshIDs.contains($0.id) }
                + fresh.filter { $0.bucket == bucket }.map(makeItem(from:))
        }
        groceryItems = merged(groceryItems, bucket: .groceries).sortedForShopping()
        houseItems = merged(houseItems, bucket: .house).sortedForTodos()
        taskItems = merged(taskItems, bucket: .tasks).sortedForTodos()
        milestoneItems = merged(milestoneItems, bucket: .milestones)
        pantryItems = merged(pantryItems, bucket: .pantry)
        revision += 1
    }

    /// `DemoSeed`'s entry point: sets every published collection directly
    /// and marks authorization as granted, so Groceries/To-Dos/Milestones
    /// render the sample rows immediately instead of a "connect Reminders"
    /// empty state or permission wall. `prepare()`/`performReload()` are
    /// both guarded to no-op while `DemoSeed.isActive`, so a later refresh
    /// (pull-to-refresh, EventKit change notification, scene activation)
    /// never overwrites this with a real EventKit/CloudKit read.
    func applyDemoData(
        lists: [ReminderListInfo],
        groceryItems: [ReminderItem],
        houseItems: [ReminderItem],
        taskItems: [ReminderItem],
        milestoneItems: [ReminderItem],
        pantryItems: [ReminderItem] = []
    ) {
        authorization = .fullAccess
        self.lists = lists
        self.groceryItems = groceryItems
        self.houseItems = houseItems
        self.taskItems = taskItems
        self.milestoneItems = milestoneItems
        self.pantryItems = pantryItems
        isLoading = false
        hasLoaded = true
        revision += 1
    }
}
#endif
