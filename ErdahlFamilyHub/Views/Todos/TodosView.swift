import SwiftUI

struct TodosView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(ReminderStore.self) private var reminders
    @Environment(HubSettings.self) private var settings
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var listFilter: TodoFilter = .all
    @State private var assigneeFilter: AssigneeFilter = .all
    @State private var search = ""
    @State private var newTitle = ""
    @State private var showCompleted = false
    @State private var editing: ReminderItem?
    @State private var choreEditor: ChoreDraft?
    @State private var showingNewChore = false
    @State private var showingChoreStars = false
    @State private var infoMessage: String?
    @State private var statusFilter: TodoStatusFilter?
    @State private var pendingUndo: QuickLogUndo?
    @State private var showingNewList = false
    @State private var customListRenameTarget: HouseholdListDefinition?
    @State private var customListDeleteTarget: HouseholdListDefinition?
    @FocusState private var addFocused: Bool

    var body: some View {
        NavigationStack {
            content
                // Pinned here, outside `todoList`, so it never scrolls away
                // (TestFlight 11501) — List/House/Tasks used to live inside
                // the circular "⋯" menu and the person filter in a plain row
                // at the top of the list, so switching either while scrolled
                // down required scrolling back to the top first.
                .safeAreaInset(edge: .top, spacing: 0) {
                    TodosFilterBar(listFilter: $listFilter, assigneeFilter: $assigneeFilter)
                }
                .sageBrandToolbar(title: "To-Dos")
                .searchable(text: $search, prompt: "Search")
                .refreshable { await reminders.refresh() }
                .infoAlert($infoMessage)
                .toolbar {
                    ToolbarItem(id: "todos.chore", placement: .topBarTrailing) {
                        Menu {
                            choreMenu
                        } label: {
                            SageToolbarIcon(systemName: "repeat")
                        }
                        .accessibilityLabel("New chore")
                    }
                }
                // Applied last so its gear lands to the right of "New
                // chore" above — Settings is always the rightmost visible
                // item on every tab.
                .hubSettings()
                .sheet(item: $editing) { item in
                    TodoEditorSheet(draft: TodoDraft(item: item))
                }
                .sheet(item: $choreEditor) { draft in
                    ChoreEditorSheet(draft: draft)
                }
                .sheet(isPresented: $showingNewChore) {
                    ChoreEditorSheet(draft: .create())
                }
                .sheet(isPresented: $showingChoreStars) {
                    ChoreStarsView()
                }
                .sheet(isPresented: $showingNewList) {
                    CustomListEditorSheet(editing: nil)
                }
                .sheet(item: $customListRenameTarget) { target in
                    CustomListEditorSheet(editing: target)
                }
                .confirmationDialog(
                    "Delete “\(customListDeleteTarget?.name ?? "")”?",
                    isPresented: customListDeletePresented,
                    titleVisibility: .visible
                ) {
                    Button("Delete List", role: .destructive) { deleteCustomList() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Its items will be removed from BrightDoor. This cannot be undone.")
                }
        }
        .onAppear {
            Task { await reminders.prepare() }
        }
    }

    /// House/Tasks live in the app's own CloudKit-synced storage (see
    /// `HouseholdListStore`), so there's no Reminders permission wall or
    /// missing-list state to show — only a brief first load.
    @ViewBuilder
    private var content: some View {
        if !reminders.hasLoaded {
            LoadingState(title: "Loading to-dos")
        } else {
            browser
        }
    }

    /// `SageScreenHeader`, the Overdue/Due today/Upcoming tiles, and the
    /// filter row used to sit in a fixed `VStack` above `todoList`, leaving
    /// only a sliver of the screen for the actual list (TestFlight 8301).
    /// They're now the first rows of the list itself so they scroll away
    /// with everything else; the add field moves to a bottom
    /// `safeAreaInset` (the same pattern Groceries uses) so adding a to-do
    /// stays reachable no matter where the list is scrolled.
    private var browser: some View {
        todoList
            .background(HubBackground())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    if let pendingUndo {
                        SageUndoToast(undo: pendingUndo, onUndo: undoToggle)
                    }
                    if canAdd {
                        addField
                    }
                }
                .hubAnimation(.spring(response: 0.32, dampingFraction: 0.86), value: pendingUndo?.id)
            }
    }

    // MARK: - Status summary tiles

    private enum TodoStatusFilter: Equatable {
        case overdue, dueToday, upcoming
    }

    private var allOpenTodos: [ReminderItem] {
        reminders.todos.filter { !$0.isCompleted }
    }

    private var overdueItems: [ReminderItem] {
        allOpenTodos.filter(\.isOverdue)
    }

    private var dueTodayItems: [ReminderItem] {
        allOpenTodos.filter { item in
            guard !item.isOverdue, let due = item.dueDate else { return false }
            return Calendar.current.isDateInToday(due)
        }
    }

    private var upcomingItems: [ReminderItem] {
        allOpenTodos.filter { item in
            guard !item.isOverdue, let due = item.dueDate else { return false }
            return due > Date() && !Calendar.current.isDateInToday(due)
        }
    }

    /// One-line horizontally-scrolling stand-in (TestFlight 11501) for the
    /// Overdue/Due today/Upcoming tiles, which together used to leave only a
    /// sliver of the screen for the actual list. Counted from every open
    /// to-do regardless of `listFilter`/`assigneeFilter`/`search`/
    /// `statusFilter` itself, so tapping one chip (or typing a search) never
    /// changes what the other two chips say. Overdue is amber, not a big red
    /// block, per the color rule; done stays sage.
    /// Wrapped in a `TimelineView` (rather than a plain `HStack`) so the
    /// Overdue/Due today split keeps up with the midnight boundary — these
    /// counts read `Date()`/`Calendar.current` through `ReminderItem
    /// .isOverdue`, so without a periodic tick they'd only move the moment
    /// something else happened to redraw this row.
    private var statusSummaryRow: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            statusSummaryRowContent
        }
    }

    private var statusSummaryRowContent: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                SageSummaryChip(
                    value: "\(overdueItems.count)",
                    label: "Overdue",
                    tint: HubColor.amber,
                    isSelected: statusFilter == .overdue
                ) {
                    toggleStatusFilter(.overdue)
                }
                SageSummaryChip(
                    value: "\(dueTodayItems.count)",
                    label: "Due today",
                    tint: HubColor.sage,
                    isSelected: statusFilter == .dueToday
                ) {
                    toggleStatusFilter(.dueToday)
                }
                SageSummaryChip(
                    value: "\(upcomingItems.count)",
                    label: "Upcoming",
                    tint: HubColor.plum,
                    isSelected: statusFilter == .upcoming
                ) {
                    toggleStatusFilter(.upcoming)
                }
                if statusFilter != nil {
                    SageClearFilterChip { statusFilter = nil }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
        .accessibilityIdentifier("todos.summary")
    }

    private func toggleStatusFilter(_ filter: TodoStatusFilter) {
        statusFilter = (statusFilter == filter) ? nil : filter
    }

    private func applyStatusFilter(_ items: [ReminderItem]) -> [ReminderItem] {
        switch statusFilter {
        case nil:
            return items
        case .overdue:
            return items.filter(\.isOverdue)
        case .dueToday:
            return items.filter { item in
                guard !item.isOverdue, let due = item.dueDate else { return false }
                return Calendar.current.isDateInToday(due)
            }
        case .upcoming:
            return items.filter { item in
                guard !item.isOverdue, let due = item.dueDate else { return false }
                return due > Date() && !Calendar.current.isDateInToday(due)
            }
        }
    }

    private func beginUndo(message: String, revert: @escaping () async -> Void) {
        let undo = QuickLogUndo(message: message, revert: revert)
        pendingUndo = undo
        Task {
            try? await Task.sleep(for: .seconds(4))
            if pendingUndo?.id == undo.id {
                pendingUndo = nil
            }
        }
    }

    private func undoToggle() {
        guard let pendingUndo else { return }
        self.pendingUndo = nil
        Task { await pendingUndo.revert() }
    }

    /// Overdue count the floating tab bar's own badge already uses
    /// (`reminders.overdueCount`) — read here too for a one-line header
    /// status, now that the nav bar's large "To-Dos" title is gone.
    private var todosSubtitle: String {
        let overdue = reminders.overdueCount
        if overdue == 0 { return "All caught up" }
        return overdue == 1 ? "1 overdue" : "\(overdue) overdue"
    }

    private var addField: some View {
        HStack(spacing: 12) {
            TextField(addPrompt, text: $newTitle)
                .textFieldStyle(.plain)
                .focused($addFocused)
                .submitLabel(.done)
                .onSubmit(addQuick)
                .accessibilityIdentifier("todo-add-field")
                .coachAnchor("todos.addField")
            Button(action: addQuick) {
                Image(systemName: "plus.circle.fill")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(HubColor.sectionTodos)
            }
            .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Add to-do")
            .accessibilityIdentifier("todo-add-button")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    /// "New chore" + starter suggestions — the only entries the old "⋯"
    /// menu keeps; List/Unassigned filtering moved to the pinned
    /// `TodosFilterBar` (TestFlight 11501).
    @ViewBuilder
    private var choreMenu: some View {
        Button("New chore", systemImage: "repeat") {
            showingNewChore = true
        }
        .disabled(houseWritable == false)
        ForEach(availableStarters) { starter in
            Button(starter.title) {
                addStarter(starter)
            }
            .disabled(houseWritable == false)
        }
        Button("Chore stars", systemImage: "star.fill") {
            showingChoreStars = true
        }
    }

    private var todoList: some View {
        List {
            SageScreenHeader(todosSubtitle)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            if !allOpenTodos.isEmpty {
                statusSummaryRow
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            customListsSection

            if incomplete.isEmpty && completed.isEmpty {
                Section {
                    HubEmptyState(
                        systemImage: "checklist",
                        message: emptyMessage,
                        actionTitle: emptyActionTitle,
                        tint: HubColor.sectionTodos
                    ) {
                        addFocused = true
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }

            ForEach(sections) { section in
                Section {
                    ForEach(section.items) { item in
                        taskRow(item)
                    }
                } header: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(section.tint)
                            .frame(width: 8, height: 8)
                        Text(section.listName)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.secondary)
                    }
                    .textCase(nil)
                }
            }

            if !completed.isEmpty {
                Section {
                    Button {
                        hubWithAnimation(.spring(response: 0.32, dampingFraction: 0.86), reduceMotion: reduceMotion) {
                            showCompleted.toggle()
                        }
                    } label: {
                        HStack {
                            Text("Completed")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(completed.count)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Image(systemName: showCompleted ? "chevron.up" : "chevron.down")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(HubColor.textTertiary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(showCompleted ? "Expanded" : "Collapsed")
                    .accessibilityHint(showCompleted ? "Hides completed items" : "Shows completed items")
                    if showCompleted {
                        ForEach(completed) { item in
                            taskRow(item)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        // Replaces the old trailing `SageBottomSpacer` row: the floating
        // `SageTabBar`'s `safeAreaInset` (applied outside this view's own
        // `NavigationStack` in `RootTabView`) doesn't reliably reach this
        // `List`'s viewport, so a row could still render underneath the bar
        // on first paint, not just once scrolled to the end. Setting it
        // directly on the `List` guarantees the clearance regardless of
        // whether that ancestor inset propagates.
        .sageTabBarClearance()
        .hubCanvas()
        .hubReadableWidth()
        .scrollDismissesKeyboard(.interactively)
        .hubAnimation(.spring(response: 0.34, dampingFraction: 0.86), value: incomplete.map(\.id))
    }

    /// Ben and Jordyn's own lists on top of the five built-in buckets —
    /// Costco, Target, Packing, etc. (see `HouseholdListDefinition`). Always
    /// shown, even with zero lists, so "New list" stays discoverable rather
    /// than hidden behind an empty section that never renders.
    private var customListsSection: some View {
        Section {
            ForEach(reminders.customLists) { list in
                NavigationLink {
                    CustomListDetailView(list: list)
                } label: {
                    customListRow(list)
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        customListDeleteTarget = list
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    Button {
                        customListRenameTarget = list
                    } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                    .tint(HubColor.sage)
                }
                .contextMenu {
                    Button("Rename", systemImage: "pencil") { customListRenameTarget = list }
                    Button("Delete", systemImage: "trash", role: .destructive) { customListDeleteTarget = list }
                }
            }
            Button {
                showingNewList = true
            } label: {
                Label("New list", systemImage: "plus.circle.fill")
            }
            .foregroundStyle(HubColor.sage)
            .accessibilityIdentifier("customlists.new")
            if reminders.customLists.isEmpty {
                Text("Make your own list, like Costco, Packing or Projects.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            SageSectionHeader("Your lists")
        }
    }

    private func customListRow(_ list: HouseholdListDefinition) -> some View {
        HStack(spacing: 12) {
            Image(systemName: list.icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HubColor.sage)
                .frame(width: 30, height: 30)
                .background(HubColor.sage.opacity(0.16), in: Circle())
            Text(list.name)
                .foregroundStyle(.primary)
            Spacer()
            let count = reminders.openCustomListItemCount(listID: list.id)
            if count > 0 {
                Text("\(count)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var customListDeletePresented: Binding<Bool> {
        Binding(
            get: { customListDeleteTarget != nil },
            set: { if !$0 { customListDeleteTarget = nil } }
        )
    }

    private func deleteCustomList() {
        guard let target = customListDeleteTarget else { return }
        Task {
            do { try await reminders.deleteCustomList(id: target.id) }
            catch { reminders.report(error) }
        }
    }

    private func taskRow(_ item: ReminderItem) -> some View {
        HStack(alignment: .center, spacing: 12) {
            CheckCircle(
                isOn: item.isCompleted,
                accessibilityLabel: item.isCompleted ? "Mark \(item.displayTitle) not done" : "Mark \(item.displayTitle) done"
            ) {
                toggle(item)
            }

            Button {
                open(item)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.displayTitle)
                        .font(.body.weight(.semibold))
                        .strikethrough(item.isCompleted, color: .secondary)
                        .foregroundStyle(item.isCompleted ? Color.secondary : Color.primary)
                        .multilineTextAlignment(.leading)
                    meta(item)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            if let person = item.assignee {
                PersonMark(person: person)
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                toggle(item)
            } label: {
                Label(item.isCompleted ? "Not Done" : "Done", systemImage: "checkmark")
            }
            .tint(HubColor.sectionTodos)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                remove(item)
            } label: {
                Label("Delete", systemImage: "trash")
            }
            Button {
                open(item)
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            .tint(Color("HubHoney"))
        }
        .contextMenu {
            Button("Edit", systemImage: "pencil") { open(item) }
            ForEach(familyProfile.profile?.adults ?? []) { adult in
                Button("Assign to \(adult.name)") {
                    assign(item, to: HouseholdPerson(adultID: adult.id))
                }
            }
            if item.assignee != nil {
                Button("Clear assignment") { assign(item, to: nil) }
            }
            Button("Delete", systemImage: "trash", role: .destructive) { remove(item) }
        }
    }

    @ViewBuilder
    private func meta(_ item: ReminderItem) -> some View {
        let chore = isChore(item)
        if chore || item.dueDescription != nil || (listFilter == .all && item.bucket == .tasks) {
            HStack(spacing: 6) {
                if chore {
                    Image(systemName: "repeat")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Repeats")
                    if let summary = item.choreFrequency?.summary {
                        Text(summary)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                if ChoreTag.alternates(in: item.notes) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Alternates")
                }
                if let due = item.dueDescription {
                    dueChip(due, item: item)
                }
                if listFilter == .all && item.bucket == .tasks {
                    Text("Tasks")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color("HubHoney"))
                }
            }
        }
    }

    private func dueColor(_ item: ReminderItem) -> Color {
        // Amber for overdue ("needs attention"), sage for due today ("on
        // track") — was red/`sectionTodos` (ochre).
        if item.isOverdue { return HubColor.amber }
        if let due = item.dueDate, Calendar.current.isDateInToday(due) { return HubColor.sage }
        return .secondary
    }

    /// Small amber/sage pill for an overdue or due-today row, matching the
    /// mockup's row-level status chips — any other due description (e.g.
    /// "in 3 days") stays plain gray text so the list doesn't turn every
    /// row into a colorful chip, only the ones that need attention or are
    /// due now.
    @ViewBuilder
    private func dueChip(_ text: String, item: ReminderItem) -> some View {
        if item.isOverdue || (item.dueDate.map { Calendar.current.isDateInToday($0) } == true) {
            Text(text)
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(dueColor(item).opacity(0.16), in: Capsule())
                .foregroundStyle(dueColor(item).readableOnLight(scheme: colorScheme))
        } else {
            Text(text)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    private var addPrompt: String {
        switch listFilter {
        case .tasks:
            return "Add a task"
        case .house:
            return "Add a house to-do"
        case .all:
            return "Add a to-do"
        }
    }

    private var emptyMessage: String {
        if search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Nothing to do."
        }
        return "No matches."
    }

    private var emptyActionTitle: String? {
        if !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return nil
        }
        if canAdd {
            return "Add a to-do"
        }
        return nil
    }

    private var houseWritable: Bool {
        reminders.resolvedHouse?.allowsModifications == true
    }

    private var canAdd: Bool {
        let house = reminders.resolvedHouse?.allowsModifications == true
        let tasks = reminders.resolvedTasks?.allowsModifications == true
        switch listFilter {
        case .all:
            return house || tasks
        case .house:
            return house
        case .tasks:
            return tasks
        }
    }

    private var pool: [ReminderItem] {
        let base: [ReminderItem]
        switch listFilter {
        case .all:
            base = reminders.todos
        case .house:
            base = reminders.todos.filter { $0.bucket == .house }
        case .tasks:
            base = reminders.todos.filter { $0.bucket == .tasks }
        }
        let assigned = base.filter { assigneeFilter.matches($0) }
        return matchingSearch(assigned)
    }

    private var incomplete: [ReminderItem] {
        applyStatusFilter(pool.filter { !$0.isCompleted })
    }

    private var completed: [ReminderItem] {
        pool.filter { item in
            item.isCompleted && !isChore(item)
        }
    }

    private var sections: [TodoSection] {
        let grouped = Dictionary(grouping: incomplete, by: \.listID)
        let knownOrder = reminders.lists.map(\.id)
        let extraOrder = grouped.keys.filter { !knownOrder.contains($0) }.sorted()
        return (knownOrder + extraOrder).compactMap { listID in
            guard let rows = grouped[listID], !rows.isEmpty else { return nil }
            let info = reminders.lists.first { $0.id == listID }
            return TodoSection(
                listID: listID,
                listName: info?.title ?? rows[0].listName,
                tint: info?.tint ?? Color.secondary,
                items: ordered(rows)
            )
        }
    }

    private func ordered(_ items: [ReminderItem]) -> [ReminderItem] {
        items.sorted { lhs, rhs in
            if let left = lhs.dueDate, let right = rhs.dueDate, left != right {
                return left < right
            }
            if lhs.dueDate != nil && rhs.dueDate == nil {
                return true
            }
            if lhs.dueDate == nil && rhs.dueDate != nil {
                return false
            }
            let titleOrder = lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle)
            if titleOrder != .orderedSame {
                return titleOrder == .orderedAscending
            }
            return lhs.createdAt < rhs.createdAt
        }
    }

    private func matchingSearch(_ items: [ReminderItem]) -> [ReminderItem] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return items }
        return items.filter { item in
            if item.displayTitle.localizedStandardContains(query) { return true }
            if item.notesBody.localizedStandardContains(query) { return true }
            if item.listName.localizedStandardContains(query) { return true }
            if item.assignee?.rawValue.localizedStandardContains(query) == true { return true }
            if item.dueDescription?.localizedStandardContains(query) == true { return true }
            return false
        }
    }

    private var availableStarters: [ChoreStarter] {
        guard listFilter != .tasks else { return [] }
        guard search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let openTitles = reminders.houseItems.filter { item in
            !item.isCompleted && isChore(item)
        }.map { folded($0.displayTitle) }
        return ChoreStarter.examples.filter { starter in
            openTitles.contains(folded(starter.title)) == false
        }
    }

    private var defaultBucket: ReminderBucket {
        switch listFilter {
        case .tasks:
            return .tasks
        case .house:
            return .house
        case .all:
            if reminders.resolvedHouse?.allowsModifications == true {
                return .house
            }
            return .tasks
        }
    }

    private var quickAssignee: HouseholdPerson? {
        if case .person(let person) = assigneeFilter {
            return person
        }
        return nil
    }

    private func isChore(_ item: ReminderItem) -> Bool {
        ChoreTag.choreID(in: item.notes) != nil
    }

    private func open(_ item: ReminderItem) {
        if isChore(item) {
            choreEditor = ChoreDraft(item: item)
        } else {
            editing = item
        }
    }

    private func addQuick() {
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        var draft = TodoDraft.create(bucket: defaultBucket)
        draft.title = title
        draft.assignee = quickAssignee
        let typed = newTitle
        newTitle = ""
        Haptics.tap()
        Task {
            do {
                try await reminders.saveTodo(draft)
            } catch {
                newTitle = typed
                reminders.report(error)
            }
        }
    }

    private func addStarter(_ starter: ChoreStarter) {
        Task {
            do {
                try await reminders.saveChore(starter.draft())
            } catch {
                reminders.report(error)
            }
        }
    }

    private func assign(_ item: ReminderItem, to person: HouseholdPerson?) {
        Task {
            do { try await reminders.setAssignee(person, id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func toggle(_ item: ReminderItem) {
        Haptics.tap()
        let newValue = isChore(item) ? true : !item.isCompleted
        Task {
            do {
                try await reminders.setCompleted(newValue, id: item.id)
            } catch {
                reminders.report(error)
            }
        }
        // Undo (interaction #4), only for the completing direction — the
        // same tap/swipe on an already-completed item is already the
        // undo of an earlier check-off.
        guard newValue, !item.isCompleted else { return }
        beginUndo(message: "Checked off \(item.displayTitle)") {
            do { try await reminders.setCompleted(false, id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func remove(_ item: ReminderItem) {
        Task {
            do { try await reminders.delete(id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}

/// All/House/Tasks + Unassigned/person filter, pinned under the nav bar by
/// `TodosView`'s own `safeAreaInset(edge: .top)` (TestFlight 11501) — list
/// scope used to live inside the circular "⋯" menu and the person filter in
/// a full-width `HouseholdFilterBar` row, both of which scrolled away with
/// the list. At accessibility Dynamic Type sizes the segmented control
/// falls back to a `.menu`-styled picker, same pattern as
/// `GroceriesSegmentedBar`'s own accessibility-size fallback; the person
/// filter stays a single compact `Menu` chip at every size (rather than
/// `HouseholdFilterBar`'s full-width segmented row) so the two controls fit
/// on one line together.
struct TodosFilterBar: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Binding var listFilter: TodoFilter
    @Binding var assigneeFilter: AssigneeFilter

    var body: some View {
        HStack(spacing: 10) {
            listPicker
                .frame(maxWidth: .infinity)
            personFilterMenu
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .overlay(alignment: .bottom) { Divider() }
    }

    @ViewBuilder
    private var listPicker: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Picker("List", selection: $listFilter) {
                ForEach(TodoFilter.allCases) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("todos.segment")
        } else {
            Picker("List", selection: $listFilter) {
                ForEach(TodoFilter.allCases) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("todos.segment")
        }
    }

    private var adults: [FamilyAdultProfile] {
        familyProfile.profile?.adults ?? []
    }

    private var personFilterMenu: some View {
        Menu {
            Button {
                assigneeFilter = .all
            } label: {
                personMenuLabel("Everyone", selected: assigneeFilter == .all)
            }
            ForEach(adults) { adult in
                Button {
                    assigneeFilter = .person(HouseholdPerson(adultID: adult.id))
                } label: {
                    personMenuLabel(adult.name, selected: assigneeFilter == .person(HouseholdPerson(adultID: adult.id)))
                }
            }
            Button {
                assigneeFilter = .unassigned
            } label: {
                personMenuLabel("Unassigned", selected: assigneeFilter == .unassigned)
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "person.crop.circle")
                    .font(.caption.weight(.bold))
                Text(personFilterTitle)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(assigneeFilter == .all ? Color.secondary : HubColor.sectionTodos)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(assigneeFilter == .all ? Color(.tertiarySystemFill) : HubColor.sectionTodos.opacity(0.14), in: Capsule())
        }
        .fixedSize()
        .accessibilityIdentifier("todos.personFilter")
    }

    private var personFilterTitle: String {
        switch assigneeFilter {
        case .all: return "Everyone"
        case .unassigned: return "Unassigned"
        case .person(let person): return person.name(in: adults)
        }
    }

    @ViewBuilder
    private func personMenuLabel(_ title: String, selected: Bool) -> some View {
        if selected {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }
}

private struct TodoSection: Identifiable {
    var listID: String
    var listName: String
    var tint: Color
    var items: [ReminderItem]

    var id: String { listID }
}

struct TodoEditorSheet: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(HubSettings.self) private var settings
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dismiss) private var dismiss

    @State private var draft: TodoDraft
    @State private var confirmDelete = false
    @State private var localError: String?

    init(draft: TodoDraft) {
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $draft.title, axis: .vertical)
                        .lineLimit(1...4)
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                        .lineLimit(2...6)
                    Picker("Assigned to", selection: $draft.assignee) {
                        Text("Nobody").tag(HouseholdPerson?.none)
                        ForEach(familyProfile.profile?.adults ?? []) { adult in
                            Text(adult.name).tag(HouseholdPerson?.some(HouseholdPerson(adultID: adult.id)))
                        }
                    }
                } footer: {
                    Text("Saved as Assigned: in the notes.")
                }

                Section {
                    Picker("List", selection: $draft.bucket) {
                        Text(reminders.resolvedHouse?.title ?? settings.houseListName).tag(ReminderBucket.house)
                        Text(reminders.resolvedTasks?.title ?? settings.tasksListName).tag(ReminderBucket.tasks)
                    }
                } footer: {
                    if !listReady {
                        Text("That list can’t be edited.")
                    }
                }

                Section {
                    Toggle("Due date", isOn: $draft.hasDueDate.animation())
                    if draft.hasDueDate {
                        Toggle("Include time", isOn: $draft.dueHasTime.animation())
                        DatePicker(
                            "Due",
                            selection: $draft.dueDate,
                            displayedComponents: draft.dueHasTime ? [.date, .hourAndMinute] : [.date]
                        )
                    }
                }

                if draft.id != nil {
                    Section {
                        Button("Delete To-Do", role: .destructive) {
                            confirmDelete = true
                        }
                    }
                }
            }
            .hubCanvas()
            .navigationTitle(draft.id == nil ? "New To-Do" : "Edit To-Do")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !listReady)
                }
            }
            .confirmationDialog("Delete this to-do?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { delete() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Removes it from the shared list.")
            }
            .alert("Couldn’t save", isPresented: errorPresented) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(localError ?? "")
            }
        }
    }

    private var listReady: Bool {
        switch draft.bucket {
        case .house:
            return reminders.resolvedHouse?.allowsModifications == true
        case .tasks:
            return reminders.resolvedTasks?.allowsModifications == true
        case .groceries, .milestones, .pantry:
            return false
        }
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { localError != nil },
            set: { if !$0 { localError = nil } }
        )
    }

    private func save() {
        Task {
            do {
                try await reminders.saveTodo(draft)
                dismiss()
            } catch {
                localError = error.localizedDescription
            }
        }
    }

    private func delete() {
        guard let id = draft.id else { return }
        Task {
            do {
                try await reminders.delete(id: id)
                dismiss()
            } catch {
                localError = error.localizedDescription
            }
        }
    }
}

#Preview("To-Dos") {
    TodosView()
        .hubPreview()
}
