import SwiftUI

/// A child's teeth tracker: a tappable chart of all 20 primary teeth. Tap a
/// tooth to record the date it came in. General guidance only, not medical
/// advice — see the info button for the full disclaimer.
struct TeethSection: View {
    @Environment(JackTeethStore.self) private var teeth
    @Environment(FamilyProfileStore.self) private var familyProfile

    @State private var editingTooth: Tooth?

    /// Only the selected kid's erupted teeth, so switching the Kids tab's
    /// child picker switches this chart too.
    private var kidRecords: [String: ToothEruptionRecord] {
        guard let kidID = familyProfile.selectedKid?.id else { return [:] }
        return teeth.records(forKidID: kidID)
    }

    private var eruptedCount: Int {
        JackToothChart.all.filter { kidRecords[$0.id] != nil }.count
    }

    var body: some View {
        Section {
            Text("General guidance, not medical advice.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text("\(eruptedCount) of \(JackToothChart.all.count) teeth in")
                .font(.subheadline.weight(.semibold))

            VStack(spacing: 14) {
                archRow(JackToothChart.upperRow)
                archRow(JackToothChart.lowerRow)
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
        } header: {
            HStack {
                Text("Teeth")
                Spacer()
                InfoButton(
                    title: "Teeth",
                    message: "General guidance, not medical advice. Eruption ages shown are typical ranges — every child's timing and order varies. Ask \(familyProfile.kidName)’s pediatrician or dentist about anything that concerns you."
                )
            }
        }
        .sheet(item: $editingTooth) { tooth in
            ToothEruptionEditorSheet(tooth: tooth, existing: kidRecords[tooth.id])
        }
        .task {
            await teeth.fetchAll()
        }
    }

    private func archRow(_ row: [Tooth]) -> some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(row) { tooth in
                toothColumn(tooth)
            }
        }
    }

    private func toothColumn(_ tooth: Tooth) -> some View {
        let record = kidRecords[tooth.id]
        return Button {
            editingTooth = tooth
        } label: {
            VStack(spacing: 3) {
                ToothShapeView(type: tooth.type, isErupted: record != nil)
                if record == nil {
                    Text(tooth.shortAgeRangeLabel)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(HubColor.sectionKids)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(accessibilityLabel(tooth: tooth, record: record)))
    }

    private func accessibilityLabel(tooth: Tooth, record: ToothEruptionRecord?) -> String {
        if let record {
            return "\(tooth.name), in \(record.eruptedDate.formatted(date: .abbreviated, time: .omitted))"
        }
        return "\(tooth.name), not in yet, typically \(tooth.ageRangeLabel)"
    }
}

/// A simple shape standing in for a tooth: a capsule for incisors, a circle
/// for canines, and a rounded rectangle for molars.
private struct ToothShapeView: View {
    var type: ToothType
    var isErupted: Bool

    private var fill: Color {
        isErupted ? HubColor.sectionKids.opacity(0.85) : Color.secondary.opacity(0.15)
    }

    private var stroke: Color {
        isErupted ? HubColor.sectionKids : Color.secondary.opacity(0.4)
    }

    private var size: CGSize {
        switch type {
        case .centralIncisor, .lateralIncisor: CGSize(width: 16, height: 26)
        case .canine: CGSize(width: 18, height: 24)
        case .firstMolar, .secondMolar: CGSize(width: 22, height: 22)
        }
    }

    var body: some View {
        shape
            .fill(fill)
            .overlay(shape.stroke(stroke, lineWidth: 1))
            .frame(width: size.width, height: size.height)
    }

    private var shape: AnyShape {
        switch type {
        case .centralIncisor, .lateralIncisor:
            AnyShape(Capsule())
        case .canine:
            AnyShape(Circle())
        case .firstMolar, .secondMolar:
            AnyShape(RoundedRectangle(cornerRadius: 6))
        }
    }
}

struct ToothEruptionEditorSheet: View {
    @Environment(JackTeethStore.self) private var teeth
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dismiss) private var dismiss

    let tooth: Tooth
    let existing: ToothEruptionRecord?

    @State private var eruptedDate = Date()
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Tooth", value: tooth.name.capitalized)
                    LabeledContent("Typical", value: tooth.ageRangeLabel)
                }

                Section {
                    DatePicker("Came in", selection: $eruptedDate, in: ...Date(), displayedComponents: .date)
                }
            }
            .hubCanvas()
            .navigationTitle(tooth.type.label)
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
                eruptedDate = existing.eruptedDate
            }
        }
    }

    private func save() {
        guard let kidID = familyProfile.selectedKid?.id else { return }
        let record = ToothEruptionRecord(toothID: tooth.id, kidID: kidID, eruptedDate: eruptedDate)
        isSaving = true
        Task {
            await teeth.save(record, kidID: kidID)
            isSaving = false
            dismiss()
        }
    }

    private func clear() {
        guard let kidID = familyProfile.selectedKid?.id else { return }
        isSaving = true
        Task {
            await teeth.clear(toothID: tooth.id, kidID: kidID)
            isSaving = false
            dismiss()
        }
    }
}
