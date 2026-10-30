import SwiftUI

struct TodosView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(HubSettings.self) private var settings
    @Environment(TaskNotificationScheduler.self) private var notifications

    @State private var listFilter: TodoFilter = .all
    @State private var assigneeFilter: AssigneeFilter = .all
    @State private var showOverdueOnly = false
    @State private var search = ""
    @State private var showingAdd = false
    @State private var editing: ReminderItem?
    @State private var infoMessage: String?

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("To-Dos")
                .navigationBarTitleDisplayMode(.large)
                .searchable(text: $search, prompt: "Search to-dos")
                .refreshable { await reminders.refresh() }
                .hubSettings()
                .infoAlert($infoMessage)
                .toolbar {
                    if reminders.access == .granted, reminders.resolvedHouse != nil || reminders.resolvedTasks != nil {
                        ToolbarItem(placement: .primaryAction) {
                            Button {
                                showingAdd = true
                            } label: {
                                Image(systemName: "plus")
                            }
                            .accessibilityLabel("Add to-do")
                        }
                    }
                }
                .sheet(isPresented: $showingAdd) {
                    TodoEditorSheet(draft: .create(bucket: defaultBucket))
                }
                .sheet(item: $editing) { item in
                    TodoEditorSheet(draft: TodoDraft(item: item))
                }
        }
        .onAppear {
            Task { await reminders.prepare() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch reminders.access {
        case .notDetermined:
            LoadingState(title: "Waiting for Reminders access")
                .overlay(alignment: .bottom) {
                    Button("Allow Reminders Access") {
                        Task { await reminders.prepare() }
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.bottom, 32)
                }
        case .granted:
            if !reminders.hasLoaded {
                LoadingState(title: "Loading to-dos")
            } else {
                VStack(spacing: 0) {
                    filterBar
                    if bothListsMissing && reminders.todos.isEmpty {
                        missingBoth
                    } else {
                        todoList
                    }
                }
            }
        case .denied:
            AccessPrompt(
                title: "Reminders Access Is Off",
                systemImage: "checklist",
                message: "Turn on Reminders access to read and update the house list and Tasks.",
                access: reminders.access,
                request: { Task { await reminders.prepare() } }
            )
        case .restricted:
            AccessPrompt(
                title: "Reminders Are Restricted",
                systemImage: "checklist",
                message: "This iPhone’s restrictions are blocking Reminders.",
                access: reminders.access,
                request: {}
            )
        case .writeOnly:
            AccessPrompt(
                title: "Full Reminders Access",
                systemImage: "checklist",
                message: "Write-only access can’t show your to-dos. Allow full access in Settings.",
                access: reminders.access,
                request: {}
            )
        }
    }

    private var filterBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(TodoFilter.allCases) { item in
                        FilterChip(
                            title: item.rawValue,
                            isSelected: listFilter == item,
                            badge: nil
                        ) {
                            listFilter = item
                        }
                        .accessibilityLabel(item == .house ? "Erdahl House to-dos" : item.rawValue)
                    }
                    FilterChip(
                        title: "Overdue",
                        isSelected: showOverdueOnly,
                        badge: reminders.overdueCount
                    ) {
                        showOverdueOnly.toggle()
                    }
                }
                .padding(.horizontal, 16)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AssigneeFilter.allCases) { item in
                        FilterChip(
                            title: item.rawValue,
                            isSelected: assigneeFilter == item,
                            badge: nil
                        ) {
                            assigneeFilter = item
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.vertical, 10)
        .background(HubColor.canvas)
    }

    private var missingBoth: some View {
        ContentUnavailableView {
            Label("No To-Do Lists", systemImage: "checklist")
        } description: {
            Text("Look for “\(settings.houseListName)” and “\(settings.tasksListName)”, or pick different lists in Settings. The house name uses a curly apostrophe.")
        } actions: {
            Button("Create House List") {
                provision(settings.houseListName) { settings.setHouseList(id: $0, name: $1) }
            }
            .buttonStyle(.borderedProminent)
            Button("Create Tasks List") {
                provision(settings.tasksListName) { settings.setTasksList(id: $0, name: $1) }
            }
        }
    }

    private var todoList: some View {
        List {
            if reminders.resolvedHouse == nil {
                missingBanner(
                    name: settings.houseListName,
                    create: { provision(settings.houseListName) { settings.setHouseList(id: $0, name: $1) } }
                )
            }
            if reminders.resolvedTasks == nil {
                missingBanner(
                    name: settings.tasksListName,
                    create: { provision(settings.tasksListName) { settings.setTasksList(id: $0, name: $1) } }
                )
            }

            if listFilter != .tasks, reminders.resolvedHouse != nil {
                ChoreSection(search: search, overdueOnly: showOverdueOnly)
            }

            if needsIdentity {
                Section {
                    HouseholdIdentityPrompt(
                        message: "Choose who uses this phone so Mine can match your to-dos."
                    ) { person in
                        Task {
                            await notifications.choosePerson(person, settings: settings, reminders: reminders)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } else if incomplete.isEmpty && completed.isEmpty && openChoreCount == 0 && reminders.resolvedHouse != nil && reminders.resolvedTasks != nil {
                ContentUnavailableView(
                    search.isEmpty ? emptyTitle : "No matches",
                    systemImage: "checklist",
                    description: Text(search.isEmpty ? emptyDetail : "Try a different search.")
                )
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            if !incomplete.isEmpty {
                Section {
                    ForEach(incomplete) { item in
                        row(item)
                    }
                } header: {
                    Text(incompleteHeader)
                }
            }

            if !completed.isEmpty, !showOverdueOnly {
                Section("Completed") {
                    ForEach(completed) { item in
                        row(item)
                    }
                }
            }
        }
        .hubCanvas()
        .scrollDismissesKeyboard(.interactively)
    }

    private func missingBanner(name: String, create: @escaping () -> Void) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("Can’t find “\(name)”.")
                    .font(.subheadline)
                Button("Create this list", action: create)
                    .font(.subheadline.weight(.semibold))
            }
            .padding(.vertical, 4)
        }
    }

    private func row(_ item: ReminderItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                toggle(item)
            } label: {
                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.isCompleted ? Color.accentColor : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .padding(.top, 2)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(item.isCompleted ? "Mark \(item.displayTitle) not done" : "Mark \(item.displayTitle) done")

            Button {
                editing = item
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.displayTitle)
                        .font(.body.weight(.semibold))
                        .strikethrough(item.isCompleted, color: .secondary)
                        .foregroundStyle(item.isCompleted ? Color.secondary : Color.primary)
                        .multilineTextAlignment(.leading)
                    if let notes = item.notesBody.nilIfBlank {
                        Text(notes)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    HStack(spacing: 8) {
                        if let assignee = item.assignee {
                            AssigneeChip(person: assignee)
                        }
                        if listFilter == .all {
                            listBadge(item)
                        }
                        if let due = item.dueDescription {
                            Text(due)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(dueColor(item))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button { toggle(item) } label: {
                Label(item.isCompleted ? "Not Done" : "Done", systemImage: "checkmark")
            }
            .tint(Color.accentColor)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { remove(item) } label: {
                Label("Delete", systemImage: "trash")
            }
        }
        .contextMenu {
            Button("Assign to Ben") { assign(item, to: .ben) }
            Button("Assign to Jordyn") { assign(item, to: .jordyn) }
            if item.assignee != nil {
                Button("Clear assignment") { assign(item, to: nil) }
            }
        }
    }

    private func listBadge(_ item: ReminderItem) -> some View {
        let honey = item.bucket == .tasks
        return Text(item.listName)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background((honey ? Color("HubHoney") : Color.accentColor).opacity(0.16), in: Capsule())
            .foregroundStyle(honey ? Color("HubHoney") : Color.accentColor)
    }

    private func dueColor(_ item: ReminderItem) -> Color {
        if item.isOverdue { return .red }
        if let due = item.dueDate, Calendar.current.isDateInToday(due) { return Color.accentColor }
        return .secondary
    }

    private var incompleteHeader: String {
        if showOverdueOnly { return "Overdue" }
        switch listFilter {
        case .all:
            return "Open"
        case .house:
            return reminders.resolvedHouse?.title ?? "Erdahl House"
        case .tasks:
            return reminders.resolvedTasks?.title ?? "Tasks"
        }
    }

    private var needsIdentity: Bool {
        assigneeFilter == .mine && settings.householdPerson == nil
    }

    private var emptyTitle: String {
        showOverdueOnly ? "Nothing overdue" : "Nothing to do"
    }

    private var emptyDetail: String {
        showOverdueOnly ? "Overdue to-dos will show up here." : "Add a to-do with the plus button."
    }

    private var bothListsMissing: Bool {
        reminders.resolvedHouse == nil && reminders.resolvedTasks == nil
    }

    private var filtered: [ReminderItem] {
        let base: [ReminderItem]
        switch listFilter {
        case .all:
            base = reminders.todos
        case .house:
            base = reminders.todos.filter { $0.bucket == .house }
        case .tasks:
            base = reminders.todos.filter { $0.bucket == .tasks }
        }
        let withoutChores = base.filter { ChoreTag.choreID(in: $0.notes) == nil }
        let assigned = withoutChores.filter { assigneeFilter.matches($0, identity: settings.householdPerson) }
        let overdue = showOverdueOnly ? assigned.filter(\.isOverdue) : assigned
        let sorted = overdue.sortedForTodos()
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return sorted }
        return sorted.filter {
            $0.displayTitle.localizedStandardContains(query)
                || $0.notes.localizedStandardContains(query)
                || $0.notesBody.localizedStandardContains(query)
                || $0.listName.localizedStandardContains(query)
                || $0.assignee?.rawValue.localizedStandardContains(query) == true
        }
    }

    private var incomplete: [ReminderItem] {
        filtered.filter { !$0.isCompleted }
    }

    private var completed: [ReminderItem] {
        filtered.filter(\.isCompleted)
    }

    private var openChoreCount: Int {
        guard listFilter != .tasks else { return 0 }
        return reminders.houseItems.filter { item in
            !item.isCompleted && ChoreTag.choreID(in: item.notes) != nil && item.choreFrequency != nil
        }.count
    }

    private var defaultBucket: ReminderBucket {
        switch listFilter {
        case .tasks: .tasks
        case .house: .house
        case .all: reminders.resolvedHouse != nil ? .house : .tasks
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
        Task {
            do { try await reminders.setCompleted(!item.isCompleted, id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func remove(_ item: ReminderItem) {
        Task {
            do { try await reminders.delete(id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func provision(_ name: String, assign: @escaping (String, String) -> Void) {
        do {
            let result = try reminders.provisionList(named: name)
            assign(result.id, result.name)
            infoMessage = result.info
            Task { await reminders.refresh() }
        } catch {
            reminders.report(error)
        }
    }
}

struct TodoEditorSheet: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(HubSettings.self) private var settings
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
                        Text("Ben").tag(HouseholdPerson?.some(.ben))
                        Text("Jordyn").tag(HouseholdPerson?.some(.jordyn))
                    }
                } footer: {
                    Text("Assignment is saved as a line in the notes, such as “Assigned: Ben”, so it syncs with the shared list. The title stays as you wrote it.")
                }

                Section {
                    Picker("List", selection: $draft.bucket) {
                        Text(reminders.resolvedHouse?.title ?? settings.houseListName).tag(ReminderBucket.house)
                        Text(reminders.resolvedTasks?.title ?? settings.tasksListName).tag(ReminderBucket.tasks)
                    }
                } footer: {
                    if !listReady {
                        Text("That list isn’t available to edit. Pick it in Settings, or choose the other list.")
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
                } footer: {
                    Text("A date without a time is due that day, and becomes overdue the next day. A time is overdue once it passes.")
                }

                if draft.id != nil {
                    Section {
                        Button("Delete To-Do", role: .destructive) {
                            confirmDelete = true
                        }
                    }
                }
            }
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
                Text("This removes it from the shared Reminders list.")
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
            reminders.resolvedHouse?.allowsModifications == true
        case .tasks:
            reminders.resolvedTasks?.allowsModifications == true
        case .groceries, .milestones:
            false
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
