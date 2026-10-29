import SwiftUI

struct GroceriesView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(HubSettings.self) private var settings
    @Environment(TaskNotificationScheduler.self) private var notifications

    @State private var newItem = ""
    @State private var search = ""
    @State private var assigneeFilter: AssigneeFilter = .all
    @State private var showingRecipe = false
    @State private var recipeMessage: String?
    @State private var renameTarget: ReminderItem?
    @State private var renameText = ""
    @State private var confirmClear = false
    @State private var infoMessage: String?

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Groceries")
                .navigationBarTitleDisplayMode(.large)
                .hubSettings()
                .infoAlert($infoMessage)
                .toolbar {
                    if canEdit {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                showingRecipe = true
                            } label: {
                                Image(systemName: "fork.knife")
                            }
                            .accessibilityLabel("Add from recipe")
                        }
                    }
                }
                .sheet(isPresented: $showingRecipe, onDismiss: {
                    if let recipeMessage {
                        infoMessage = recipeMessage
                        self.recipeMessage = nil
                    }
                }) {
                    RecipeImportSheet { result in
                        recipeMessage = result.message
                    }
                }
        }
        .onAppear {
            Task { await reminders.prepare() }
        }
        .alert("Rename item", isPresented: renamePresented) {
            TextField("Item", text: $renameText)
            Button("Save") { saveRename() }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Clear completed items?",
            isPresented: $confirmClear,
            titleVisibility: .visible
        ) {
            Button("Clear Completed", role: .destructive) {
                Task {
                    do { try await reminders.clearCompletedGroceries() }
                    catch { reminders.report(error) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes completed items from the shared Groceries list.")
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
                LoadingState(title: "Loading groceries")
            } else if reminders.resolvedGroceries == nil {
                missingList
            } else {
                groceryBrowser
            }
        case .denied:
            AccessPrompt(
                title: "Reminders Access Is Off",
                systemImage: "cart",
                message: "Turn on Reminders access so Erdahl Family Hub can read and update the shared Groceries list.",
                access: reminders.access,
                request: { Task { await reminders.prepare() } }
            )
        case .restricted:
            AccessPrompt(
                title: "Reminders Are Restricted",
                systemImage: "cart",
                message: "This iPhone’s restrictions are blocking Reminders.",
                access: reminders.access,
                request: {}
            )
        case .writeOnly:
            AccessPrompt(
                title: "Full Reminders Access",
                systemImage: "cart",
                message: "Write-only access can’t show the grocery list. Allow full access in Settings.",
                access: reminders.access,
                request: {}
            )
        }
    }

    private var missingList: some View {
        ContentUnavailableView {
            Label("No Groceries List", systemImage: "cart")
        } description: {
            Text("There’s no Reminders list named “\(settings.groceriesListName)”. Pick the right list with the gear button, or create one here. Share it from the Reminders app so your wife sees it too.")
        } actions: {
            Button("Create “\(settings.groceriesListName)”") {
                provision(settings.groceriesListName) { id, name in
                    settings.setGroceriesList(id: id, name: name)
                }
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var groceryBrowser: some View {
        VStack(spacing: 0) {
            assigneeFilterBar
            groceryList
        }
            .searchable(text: $search, prompt: "Search groceries")
            .refreshable { await reminders.refresh() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if canEdit {
                    addBar
                }
            }
    }

    private var groceryList: some View {
        List {
            if reminders.resolvedGroceries?.allowsModifications == false {
                Section {
                    Text("This list is read-only, so items can’t be changed here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if needsIdentity {
                Section {
                    HouseholdIdentityPrompt(
                        message: "Choose who uses this phone so Mine can match your groceries."
                    ) { person in
                        Task {
                            await notifications.choosePerson(person, settings: settings, reminders: reminders)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } else if incomplete.isEmpty && completed.isEmpty {
                ContentUnavailableView {
                    Label(search.isEmpty ? "Nothing on the list" : "No matches", systemImage: "cart")
                } description: {
                    Text(search.isEmpty
                         ? "Add the first item below. It is saved to the shared Groceries list."
                         : "Try a different search.")
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else if settings.groceriesGroupedByAisle {
                ForEach(aisleGroups) { group in
                    Section {
                        ForEach(group.items) { item in
                            row(item, showsAisle: false)
                        }
                    } header: {
                        Text("\(group.aisle.title) · \(group.items.count)")
                    } footer: {
                        if group.id == aisleGroups.last?.id && completed.isEmpty {
                            syncFooter
                        }
                    }
                }
                if !completed.isEmpty {
                    Section {
                        ForEach(completed) { item in
                            row(item, showsAisle: false)
                        }
                    } header: {
                        HStack {
                            Text("Completed")
                            Spacer()
                            Button("Clear") { confirmClear = true }
                                .font(.subheadline.weight(.semibold))
                                .disabled(!canEdit)
                        }
                    } footer: {
                        syncFooter
                    }
                }
            } else {
                if !incomplete.isEmpty {
                    Section {
                        ForEach(incomplete) { item in
                            row(item, showsAisle: true)
                        }
                    } header: {
                        Text("\(incomplete.count) to buy")
                    } footer: {
                        if completed.isEmpty { syncFooter }
                    }
                }
                if !completed.isEmpty {
                    Section {
                        ForEach(completed) { item in
                            row(item, showsAisle: true)
                        }
                    } header: {
                        HStack {
                            Text("Completed")
                            Spacer()
                            Button("Clear") { confirmClear = true }
                                .font(.subheadline.weight(.semibold))
                                .disabled(!canEdit)
                        }
                    } footer: {
                        syncFooter
                    }
                }
            }
        }
        .hubCanvas()
        .scrollDismissesKeyboard(.interactively)
    }

    private func row(_ item: ReminderItem, showsAisle: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                toggle(item)
            } label: {
                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(item.isCompleted ? Color.accentColor : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(item.isCompleted ? "Mark \(item.displayTitle) not done" : "Mark \(item.displayTitle) done")

            Button {
                beginRename(item)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.displayTitle)
                        .strikethrough(item.isCompleted, color: .secondary)
                        .foregroundStyle(item.isCompleted ? Color.secondary : Color.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .multilineTextAlignment(.leading)
                    if let notes = item.notesBody.nilIfBlank {
                        Text(notes)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    if showsAisle || item.assignee != nil {
                        HStack(spacing: 6) {
                            if showsAisle {
                                Text(item.aisle.title)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            if let assignee = item.assignee {
                                AssigneeChip(person: assignee)
                            }
                        }
                    }
                }
            }
            .buttonStyle(.plain)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                toggle(item)
            } label: {
                Label(item.isCompleted ? "Not Done" : "Done", systemImage: "checkmark")
            }
            .tint(Color.accentColor)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                remove(item)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
        .contextMenu {
            Button("Rename", systemImage: "pencil") { beginRename(item) }
            Button("Assign to Ben") { assign(item, to: .ben) }
            Button("Assign to Jordyn") { assign(item, to: .jordyn) }
            if item.assignee != nil {
                Button("Clear assignment") { assign(item, to: nil) }
            }
            Button("Aisle: Automatic") { setAisle(item, to: nil) }
            ForEach(GroceryAisle.allCases) { aisle in
                Button("Aisle: \(aisle.title)") { setAisle(item, to: aisle) }
            }
            Button("Delete", systemImage: "trash", role: .destructive) { remove(item) }
        }
    }

    private var assigneeFilterBar: some View {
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
                FilterChip(
                    title: "Aisles",
                    isSelected: settings.groceriesGroupedByAisle,
                    badge: nil
                ) {
                    settings.setGroceriesGroupedByAisle(!settings.groceriesGroupedByAisle)
                }
                .accessibilityLabel("Group by aisle")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(HubColor.canvas)
    }

    private var addBar: some View {
        HStack(spacing: 12) {
            TextField("Add an item", text: $newItem)
                .textFieldStyle(.plain)
                .submitLabel(.done)
                .onSubmit(addItem)
            Button(action: addItem) {
                Image(systemName: "plus.circle.fill")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
            }
            .disabled(newItem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Add item")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    private var syncFooter: Text {
        let list = reminders.resolvedGroceries
        let name = list?.title ?? settings.groceriesListName
        let source = list?.source ?? "Reminders"
        return Text("Saved to “\(name)” in \(source). Checking an item updates the shared list. Aisles are a guess from the name unless the notes contain a line such as “Aisle: Produce”, which syncs.")
    }

    private var canEdit: Bool {
        reminders.resolvedGroceries?.allowsModifications == true
    }

    private var incomplete: [ReminderItem] {
        filtered.filter { !$0.isCompleted }
    }

    private var completed: [ReminderItem] {
        filtered.filter(\.isCompleted)
    }

    private var needsIdentity: Bool {
        assigneeFilter == .mine && settings.householdPerson == nil
    }

    private var filtered: [ReminderItem] {
        let items = reminders.groceryItems
            .sortedForShopping()
            .filter { assigneeFilter.matches($0, identity: settings.householdPerson) }
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return items }
        return items.filter {
            $0.displayTitle.localizedStandardContains(query)
                || $0.notesBody.localizedStandardContains(query)
                || $0.aisle.title.localizedStandardContains(query)
                || $0.assignee?.rawValue.localizedStandardContains(query) == true
        }
    }

    private func assign(_ item: ReminderItem, to person: HouseholdPerson?) {
        guard canEdit else { return }
        Task {
            do { try await reminders.setAssignee(person, id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func setAisle(_ item: ReminderItem, to aisle: GroceryAisle?) {
        guard canEdit else { return }
        Task {
            do { try await reminders.setAisle(aisle, id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private var aisleGroups: [AisleGroup] {
        let grouped = Dictionary(grouping: incomplete, by: \.aisle)
        return GroceryAisle.allCases.compactMap { aisle in
            guard let items = grouped[aisle], !items.isEmpty else { return nil }
            return AisleGroup(aisle: aisle, items: items)
        }
    }

    private var renamePresented: Binding<Bool> {
        Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )
    }

    private func addItem() {
        let title = newItem
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Task {
            do {
                try await reminders.addGrocery(title: title)
                newItem = ""
            } catch {
                reminders.report(error)
            }
        }
    }

    private func toggle(_ item: ReminderItem) {
        guard canEdit else { return }
        Haptics.tap()
        Task {
            do { try await reminders.setCompleted(!item.isCompleted, id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func remove(_ item: ReminderItem) {
        guard canEdit else { return }
        Task {
            do { try await reminders.delete(id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func beginRename(_ item: ReminderItem) {
        guard canEdit else { return }
        renameText = item.title
        renameTarget = item
    }

    private func saveRename() {
        guard let target = renameTarget else { return }
        let title = renameText
        Task {
            do { try await reminders.rename(target, to: title) }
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

private struct AisleGroup: Identifiable {
    var aisle: GroceryAisle
    var items: [ReminderItem]
    var id: String { aisle.id }
}
