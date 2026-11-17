import SwiftUI

/// New-list / rename-list sheet — a name field plus a small fixed set of SF
/// Symbols (`HouseholdCustomListIcon`), matching the "name + icon picker"
/// scope from Ben's request rather than a free-form symbol text field.
/// `editing` is nil when creating a list, or the list being renamed.
struct CustomListEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ReminderStore.self) private var reminders

    var editing: HouseholdListDefinition?

    @State private var name: String
    @State private var icon: String
    @State private var errorMessage: String?
    @State private var isSaving = false
    @FocusState private var nameFocused: Bool

    init(editing: HouseholdListDefinition?) {
        self.editing = editing
        _name = State(initialValue: editing?.name ?? "")
        _icon = State(initialValue: editing?.icon ?? HouseholdCustomListIcon.defaultSymbolName)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("List name", text: $name)
                        .focused($nameFocused)
                        .submitLabel(.done)
                        .accessibilityIdentifier("customlist.editor.name")
                } header: {
                    SageSectionHeader("Name")
                }
                Section {
                    iconGrid
                } header: {
                    SageSectionHeader("Icon")
                }
            }
            .hubCanvas()
            .navigationTitle(editing == nil ? "New List" : "Rename List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                        .accessibilityIdentifier("customlist.editor.save")
                }
            }
            .alert("Can’t save this list", isPresented: errorPresented) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .onAppear { nameFocused = true }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private var iconGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
            ForEach(HouseholdCustomListIcon.allCases, id: \.rawValue) { option in
                iconButton(option)
            }
        }
        .padding(.vertical, 6)
    }

    private func iconButton(_ option: HouseholdCustomListIcon) -> some View {
        let isSelected = icon == option.rawValue
        return Button {
            icon = option.rawValue
        } label: {
            Image(systemName: option.rawValue)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(isSelected ? Color.white : HubColor.sage)
                .frame(width: 44, height: 44)
                .background(isSelected ? HubColor.sage : HubColor.sage.opacity(0.14), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.rawValue)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var errorPresented: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private func save() {
        isSaving = true
        Task {
            do {
                if let editing {
                    try await reminders.renameCustomList(id: editing.id, to: name, icon: icon)
                } else {
                    try await reminders.createCustomList(name: name, icon: icon)
                }
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isSaving = false
            }
        }
    }
}

/// One custom list's checklist — title plus checked state only, no aisles,
/// assignees, due dates, or pantry fields, matching the scope of a
/// user-created list. Visual language mirrors Groceries' own list (inset
/// grouped rows, `CheckCircle`, a bottom add bar).
struct CustomListDetailView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(\.dismiss) private var dismiss
    @FocusState private var addFocused: Bool

    var list: HouseholdListDefinition

    @State private var newItem = ""
    @State private var renameTarget: HouseholdCustomListItem?
    @State private var renameText = ""
    @State private var showingEditList = false
    @State private var confirmDelete = false

    var body: some View {
        itemList
            .hubCanvas()
            .navigationTitle(currentDefinition.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showingEditList = true
                        } label: {
                            Label("Rename List", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            confirmDelete = true
                        } label: {
                            Label("Delete List", systemImage: "trash")
                        }
                    } label: {
                        SageToolbarIcon(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("List options")
                }
            }
            .sheet(isPresented: $showingEditList) {
                CustomListEditorSheet(editing: currentDefinition)
            }
            .alert("Rename item", isPresented: renamePresented) {
                TextField("Item", text: $renameText)
                Button("Save") { saveRename() }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog(
                "Delete “\(currentDefinition.name)”?",
                isPresented: $confirmDelete,
                titleVisibility: .visible
            ) {
                Button("Delete List", role: .destructive) { deleteList() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Its items will be removed from BrightDoor. This cannot be undone.")
            }
    }

    /// Looked up by id on every render, rather than the `list` this view was
    /// pushed with, so a rename from this device or the other one updates
    /// the nav title/editor while this screen is open.
    private var currentDefinition: HouseholdListDefinition {
        reminders.customLists.first { $0.id == list.id } ?? list
    }

    private var items: [HouseholdCustomListItem] {
        reminders.customListItems(for: list.id)
    }

    private var itemList: some View {
        List {
            if items.isEmpty {
                Section {
                    SageEmptyState(
                        systemImage: currentDefinition.icon,
                        title: "Nothing here yet",
                        caption: "Add an item below to get started.",
                        tint: HubColor.sage
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } else {
                Section {
                    ForEach(items) { item in
                        row(item)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .sageTabBarClearance()
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            addBar
        }
    }

    private func row(_ item: HouseholdCustomListItem) -> some View {
        HStack(alignment: .center, spacing: 12) {
            CheckCircle(
                isOn: item.isCompleted,
                accessibilityLabel: item.isCompleted ? "Mark \(item.title) not done" : "Mark \(item.title) done",
                tint: HubColor.sage
            ) {
                toggle(item)
            }
            Button {
                beginRename(item)
            } label: {
                Text(item.title)
                    .strikethrough(item.isCompleted, color: .secondary)
                    .foregroundStyle(item.isCompleted ? Color.secondary : Color.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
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
        }
        .contextMenu {
            Button("Rename", systemImage: "pencil") { beginRename(item) }
            Button("Delete", systemImage: "trash", role: .destructive) { remove(item) }
        }
    }

    private var addBar: some View {
        HStack(spacing: 12) {
            TextField("Add an item", text: $newItem)
                .textFieldStyle(.plain)
                .focused($addFocused)
                .submitLabel(.done)
                .onSubmit(addItem)
                .accessibilityIdentifier("customlist.addField")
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
                try await reminders.addCustomListItem(title: title, listID: list.id)
                newItem = ""
            } catch {
                reminders.report(error)
            }
        }
    }

    private func toggle(_ item: HouseholdCustomListItem) {
        Haptics.tap()
        Task {
            do { try await reminders.setCustomListItemCompleted(!item.isCompleted, id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func remove(_ item: HouseholdCustomListItem) {
        Task {
            do { try await reminders.deleteCustomListItem(id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func beginRename(_ item: HouseholdCustomListItem) {
        renameText = item.title
        renameTarget = item
    }

    private func saveRename() {
        guard let target = renameTarget else { return }
        let title = renameText
        Task {
            do { try await reminders.renameCustomListItem(target, to: title) }
            catch { reminders.report(error) }
        }
    }

    private func deleteList() {
        Task {
            do {
                try await reminders.deleteCustomList(id: list.id)
                dismiss()
            } catch {
                reminders.report(error)
            }
        }
    }
}
