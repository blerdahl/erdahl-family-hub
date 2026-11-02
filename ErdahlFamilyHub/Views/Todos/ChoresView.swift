import SwiftUI

struct ChoreEditorSheet: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(FamilyProfileStore.self) private var familyProfile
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
                }

                Section {
                    Picker("Assigned to", selection: $draft.assignee) {
                        Text("Nobody").tag(HouseholdPerson?.none)
                        ForEach(familyProfile.profile?.adults ?? []) { adult in
                            Text(adult.name).tag(HouseholdPerson?.some(HouseholdPerson(adultID: adult.id)))
                        }
                    }
                    Toggle("Alternate turns", isOn: $draft.alternates)
                } footer: {
                    if draft.alternates {
                        Text("The next check goes to the other person.")
                    }
                }

                if draft.reminderID != nil {
                    Section {
                        Button("Delete Chore", role: .destructive) {
                            confirmDelete = true
                        }
                    }
                }
            }
            .hubCanvas()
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
                Text("Removes the upcoming reminder.")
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
            saving.assignee = familyProfile.profile?.adults.first.map { HouseholdPerson(adultID: $0.id) }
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

#Preview("Chore") {
    ChoreEditorSheet(draft: .create())
        .hubPreview()
}
