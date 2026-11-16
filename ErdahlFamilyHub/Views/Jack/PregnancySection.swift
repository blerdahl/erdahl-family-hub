import SwiftUI

/// Week-by-week card for an expected baby, shown on the Kids tab whenever
/// `FamilyProfile.expectedBaby` is set — see `PregnancyTracker` for the
/// week/trimester math. "Edit" reuses the same Family edit sheet every other
/// Kids section asks for through `openFamilyEdit` (see
/// `MissingBirthdayPrompt`); "Baby's here" opens `BabysHereSheet`, which
/// converts this into a normal kid through the same `FamilyKidProfile` +
/// `FamilyProfileStore.save` path `FamilyProfileEditView`'s "Add child" uses,
/// so nothing duplicates.
struct PregnancyCard: View {
    @Environment(\.openFamilyEdit) private var openFamilyEdit

    var pregnancy: FamilyPregnancy

    @State private var showingBabysHere = false

    private var progress: PregnancyProgress {
        PregnancyTracker.progress(dueDate: pregnancy.dueDate)
    }

    private var displayName: String {
        let trimmed = pregnancy.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Baby" : trimmed
    }

    private var daysToGoLabel: String {
        if progress.daysToGo > 0 {
            return "\(progress.daysToGo) day\(progress.daysToGo == 1 ? "" : "s") to go"
        }
        if progress.daysToGo == 0 {
            return "Due today"
        }
        let overdue = -progress.daysToGo
        return "\(overdue) day\(overdue == 1 ? "" : "s") overdue"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(displayName) · Week \(progress.week) of \(PregnancyTracker.totalWeeks)")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(HubColor.ink)
                    Text("Trimester \(progress.trimester) · \(daysToGoLabel)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                SymbolBadge(systemName: "heart.fill", tint: HubColor.plum, size: 36)
            }
            Text(progress.note)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("General guidance, not medical advice.")
                .font(.caption2)
                .foregroundStyle(.secondary)
            HStack(spacing: 16) {
                Button("Edit") {
                    openFamilyEdit()
                }
                .font(.caption.weight(.semibold))
                Button("Baby’s here") {
                    showingBabysHere = true
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(HubColor.sage)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sageCard()
        .sheet(isPresented: $showingBabysHere) {
            BabysHereSheet(pregnancy: pregnancy)
        }
    }
}

/// Converts an expected baby into a real kid once they've arrived: appends a
/// `FamilyKidProfile` with the given name and birthdate, the same way
/// `FamilyProfileEditView`'s "Add child" does, then clears `expectedBaby` in
/// the same save so the pregnancy card never lingers alongside the new kid.
struct BabysHereSheet: View {
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(JackNativeLogStore.self) private var jackNativeLog
    @Environment(\.dismiss) private var dismiss

    var pregnancy: FamilyPregnancy

    @State private var name: String
    @State private var birthdate = Date()

    init(pregnancy: FamilyPregnancy) {
        self.pregnancy = pregnancy
        _name = State(initialValue: pregnancy.name)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .textInputAutocapitalization(.words)
                    DatePicker("Birthday", selection: $birthdate, in: ...Date(), displayedComponents: .date)
                } footer: {
                    Text("Adds \(name.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank ?? "the baby") as a kid and clears the pregnancy tracker.")
                }
            }
            .hubCanvas()
            .navigationTitle("Baby’s Here")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                }
            }
        }
    }

    private func save() {
        guard var profile = familyProfile.profile else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let newKid = FamilyKidProfile.create(name: trimmed.nilIfBlank ?? "Baby", birthday: birthdate)
        profile.kids.append(newKid)
        profile.expectedBaby = nil
        Task {
            await familyProfile.save(profile)
            familyProfile.selectKid(newKid.id)
            jackNativeLog.refreshWidgetSnapshots()
            dismiss()
        }
    }
}

#Preview("Pregnancy Card") {
    List {
        PregnancyCard(pregnancy: FamilyPregnancy.create(dueDate: Calendar.current.date(byAdding: .day, value: 120, to: Date()) ?? Date(), name: "Bean"))
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
    .hubPreview()
}
