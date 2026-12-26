import SwiftUI

struct TodosView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.hubIPadWide) private var iPadWide
    @Environment(ReminderStore.self) private var reminders
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var listFilter: TodoListSelection = .all
    @State private var assigneeFilter: AssigneeFilter = .all
    @State private var search = ""
    @State private var newTitle = ""
    @State private var showCompleted = false
    @State private var editing: ReminderItem?
    @State private var choreEditor: ChoreDraft?
    @State private var showingNewChore = false
    @State private var showingChoreStars = false
    @State private var showsChores = false
    @State private var infoMessage: String?
    @State private var statusFilter: TodoStatusFilter?
    @State private var pendingUndo: QuickLogUndo?
    @State private var showingNewList = false
    @State private var renameTarget: TodoListTarget?
    @State private var deleteTarget: TodoListTarget?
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
                    VStack(spacing: 0) {
                        TodosPanePicker(showsChores: $showsChores, choresOpenCount: choresOpenCount)
                        if !showsChores {
                            TodosFilterBar(listFilter: $listFilter, assigneeFilter: $assigneeFilter)
                        }
                    }
                    .hubReadableWidth()
                    .sagePinnedBar()
                }
                .sageScreenTitleToolbar(title: showsChores ? "Chores" : "To-Dos")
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
                    CustomListEditorSheet(target: .new)
                }
                .sheet(item: $renameTarget) { target in
                    renameSheet(for: target)
                }
                .confirmationDialog(
                    "Delete “\(deleteTargetName)”?",
                    isPresented: deleteTargetPresented,
                    titleVisibility: .visible
                ) {
                    Button("Delete List", role: .destructive) { performDelete() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(deleteTargetMessage)
                }
        }
        .onAppear {
            Task { await reminders.prepare() }
        }
        // Resets back to "All" if the list currently filtered to disappears
        // (its custom list is deleted, or House/Tasks is hidden) — otherwise
        // the filter bar would stay stuck showing a list that's no longer there.
        .onChange(of: visibleLists.map(\.selection)) { _, selections in
            if listFilter != .all && !selections.contains(listFilter) {
                listFilter = .all
            }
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
        Group {
            if showsChores {
                ChoresBoardView(search: search, choreEditor: $choreEditor)
            } else {
                todoList
            }
        }
            .background(HubBackground())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    if !showsChores, let pendingUndo {
                        SageUndoToast(undo: pendingUndo, onUndo: undoToggle)
                    }
                    if !showsChores, canAdd {
                        addField
                    }
                }
                .hubAnimation(Motion.standard, value: pendingUndo?.id, fadeWhenReduced: true)
                // Same centered column as the list above on iPad; no-op on iPhone.
                .hubReadableWidth()
            }
    }

    // MARK: - Status summary tiles

    private enum TodoStatusFilter: Equatable {
        case overdue, dueToday, upcoming
    }

    private var allOpenTodos: [ReminderItem] {
        reminders.todos.filter { !$0.isCompleted }
    }

    /// Open chores on the house list, used as the Chores chip badge.
    private var choresOpenCount: Int {
        reminders.houseItems.filter { item in
            !item.isCompleted && ChoreTag.choreID(in: item.notes) != nil
        }.count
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
                // Neutral, not mauve: mauve is reserved for care items.
                SageSummaryChip(
                    value: "\(upcomingItems.count)",
                    label: "Upcoming",
                    tint: HubColor.muted,
                    isSelected: statusFilter == .upcoming
                ) {
                    toggleStatusFilter(.upcoming)
                }
                if statusFilter != nil {
                    SageClearFilterChip { statusFilter = nil }
                }
            }
            .padding(.vertical, 4)
        }
        // Match `SageScreenHeader`'s 16pt inset, keep the last chip fully
        // visible at the end of a scroll, and stop a horizontal ScrollView
        // inside `List` from stretching into a tall empty gap.
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .fixedSize(horizontal: false, vertical: true)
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
        TodosSummaryLine.headline(overdue: reminders.overdueCount, dueToday: dueTodayItems.count)
    }

    /// Direction B compact single-line status summary for iPhone — drops the
    /// painted hills banner and repeated count pills while keeping the Bug 1
    /// fix ("3 due today · 3 upcoming · nothing overdue", never "All caught up"
    /// when items are due today or overdue).
    private var compactSummaryLine: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            let summary = TodosSummaryLine.parts(
                overdue: overdueItems.count,
                dueToday: dueTodayItems.count,
                upcoming: upcomingItems.count
            )
            HStack(spacing: 6) {
                HStack(spacing: 0) {
                    Text(summary.primary)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HubColor.ink)
                    if !summary.trailing.isEmpty {
                        Text(" · " + summary.trailing.joined(separator: " · "))
                            .font(.subheadline)
                            .foregroundStyle(HubColor.muted)
                    }
                }
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if statusFilter != nil {
                    SageClearFilterChip { statusFilter = nil }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 2)
            .accessibilityIdentifier("todos.summary")
        }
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
                SageAddButtonLabel()
            }
            .buttonStyle(.plain)
            .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Add to-do")
            .accessibilityIdentifier("todo-add-button")
        }
        .sageAddField()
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
        let completedItems = completed
        return List {
            if iPadWide {
                SageCompactHero(headline: todosSubtitle) {
                    if !allOpenTodos.isEmpty {
                        statusSummaryRow
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else {
                compactSummaryLine
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            if visibleLists.isEmpty {
                Section {
                    HubEmptyState(
                        systemImage: "checklist",
                        message: "No lists yet.",
                        actionTitle: "New list",
                        tint: HubColor.sectionTodos
                    ) {
                        showingNewList = true
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } else {
                ForEach(sections) { section in
                    Section {
                        if section.items.isEmpty {
                            Text("Nothing here yet")
                                .font(.subheadline)
                                .foregroundStyle(HubColor.textSecondary)
                                .padding(.leading, 10)
                                .frame(minHeight: 44)
                                .sageListRow()
                        } else {
                            ForEach(section.items) { item in
                                taskRow(item)
                            }
                        }
                    } header: {
                        sectionHeader(name: section.listName, icon: section.icon, count: section.items.count, target: section.target)
                    }
                }

                Section {
                    Button {
                        showingNewList = true
                    } label: {
                        Label("New list", systemImage: "plus.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.leading, 10)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(HubColor.sage)
                    .accessibilityIdentifier("customlists.new")
                    .sageListRow()
                }
            }

            if !completedItems.isEmpty {
                Section {
                    Button {
                        hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
                            showCompleted.toggle()
                        }
                    } label: {
                        HStack(spacing: 10) {
                            SageRowIcon(systemImage: "checkmark", tint: HubColor.sage, size: 26)
                            Text("Completed")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(HubColor.ink)
                            Spacer()
                            SageCountBadge(count: completedItems.count)
                            Image(systemName: showCompleted ? "chevron.up" : "chevron.down")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(HubColor.textTertiary)
                        }
                        .padding(.leading, 10)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(showCompleted ? "Expanded" : "Collapsed")
                    .accessibilityHint(showCompleted ? "Hides completed items" : "Shows completed items")
                    .sageListRow()
                    if showCompleted {
                        ForEach(completedItems) { item in
                            taskRow(item)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(14)
        .hubIPadListInsets()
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
        .hubAnimation(Motion.standard, value: incomplete.map(\.id), fadeWhenReduced: true)
    }

    /// Icon, list name, and open count, with Rename/Delete in a small
    /// round options button (it used to be a loose "…" glyph).
    private func sectionHeader(name: String, icon: String, count: Int, target: TodoListTarget) -> some View {
        SageListSectionHeader(systemImage: icon, title: name, count: count) {
            Menu {
                Button("Rename…", systemImage: "pencil") { renameTarget = target }
                Button("Delete List…", systemImage: "trash", role: .destructive) { deleteTarget = target }
            } label: {
                SageCircleIconLabel(systemImage: "ellipsis")
            }
            .accessibilityLabel("\(name) list options")
        }
    }

    @ViewBuilder
    private func renameSheet(for target: TodoListTarget) -> some View {
        switch target {
        case .house:
            CustomListEditorSheet(target: .builtIn(.house), currentName: reminders.houseMeta.name, currentIcon: reminders.houseMeta.icon)
        case .tasks:
            CustomListEditorSheet(target: .builtIn(.tasks), currentName: reminders.tasksMeta.name, currentIcon: reminders.tasksMeta.icon)
        case .custom(let definition):
            CustomListEditorSheet(target: .custom(definition), currentName: definition.name, currentIcon: definition.icon)
        }
    }

    private var deleteTargetPresented: Binding<Bool> {
        Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        )
    }

    private var deleteTargetName: String {
        guard let deleteTarget else { return "" }
        switch deleteTarget {
        case .house: return reminders.houseMeta.name
        case .tasks: return reminders.tasksMeta.name
        case .custom(let definition): return definition.name
        }
    }

    private var deleteTargetMessage: String {
        guard let deleteTarget else { return "" }
        switch deleteTarget {
        case .house, .tasks:
            return "Its to-dos will be removed from BrightDoor. Repeating chores stay, so the list stays until its chores are deleted too. This cannot be undone."
        case .custom:
            return "Its items will be removed from BrightDoor. This cannot be undone."
        }
    }

    private func performDelete() {
        guard let deleteTarget else { return }
        Task {
            do {
                switch deleteTarget {
                case .house:
                    try await reminders.hideBuiltInList(.house)
                case .tasks:
                    try await reminders.hideBuiltInList(.tasks)
                case .custom(let definition):
                    try await reminders.deleteCustomList(id: definition.id)
                }
            } catch {
                reminders.report(error)
            }
        }
    }

    private func taskRow(_ item: ReminderItem) -> some View {
        HStack(alignment: .center, spacing: 6) {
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
                        .foregroundStyle(item.isCompleted ? HubColor.textSecondary : HubColor.ink)
                        .multilineTextAlignment(.leading)
                    meta(item)
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sageSeparatorAligned()

            if let person = item.assignee {
                PersonMark(person: person)
            }
        }
        .sageListRow()
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                toggle(item)
            } label: {
                Label(item.isCompleted ? "Not Done" : "Done", systemImage: "checkmark")
            }
            .tint(HubColor.sage)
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
        .transition(Motion.listItem(reduceMotion))
    }

    @ViewBuilder
    private func meta(_ item: ReminderItem) -> some View {
        let chore = isChore(item)
        let showsListTag = listFilter == .all && item.customListID == nil && item.bucket == .tasks
        if chore || item.dueDescription != nil || showsListTag {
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
                if showsListTag {
                    Text(reminders.tasksMeta.name)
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
        let isUrgent = item.isOverdue || (item.dueDate.map { Calendar.current.isDateInToday($0) } == true)
        if isUrgent && !iPadWide {
            // Direction B: warm clay/amber text directly under the title, no pill box.
            Text(text)
                .font(.caption.weight(.semibold))
                .foregroundStyle(HubColor.amber.readableOnLight(scheme: colorScheme))
        } else if isUrgent {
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
        case .all:
            return "Add a to-do"
        case .bucket, .custom:
            return addTargetList.map { "Add to \($0.name)" } ?? "Add a to-do"
        }
    }

    private var houseWritable: Bool {
        reminders.resolvedHouse?.allowsModifications == true
    }

    /// Every list currently visible in the To-Dos tab, in display order:
    /// House, Tasks (unless hidden), then custom lists oldest-created first.
    private var visibleLists: [VisibleList] {
        visibleTodoLists(reminders)
    }

    /// `visibleLists`, narrowed to whichever one `listFilter` has selected
    /// — every one of them when it's `.all`.
    private var filteredVisibleLists: [VisibleList] {
        switch listFilter {
        case .all:
            return visibleLists
        case .bucket, .custom:
            return visibleLists.filter { $0.selection == listFilter }
        }
    }

    /// Where the bottom add field (and a quick-added chore starter) writes
    /// to: the selected list, or the first visible one when `listFilter`
    /// is `.all`.
    private var addTargetList: VisibleList? {
        switch listFilter {
        case .all:
            return visibleLists.first
        case .bucket, .custom:
            return visibleLists.first { $0.selection == listFilter }
        }
    }

    private var canAdd: Bool {
        addTargetList != nil
    }

    /// True once a search, status chip, or assignee filter actually narrows
    /// the list — empty *sections* only hide themselves while one of these
    /// is active; otherwise every visible list keeps showing with its own
    /// "Nothing here yet" row.
    private var isFilteringActive: Bool {
        !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || statusFilter != nil || assigneeFilter != .all
    }

    private var pool: [ReminderItem] {
        let base: [ReminderItem]
        switch listFilter {
        case .all:
            base = reminders.todos + reminders.customListReminderItems
        case .bucket(let bucket):
            base = reminders.todos.filter { $0.bucket == bucket }
        case .custom(let listID):
            base = reminders.customListReminderItems.filter { $0.customListID == listID }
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
        return filteredVisibleLists.compactMap { list in
            let items = ordered(grouped[list.id] ?? [])
            if items.isEmpty && isFilteringActive { return nil }
            return TodoSection(listID: list.id, listName: list.name, icon: list.icon, target: list.target, items: items)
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
        guard listFilter != .bucket(.tasks) else { return [] }
        guard search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let openTitles = reminders.houseItems.filter { item in
            !item.isCompleted && isChore(item)
        }.map { folded($0.displayTitle) }
        return ChoreStarter.examples.filter { starter in
            openTitles.contains(folded(starter.title)) == false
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
        guard !title.isEmpty, let target = addTargetList else { return }
        var draft: TodoDraft
        switch target.selection {
        case .bucket(let bucket):
            draft = TodoDraft.create(bucket: bucket)
        case .custom(let listID):
            draft = TodoDraft.create(customListID: listID)
        case .all:
            draft = TodoDraft.create(bucket: .house)
        }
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

/// All / House / Tasks / custom lists + Everyone/person filter, pinned under
/// the nav bar by `TodosView`'s own `safeAreaInset(edge: .top)` (TestFlight
/// 11501). List scope is a horizontally scrolling row of `FilterChip`s so
/// every list stays visible in the bar — the old segmented control became a
/// lone menu chip once there were more than two lists, which looked empty.
/// The person filter stays a compact `Menu` chip on the right so the two
/// controls fit on one line together.
struct TodosFilterBar: View {
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(ReminderStore.self) private var reminders
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hubIPadWide) private var iPadWide
    @Namespace private var listFilterNamespace
    @Binding var listFilter: TodoListSelection
    @Binding var assigneeFilter: AssigneeFilter

    // One horizontally scrolling row of same-height chips — All, each
    // list, then the person filter as a menu chip at the end — instead of
    // list pills plus a separate grey "Everyone" capsule (TestFlight 29901).
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                listChips
                personFilterMenu
            }
        }
        .contentMargins(.horizontal, iPadWide ? HubIPadMetrics.listPadding : 16, for: .scrollContent)
        .hubAnimation(Motion.standard, value: listFilter, fadeWhenReduced: true)
        // Keep the bar's height to the chips; a horizontal ScrollView can
        // otherwise stretch vertically inside the top safe-area inset.
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, 4)
    }

    private var lists: [VisibleList] {
        visibleTodoLists(reminders)
    }

    private var listChips: some View {
        HStack(spacing: 8) {
            FilterChip(title: "All", isSelected: listFilter == .all, highlightNamespace: listFilterNamespace) {
                hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
                    listFilter = .all
                }
            }
            ForEach(lists) { list in
                FilterChip(title: list.name, isSelected: listFilter == list.selection, highlightNamespace: listFilterNamespace) {
                    hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
                        listFilter = list.selection
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("todos.segment")
        .accessibilityLabel("List filter")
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
            SageMenuChipLabel(
                systemImage: assigneeFilter == .all ? "person.2" : "person.crop.circle",
                title: personFilterTitle,
                isActive: assigneeFilter != .all
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Person filter, \(personFilterTitle)")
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

/// One list currently shown in the To-Dos tab — House, Tasks, or a custom
/// list — with everything `TodosView`/`TodosFilterBar` need to render and
/// filter by it. Computed fresh from `ReminderStore` rather than cached, so
/// a rename/hide/delete on either device is reflected immediately.
private struct VisibleList: Identifiable {
    var id: String
    var name: String
    var icon: String
    var selection: TodoListSelection
    var target: TodoListTarget
}

/// What a list section's header "⋯" menu (Rename…/Delete List…) acts on.
private enum TodoListTarget: Identifiable {
    case house
    case tasks
    case custom(HouseholdListDefinition)

    var id: String {
        switch self {
        case .house: return "house"
        case .tasks: return "tasks"
        case .custom(let definition): return "custom:\(definition.id)"
        }
    }
}

/// House, Tasks (unless hidden), then every custom list oldest-created
/// first — shared by `TodosView`'s section list and `TodosFilterBar`'s list
/// picker so both always agree on what's currently visible.
@MainActor
private func visibleTodoLists(_ reminders: ReminderStore) -> [VisibleList] {
    var result: [VisibleList] = []
    if reminders.houseListVisible {
        result.append(VisibleList(id: ReminderBucket.house.appListID, name: reminders.houseMeta.name, icon: reminders.houseMeta.icon, selection: .bucket(.house), target: .house))
    }
    if reminders.tasksListVisible {
        result.append(VisibleList(id: ReminderBucket.tasks.appListID, name: reminders.tasksMeta.name, icon: reminders.tasksMeta.icon, selection: .bucket(.tasks), target: .tasks))
    }
    for list in HouseholdCustomListPlanner.orderedByCreation(reminders.customLists) {
        result.append(VisibleList(id: TodoListID.custom(list.id), name: list.name, icon: list.icon, selection: .custom(list.id), target: .custom(list)))
    }
    return result
}

private struct TodoSection: Identifiable {
    var listID: String
    var listName: String
    var icon: String
    var target: TodoListTarget
    var items: [ReminderItem]

    var id: String { listID }
}

/// Where the editor's "List" picker writes a save to — `TodoDraft` only has
/// `bucket`/`customListID`, not this three-way shape, so the picker's own
/// binding translates between them.
private enum TodoEditorListTarget: Hashable {
    case house
    case tasks
    case custom(String)
}

struct TodoEditorSheet: View {
    @Environment(ReminderStore.self) private var reminders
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
                    Picker("List", selection: listTargetSelection) {
                        Text(reminders.houseMeta.name).tag(TodoEditorListTarget.house)
                        Text(reminders.tasksMeta.name).tag(TodoEditorListTarget.tasks)
                        ForEach(reminders.customLists) { list in
                            Text(list.name).tag(TodoEditorListTarget.custom(list.id))
                        }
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

    private var listTargetSelection: Binding<TodoEditorListTarget> {
        Binding(
            get: {
                if let id = draft.customListID { return .custom(id) }
                return draft.bucket == .tasks ? .tasks : .house
            },
            set: { newValue in
                switch newValue {
                case .house:
                    draft.bucket = .house
                    draft.customListID = nil
                case .tasks:
                    draft.bucket = .tasks
                    draft.customListID = nil
                case .custom(let id):
                    draft.customListID = id
                }
            }
        )
    }

    private var listReady: Bool {
        if draft.customListID != nil { return true }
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
