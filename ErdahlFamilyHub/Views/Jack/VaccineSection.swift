import SwiftUI

/// A child's vaccine checklist against the CDC's 0–23 month schedule. General
/// guidance only, not medical advice — see the info button for the full
/// disclaimer. Tap a dose to record when it was given, or to add a note.
struct VaccineSection: View {
    @Environment(JackVaccineStore.self) private var vaccines
    @Environment(JackStore.self) private var jack
    @Environment(FamilyProfileStore.self) private var familyProfile

    @State private var editingItem: VaccineScheduleItem?

    private var birthdate: Date? { familyProfile.kidBirthday ?? jack.birthdate }

    private var ageInMonths: Double? {
        birthdate.map { WHOGrowthStandards.ageInMonths(birthdate: $0, date: jack.clock()) }
    }

    /// Only the selected kid's dose records, so switching the Kids tab's
    /// child picker switches this checklist too.
    private var kidRecords: [String: VaccineDoseRecord] {
        guard let kidID = familyProfile.selectedKid?.id else { return [:] }
        return vaccines.records(forKidID: kidID)
    }

    /// `nil` until a birthday is on file — due/overdue status is age-based
    /// and must not run off a guessed date.
    private var rows: [VaccineChecklistRow]? {
        guard let ageInMonths else { return nil }
        return JackVaccineSchedule.rows(records: kidRecords, ageInMonths: ageInMonths)
    }

    private var overdueCount: Int {
        rows?.filter { $0.status == .overdue }.count ?? 0
    }

    var body: some View {
        Section {
            Text("General guidance, not medical advice.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let rows {
                if overdueCount > 0 {
                    Label("\(overdueCount) overdue", systemImage: "exclamationmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.red)
                }

                ForEach(rows) { row in
                    Button {
                        editingItem = row.item
                    } label: {
                        vaccineRow(row)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                MissingBirthdayPrompt(kidName: familyProfile.kidName)
            }
        } header: {
            HStack {
                Text("Vaccines")
                Spacer()
                InfoButton(
                    title: "Vaccines",
                    message: "General guidance based on the CDC’s 0–23 month immunization schedule, not medical advice. Actual timing and dosing depend on the vaccine brand \(familyProfile.kidName)’s pediatrician uses — confirm with them."
                )
            }
        }
        .sheet(item: $editingItem) { item in
            VaccineDoseEditorSheet(item: item, existing: kidRecords[item.id])
        }
        .task {
            await vaccines.fetchAll()
        }
    }

    private func vaccineRow(_ row: VaccineChecklistRow) -> some View {
        HStack(alignment: .top, spacing: 10) {
            statusIcon(row.status)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(row.item.vaccineName) · \(row.item.doseLabel)")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(statusText(row))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let note = row.record?.note.nilIfBlank {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    private func statusIcon(_ status: VaccineDoseStatus) -> some View {
        Image(systemName: symbolName(status))
            .foregroundStyle(tint(status))
            .frame(width: 20)
    }

    private func symbolName(_ status: VaccineDoseStatus) -> String {
        switch status {
        case .given: "checkmark.circle.fill"
        case .overdue: "exclamationmark.circle.fill"
        case .dueNow: "clock.fill"
        case .upcoming: "circle"
        }
    }

    private func tint(_ status: VaccineDoseStatus) -> Color {
        switch status {
        case .given: HubColor.sectionKids
        case .overdue: Color.red
        case .dueNow: Color("HubHoney")
        case .upcoming: Color.secondary
        }
    }

    private func statusText(_ row: VaccineChecklistRow) -> String {
        switch row.status {
        case .given(let date):
            return "Given \(date.formatted(date: .abbreviated, time: .omitted))"
        case .overdue:
            return "Overdue · recommended \(row.item.ageLabel)"
        case .dueNow:
            return "Due now · recommended \(row.item.ageLabel)"
        case .upcoming:
            return "Recommended \(row.item.ageLabel)"
        }
    }
}

struct VaccineDoseEditorSheet: View {
    @Environment(JackVaccineStore.self) private var vaccines
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dismiss) private var dismiss

    let item: VaccineScheduleItem
    let existing: VaccineDoseRecord?

    @State private var givenDate = Date()
    @State private var note = ""
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Vaccine", value: item.vaccineName)
                    LabeledContent("Dose", value: item.doseLabel)
                    LabeledContent("Recommended", value: item.ageLabel)
                }

                Section {
                    DatePicker("Given", selection: $givenDate, in: ...Date(), displayedComponents: .date)
                    TextField("Note", text: $note, axis: .vertical)
                        .lineLimit(2...4)
                }
            }
            .hubCanvas()
            .navigationTitle(item.vaccineName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(isSaving)
                }
                if existing != nil {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Clear", role: .destructive) { clear() }
                    }
                }
            }
        }
        .onAppear {
            if let existing {
                givenDate = existing.givenDate
                note = existing.note
            }
        }
    }

    private func save() {
        guard let kidID = familyProfile.selectedKid?.id else { return }
        let record = VaccineDoseRecord(
            itemID: item.id,
            kidID: kidID,
            givenDate: givenDate,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        isSaving = true
        Task {
            await vaccines.save(record, kidID: kidID)
            isSaving = false
            dismiss()
        }
    }

    private func clear() {
        guard let kidID = familyProfile.selectedKid?.id else { return }
        isSaving = true
        Task {
            await vaccines.delete(itemID: item.id, kidID: kidID)
            isSaving = false
            dismiss()
        }
    }
}
