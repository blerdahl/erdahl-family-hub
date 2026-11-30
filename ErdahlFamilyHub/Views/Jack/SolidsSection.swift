import SwiftUI

/// A child's solid foods log: what they've tried, how it went, and which common
/// allergens have been introduced. General guidance only, not medical
/// advice — see the info button for the full disclaimer. Stays behind a
/// "Starting solids" card until he's about 6 months old, unless a parent
/// opens it early.
struct SolidsSection: View {
    @Environment(JackSolidsStore.self) private var solids
    @Environment(JackStore.self) private var jack
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(EntitlementStore.self) private var entitlements

    @State private var showingAdd = false
    @State private var showHistoryPaywall = false

    private var birthdate: Date? { familyProfile.kidBirthday ?? jack.birthdate }

    /// `nil` when the birthday is unknown — readiness never runs off a
    /// guessed age; a parent can still open the log early by hand below.
    private var ageInMonths: Double? {
        birthdate.map { WHOGrowthStandards.ageInMonths(birthdate: $0, date: jack.clock()) }
    }

    private var isUnlocked: Bool {
        if solids.isUnlockedManually { return true }
        guard let ageInMonths else { return false }
        return SolidsReadiness.isTypicallyReady(ageInMonths: ageInMonths)
    }

    /// Only the selected kid's foods, so switching the Kids tab's child
    /// picker switches this log too.
    private var kidFoods: [SolidFoodEntry] {
        guard let kidID = familyProfile.selectedKid?.id else { return [] }
        return solids.foods(forKidID: kidID)
    }

    /// `kidFoods` trimmed to `Entitlements.freeHistoryDays` when `.fullHistory`
    /// isn't unlocked. The underlying log is never trimmed, only this list.
    private var visibleFoods: [SolidFoodEntry] {
        guard !entitlements.isUnlocked(.fullHistory) else { return kidFoods }
        let cutoff = Entitlements.freeHistoryCutoff()
        return kidFoods.filter { $0.firstTriedDate >= cutoff }
    }

    private var hasOlderFoods: Bool {
        visibleFoods.count < kidFoods.count
    }

    var body: some View {
        Section {
            if isUnlocked {
                unlockedContent
            } else {
                teaser
            }
        } header: {
            HStack {
                Text("Starting solids")
                Spacer()
                InfoButton(
                    title: "Starting solids",
                    message: "General guidance, not medical advice. Introduce one new allergen at a time and watch for a reaction before trying the next. Talk to \(familyProfile.kidName)’s pediatrician about when and how to start."
                )
            }
        }
        .task {
            await solids.fetchAll()
        }
        .sheet(isPresented: $showHistoryPaywall) {
            PaywallView()
        }
    }

    private var teaser: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Most babies are ready around 6 months. Look for good head control and interest in food, and check with your pediatrician.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let ageLabel {
                Text("\(familyProfile.kidName) is \(ageLabel) old.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                MissingBirthdayPrompt(kidName: familyProfile.kidName)
            }
            Button("Start the solids log now") {
                Task { await solids.unlock() }
            }
        }
        .padding(.vertical, 4)
    }

    private var ageLabel: String? {
        guard let ageInMonths else { return nil }
        let months = Int(ageInMonths.rounded(.down))
        return months == 1 ? "1 month" : "\(months) months"
    }

    @ViewBuilder
    private var unlockedContent: some View {
        Text("General guidance, not medical advice.")
            .font(.caption)
            .foregroundStyle(.secondary)

        Button {
            showingAdd = true
        } label: {
            Label("Log a food", systemImage: "plus")
        }

        if kidFoods.isEmpty {
            Text("No foods logged yet.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            ForEach(visibleFoods.reversed()) { entry in
                foodRow(entry)
                    .swipeActions {
                        Button(role: .destructive) {
                            Task { await solids.delete(id: entry.id) }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
            }
            if hasOlderFoods {
                SagePremiumLockedRow(title: "Older history is part of BrightDoor Premium") {
                    showHistoryPaywall = true
                }
            }
        }

        DisclosureGroup("Common allergens") {
            ForEach(AllergenTracker.statuses(foods: kidFoods)) { status in
                allergenRow(status)
            }
            Text("Introduce one new food every 3–5 days, so a reaction is easy to trace.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            Text("Babies with severe eczema or an egg allergy should see their pediatrician before trying peanut.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Color.clear
            .frame(width: 0, height: 0)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .accessibilityHidden(true)
            .sheet(isPresented: $showingAdd) {
                SolidFoodEditorSheet()
            }
    }

    private func foodRow(_ entry: SolidFoodEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(entry.name.isEmpty ? "Food" : entry.name)
                    .font(.body.weight(.semibold))
                Spacer()
                Label(entry.reaction.title, systemImage: entry.reaction.symbolName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint(for: entry.reaction))
            }
            Text(entry.firstTriedDate.formatted(date: .abbreviated, time: .omitted))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let note = entry.note.nilIfBlank {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func tint(for reaction: SolidFoodReaction) -> Color {
        switch reaction {
        case .loved: HubColor.sectionKids
        case .ok: Color.secondary
        case .disliked: Color("HubHoney")
        case .reaction: Color.red
        }
    }

    private func allergenRow(_ status: AllergenStatus) -> some View {
        HStack {
            Image(systemName: status.isTried ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(status.isTried ? HubColor.sectionKids : Color.secondary)
            Text(status.allergen.title)
            Spacer()
            if status.isTried, let date = status.firstTriedDate {
                Text(date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Not tried")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct SolidFoodEditorSheet: View {
    @Environment(JackSolidsStore.self) private var solids
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var date = Date()
    @State private var reaction: SolidFoodReaction = .ok
    @State private var note = ""
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Food", text: $name)
                    DatePicker("First tried", selection: $date, in: ...Date(), displayedComponents: .date)
                }

                Section("Reaction") {
                    Picker("Reaction", selection: $reaction) {
                        ForEach(SolidFoodReaction.allCases) { reaction in
                            Text(reaction.title).tag(reaction)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section {
                    TextField("Note", text: $note, axis: .vertical)
                        .lineLimit(2...4)
                } footer: {
                    if reaction == .reaction {
                        Text("Worth a note on what happened, and a call to \(familyProfile.kidName)’s pediatrician if it was more than mild.")
                    }
                }
            }
            .hubCanvas()
            .navigationTitle("Log a Food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                }
            }
        }
    }

    private func save() {
        var entry = SolidFoodEntry.create(
            kidID: familyProfile.selectedKid?.id,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            date: date
        )
        entry.reaction = reaction
        entry.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        isSaving = true
        Task {
            await solids.save(entry)
            isSaving = false
            dismiss()
        }
    }
}
