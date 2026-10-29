import SwiftUI

struct ChoreSection: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(HubSettings.self) private var settings

    var search: String
    var overdueOnly: Bool

    @State private var editor: ChoreDraft?
    @State private var showingAdd = false

    var body: some View {
        Section {
            if visible.isEmpty && availableStarters.isEmpty {
                Text(overdueOnly ? "No overdue chores." : "No repeating chores yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(visible) { item in
                row(item)
            }
            ForEach(availableStarters) { starter in
                Button("Add \(starter.title)") {
                    add(starter)
                }
                .disabled(reminders.resolvedHouse?.allowsModifications != true)
            }
            Button {
                showingAdd = true
            } label: {
                Label("New chore", systemImage: "plus")
            }
            .disabled(reminders.resolvedHouse?.allowsModifications != true)
            Color.clear
                .frame(width: 0, height: 0)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .accessibilityHidden(true)
                .sheet(isPresented: $showingAdd) {
                    ChoreEditorSheet(draft: .create())
                }
                .sheet(item: $editor) { draft in
                    ChoreEditorSheet(draft: draft)
                }
        } header: {
            Text("Chores")
        } footer: {
            Text("A chore is a repeating reminder on \(reminders.resolvedHouse?.title ?? settings.houseListName), using the calendar’s repeat rule. Turn on alternate to swap Ben and Jordyn the next time it’s checked off. Wash bottles is daily. Laundry is Saturday. Crib sheets are Sunday. Trash night is Thursday at 7:00 PM. Edit any of those after you add them.")
        }
    }

    private var openChores: [ReminderItem] {
        reminders.houseItems.filter { item in
            !item.isCompleted && ChoreTag.choreID(in: item.notes) != nil && item.choreFrequency != nil
        }
    }

    private var visible: [ReminderItem] {
        let base = overdueOnly ? openChores.filter(\.isOverdue) : openChores
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matched: [ReminderItem]
        if query.isEmpty {
            matched = base
        } else {
            matched = base.filter { item in
                item.displayTitle.localizedStandardContains(query)
                    || item.assignee?.rawValue.localizedStandardContains(query) == true
                    || item.choreFrequency?.summary.localizedStandardContains(query) == true
            }
        }
        return matched.sorted { lhs, rhs in
            let left = lhs.dueDate ?? .distantFuture
            let right = rhs.dueDate ?? .distantFuture
            if left != right {
                return left < right
            }
            return lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle) == .orderedAscending
        }
    }

    private var availableStarters: [ChoreStarter] {
        guard !overdueOnly, search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return ChoreStarter.examples.filter { starter in
            let key = folded(starter.title)
            return !openChores.contains { folded($0.displayTitle) == key }
        }
    }

    private func row(_ item: ReminderItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                complete(item)
            } label: {
                Image(systemName: "circle")
                    .font(.title3)
                    .foregroundStyle(Color.secondary)
                    .padding(.top, 2)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Complete \(item.displayTitle)")
            .disabled(reminders.resolvedHouse?.allowsModifications != true)

            Button {
                editor = ChoreDraft(item: item)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.displayTitle)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 8) {
                        if let assignee = item.assignee {
                            AssigneeChip(person: assignee)
                        }
                        Text(detail(item))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(item.isOverdue ? Color.red : Color.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                complete(item)
            } label: {
                Label("Done", systemImage: "checkmark")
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
            Button("Edit", systemImage: "pencil") {
                editor = ChoreDraft(item: item)
            }
            Button("Assign to Ben") { assign(item, to: .ben) }
            Button("Assign to Jordyn") { assign(item, to: .jordyn) }
            if item.assignee != nil {
                Button("Clear assignment") { assign(item, to: nil) }
            }
            Button("Delete", systemImage: "trash", role: .destructive) { remove(item) }
        }
    }

    private func detail(_ item: ReminderItem) -> String {
        var parts: [String] = []
        if let frequency = item.choreFrequency {
            parts.append(frequency.summary)
        }
        if ChoreTag.alternates(in: item.notes) {
            parts.append("Alternates")
        }
        if let due = item.dueDescription {
            parts.append(due)
        }
        return parts.joined(separator: " · ")
    }

    private func complete(_ item: ReminderItem) {
        guard reminders.resolvedHouse?.allowsModifications == true else { return }
        Haptics.tap()
        Task {
            do {
                try await reminders.setCompleted(true, id: item.id)
            } catch {
                reminders.report(error)
            }
        }
    }

    private func assign(_ item: ReminderItem, to person: HouseholdPerson?) {
        Task {
            do {
                try await reminders.setAssignee(person, id: item.id)
            } catch {
                reminders.report(error)
            }
        }
    }

    private func remove(_ item: ReminderItem) {
        Task {
            do {
                try await reminders.delete(id: item.id)
            } catch {
                reminders.report(error)
            }
        }
    }

    private func add(_ starter: ChoreStarter) {
        Task {
            do {
                try await reminders.saveChore(starter.draft())
            } catch {
                reminders.report(error)
            }
        }
    }

    private func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}

struct ChoreEditorSheet: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(\.dismiss) private var dismiss

    @State private var draft: ChoreDraft
    @State private var confirmDelete = false
    @State private var localError: String?

    init(draft: ChoreDraft) {
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Chore", text: $draft.title)
                    Picker("Repeats", selection: $draft.weekly) {
                        Text("Daily").tag(false)
                        Text("Weekly").tag(true)
                    }
                    if draft.weekly {
                        Picker("Day", selection: $draft.weekday) {
                            ForEach(1...7, id: \.self) { weekday in
                                Text(ChoreSchedule.weekdayName(weekday)).tag(weekday)
                            }
                        }
                    }
                    Toggle("Include time", isOn: $draft.hasTime.animation())
                    DatePicker(
                        "Next due",
                        selection: $draft.start,
                        displayedComponents: draft.hasTime ? [.date, .hourAndMinute] : [.date]
                    )
                } footer: {
                    Text("This writes a real repeating reminder on the Erdahl House list. Checking it off keeps the completed one and creates the next occurrence.")
                }

                Section {
                    Picker("Assigned to", selection: $draft.assignee) {
                        Text("Nobody").tag(HouseholdPerson?.none)
                        Text("Ben").tag(HouseholdPerson?.some(.ben))
                        Text("Jordyn").tag(HouseholdPerson?.some(.jordyn))
                    }
                    Toggle("Alternate Ben and Jordyn", isOn: $draft.alternates)
                } footer: {
                    Text("Alternate assigns the next occurrence to the other person when this one is completed. If nobody is chosen, it starts with Ben. The assignment is the same notes line as other to-dos, so it syncs.")
                }

                if draft.reminderID != nil {
                    Section {
                        Button("Delete Chore", role: .destructive) {
                            confirmDelete = true
                        }
                    } footer: {
                        Text("Deletes the upcoming reminder. Completed turns stay in Reminders.")
                    }
                }
            }
            .navigationTitle(draft.reminderID == nil ? "New Chore" : "Edit Chore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("Delete this chore?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { delete() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The upcoming reminder is removed from the shared house list. Earlier completed turns stay.")
            }
            .alert("Couldn’t save", isPresented: errorPresented) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(localError ?? "")
            }
        }
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { localError != nil },
            set: { if !$0 { localError = nil } }
        )
    }

    private func save() {
        var saving = draft
        if saving.alternates && saving.assignee == nil {
            saving.assignee = .ben
        }
        Task {
            do {
                try await reminders.saveChore(saving)
                dismiss()
            } catch {
                localError = error.localizedDescription
            }
        }
    }

    private func delete() {
        guard let id = draft.reminderID else { return }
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
