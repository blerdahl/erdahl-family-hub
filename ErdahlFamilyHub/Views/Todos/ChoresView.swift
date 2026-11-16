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

                Section {
                    Picker("Earns stars for", selection: $draft.kidID) {
                        Text("Nobody").tag(String?.none)
                        ForEach(familyProfile.profile?.kids ?? []) { kid in
                            Text(kid.name).tag(String?.some(kid.id))
                        }
                    }
                    if draft.kidID != nil {
                        Stepper(value: $draft.starValue, in: 1...10) {
                            HStack(spacing: 6) {
                                Image(systemName: "star.fill")
                                    .foregroundStyle(HubColor.amber)
                                Text("\(draft.starValue) star\(draft.starValue == 1 ? "" : "s")")
                            }
                        }
                    }
                } footer: {
                    if draft.kidID != nil {
                        Text("Checking this off earns the stars. Unchecking it takes them back.")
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

/// Who did a chore (`HouseholdPerson`, an adult) and who earns stars for it
/// (a kid's `FamilyKidProfile.id`) are separate, orthogonal pieces of a
/// chore — a parent can do the chore while a kid still earns the credit.
/// This screen is the quiet Sage summary of that credit: each kid's weekly
/// and all-time star total, with an optional reward goal and a way to
/// redeem it. Reachable from the "repeat" menu on the To-Dos tab.
struct ChoreStarsView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(ChoreStarsStore.self) private var choreStars
    @Environment(\.dismiss) private var dismiss

    private struct GoalEditTarget: Identifiable {
        var kidID: String
        var id: String { kidID }
    }

    @State private var editingGoal: GoalEditTarget?

    private var kids: [FamilyKidProfile] {
        familyProfile.profile?.kids ?? []
    }

    private var entries: [ChoreStarEntry] {
        ChoreStars.entries(from: reminders.houseItems)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if kids.isEmpty {
                        Text("Add a kid in Settings > Family to track chore stars.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(kids) { kid in
                            kidRow(kid)
                        }
                    }
                } footer: {
                    Text("Check a chore assigned to a kid in \"Earns stars for\" to give it a star. Unchecking it takes the star back.")
                }
            }
            .hubCanvas()
            .navigationTitle("Chore Stars")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $editingGoal) { target in
                if let kid = kids.first(where: { $0.id == target.kidID }) {
                    ChoreStarGoalEditorSheet(kidID: target.kidID, kidName: kid.name, goal: choreStars.goal(forKidID: target.kidID))
                }
            }
        }
    }

    private func kidRow(_ kid: FamilyKidProfile) -> some View {
        let goal = choreStars.goal(forKidID: kid.id)
        let week = ChoreStars.weekTotal(entries, kidID: kid.id)
        let allTime = ChoreStars.allTimeTotal(entries, kidID: kid.id, since: goal.redeemedAt)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(kid.name)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                starCount(week, caption: "this week")
            }
            starCount(allTime, caption: "all time", tint: HubColor.sage)
            if let rewardText = goal.rewardText?.nilIfBlank, let starsNeeded = goal.starsNeeded, starsNeeded > 0 {
                ProgressView(value: Double(min(allTime, starsNeeded)), total: Double(starsNeeded)) {
                    Text("\(rewardText) · \(min(allTime, starsNeeded))/\(starsNeeded)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .tint(HubColor.sage)
            }
            HStack(spacing: 16) {
                Button(goal.rewardText == nil ? "Set a goal" : "Edit goal") {
                    editingGoal = GoalEditTarget(kidID: kid.id)
                }
                .font(.caption.weight(.semibold))
                if allTime > 0 {
                    Button("Redeem") {
                        Task { await choreStars.redeem(forKidID: kid.id) }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HubColor.amber)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }

    private func starCount(_ count: Int, caption: String, tint: Color = HubColor.amber) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "star.fill")
                .font(.caption2)
                .foregroundStyle(tint)
            Text("\(count) \(caption)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }
}

/// Editor for one kid's reward goal, opened from `ChoreStarsView`.
struct ChoreStarGoalEditorSheet: View {
    @Environment(ChoreStarsStore.self) private var choreStars
    @Environment(\.dismiss) private var dismiss

    var kidID: String
    var kidName: String

    @State private var originalGoal: KidStarGoal
    @State private var rewardText: String
    @State private var starsNeeded: Int

    init(kidID: String, kidName: String, goal: KidStarGoal) {
        self.kidID = kidID
        self.kidName = kidName
        _originalGoal = State(initialValue: goal)
        _rewardText = State(initialValue: goal.rewardText ?? "")
        _starsNeeded = State(initialValue: goal.starsNeeded ?? 10)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Reward", text: $rewardText, prompt: Text("Ice cream trip"))
                    Stepper(value: $starsNeeded, in: 1...100) {
                        Text("\(starsNeeded) stars")
                    }
                } footer: {
                    Text("Shown as a progress bar until \(kidName) reaches it.")
                }
                if originalGoal.rewardText != nil {
                    Section {
                        Button("Clear Goal", role: .destructive) {
                            clear()
                        }
                    }
                }
            }
            .hubCanvas()
            .navigationTitle("Reward Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(rewardText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func save() {
        var goal = originalGoal
        goal.rewardText = rewardText.nilIfBlank
        goal.starsNeeded = starsNeeded
        Task {
            await choreStars.save(goal, forKidID: kidID)
            dismiss()
        }
    }

    private func clear() {
        var goal = originalGoal
        goal.rewardText = nil
        goal.starsNeeded = nil
        Task {
            await choreStars.save(goal, forKidID: kidID)
            dismiss()
        }
    }
}

#Preview("Chore Stars") {
    ChoreStarsView()
        .hubPreview()
}
