import SwiftUI

/// Compact "who's on duty" banner shown near Home's hero and the Kids
/// header while a partner-synced shift (`OnDutyShiftStore`) is active.
/// Content only — the caller decides when there's a shift to show and how
/// often to re-check, so this stays usable in both a `ScrollView` (Home)
/// and a `List` (Kids) without either one risking a stray empty row.
struct OnDutyShiftBanner: View {
    @Environment(\.homeWowType) private var wow
    @Environment(FamilyProfileStore.self) private var familyProfile

    var shift: OnDutyShift
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                Image(systemName: "moon.stars.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HubColor.plum)
                Text("\(onDutyName) is on duty until \(shift.end.formatted(date: .omitted, time: .shortened))")
                    .font(wow ? .body.weight(.semibold) : .footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(HubColor.textTertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(HubColor.plum.opacity(0.14), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var onDutyName: String {
        HouseholdPerson(adultID: shift.personID).name(in: familyProfile.profile?.adults ?? [])
    }
}

/// Start, review, or end an on-duty shift: pick the parent, a quick preset
/// or a custom start/end, or end the active shift early. Opened from a
/// small toolbar icon on Home and Kids, so starting a shift stays available
/// even while `OnDutyShiftBanner` has nothing to show.
struct OnDutyShiftSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(OnDutyShiftStore.self) private var onDutyShift
    @Environment(FamilyProfileStore.self) private var familyProfile

    @State private var selectedPersonID: String?
    @State private var customStart = Date()
    @State private var customEnd = Date().addingTimeInterval(4 * 3600)

    var body: some View {
        NavigationStack {
            Form {
                if let active = onDutyShift.activeShift() {
                    activeSection(active)
                }
                startSection
            }
            .navigationTitle("On-Duty Shift")
            .navigationBarTitleDisplayMode(.inline)
            .hubCanvas()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                if selectedPersonID == nil {
                    selectedPersonID = adults.first?.id
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func activeSection(_ shift: OnDutyShift) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(HouseholdPerson(adultID: shift.personID).name(in: adults)) is on duty")
                    .font(.subheadline.weight(.semibold))
                Text("Until \(shift.end.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button("End Shift Now", role: .destructive) {
                Task {
                    await onDutyShift.endNow()
                    dismiss()
                }
            }
        } header: {
            SageSectionHeader("Active")
        }
    }

    private var startSection: some View {
        Section {
            Picker("Parent", selection: $selectedPersonID) {
                ForEach(adults) { adult in
                    Text(adult.name).tag(Optional(adult.id))
                }
            }
            Button("Tonight, 9 PM – 6 AM") {
                startShift(.tonightPreset(personID: selectedPersonID ?? ""))
            }
            .disabled(selectedPersonID == nil)
            Button("Next 4 Hours") {
                startShift(.nextHoursPreset(personID: selectedPersonID ?? "", hours: 4))
            }
            .disabled(selectedPersonID == nil)
            DatePicker("Starts", selection: $customStart)
            DatePicker("Ends", selection: $customEnd)
            Button("Start Custom Shift") {
                startShift(OnDutyShift(personID: selectedPersonID ?? "", start: customStart, end: customEnd))
            }
            .disabled(selectedPersonID == nil || customEnd <= customStart)
        } header: {
            SageSectionHeader(onDutyShift.activeShift() == nil ? "Start a Shift" : "Start a New Shift")
        } footer: {
            Text("While a shift is active, feeds, sleep, and diapers logged here default to being credited to that parent.")
        }
    }

    private var adults: [FamilyAdultProfile] {
        familyProfile.profile?.adults ?? []
    }

    private func startShift(_ shift: OnDutyShift) {
        guard !shift.personID.isEmpty else { return }
        Task {
            await onDutyShift.start(personID: shift.personID, start: shift.start, end: shift.end)
            dismiss()
        }
    }
}

#Preview("On-Duty Sheet") {
    OnDutyShiftSheet()
        .hubPreview()
}
