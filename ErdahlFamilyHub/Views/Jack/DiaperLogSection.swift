import SwiftUI

/// Entry point for native diaper logging in the Kids tab, so a diaper
/// change can be logged in BrightDoor — see docs/differentiation.md
/// ("Household and baby in one app", "3 taps or fewer from the Home
/// tab"). See `FeedLogSection` for feeds and `SleepLogSection` for sleep.
struct DiaperLogSection: View {
    @State private var showingAdd = false

    var body: some View {
        Section {
            Button {
                showingAdd = true
            } label: {
                Label("Log a diaper", systemImage: "plus")
            }
        }
        .sheet(isPresented: $showingAdd) {
            DiaperLogEditorSheet()
        }
    }
}

/// Tri-state diaper rash choice — a plain toggle can't express "checked and
/// no rash" vs. "wasn't checked," so this gives the editor an explicit
/// "Not noted" option alongside Yes/No.
private enum DiaperRashChoice: String, CaseIterable, Identifiable, Equatable {
    case notNoted
    case no
    case yes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .notNoted: "Not noted"
        case .no: "No"
        case .yes: "Yes"
        }
    }

    var boolValue: Bool? {
        switch self {
        case .notNoted: nil
        case .no: false
        case .yes: true
        }
    }

    init(bool: Bool?) {
        switch bool {
        case .none: self = .notNoted
        case .some(true): self = .yes
        case .some(false): self = .no
        }
    }
}

/// Real-world stool-color swatches for the diaper editor's color row. Kept
/// here (not on the Foundation-only `DiaperStoolColor` model) since it's a
/// SwiftUI `Color`.
extension DiaperStoolColor {
    var swatchColor: Color {
        switch self {
        case .yellow: Color(red: 0.93, green: 0.78, blue: 0.3)
        case .green: Color(red: 0.42, green: 0.62, blue: 0.35)
        case .brown: Color(red: 0.55, green: 0.38, blue: 0.22)
        case .black: Color.black
        case .orange: Color(red: 0.92, green: 0.56, blue: 0.24)
        case .red: Color(red: 0.8, green: 0.25, blue: 0.22)
        case .whiteGray: Color(white: 0.82)
        }
    }
}

/// A wrapping row of stool-color swatches, left-aligned so every color
/// stays visible instead of clipping off the trailing edge. Tapping the
/// already-selected swatch clears it, since the color is always optional.
private struct DiaperColorSwatchRow: View {
    @Binding var selection: DiaperStoolColor?

    var body: some View {
        DiaperWrappingHStack(spacing: 12, runSpacing: 10) {
            ForEach(DiaperStoolColor.allCases) { color in
                swatchButton(color)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func swatchButton(_ color: DiaperStoolColor) -> some View {
        let isSelected = selection == color
        return Button {
            selection = isSelected ? nil : color
        } label: {
            VStack(spacing: 4) {
                Circle()
                    .fill(color.swatchColor)
                    .frame(width: 28, height: 28)
                    .overlay(Circle().strokeBorder(Color.secondary.opacity(0.3), lineWidth: 1))
                    .overlay(Circle().strokeBorder(HubColor.accentDiaper, lineWidth: isSelected ? 3 : 0))
                Text(color.title)
                    .font(.caption2)
                    .foregroundStyle(isSelected ? HubColor.accentDiaper : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(width: 56)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(color.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Identifiable launch payload so each presentation of
/// `DiaperLogEditorSheet` gets a fresh identity (and the correct initial
/// kind / expanded-details state) when opened from a long press, history
/// row, or the "Add details" confirmation.
struct DiaperEditorLaunch: Identifiable {
    let id = UUID()
    var existing: NativeLogEntry? = nil
    var initialKind: JackDiaperKind? = nil
    var startDetailsExpanded: Bool = true
}

struct DiaperLogEditorSheet: View {
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(JackStore.self) private var jack
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The entry being edited, if this sheet was opened on an existing log
    /// rather than to create a new one. Saving keeps its id so the edit
    /// replaces it in place; a Delete button becomes available.
    var existing: NativeLogEntry?
    /// Used when opening a new log from a long-press on Wet/Dirty/Both so
    /// the kind is already selected.
    var initialKind: JackDiaperKind?
    /// When true, Add details starts expanded even if the entry has no
    /// optional details yet — used after a long press or an "Add details"
    /// confirmation, and when editing from history.
    var startDetailsExpanded: Bool

    @State private var kind: JackDiaperKind
    @State private var start: Date
    @State private var isSaving = false

    // Optional Huckleberry-style details — all nil/empty by default, never
    // required to save a diaper.
    @State private var detailsExpanded: Bool
    @State private var stoolColor: DiaperStoolColor?
    @State private var consistency: DiaperStoolConsistency?
    @State private var wetAmount: DiaperAmount?
    @State private var dirtyAmount: DiaperAmount?
    @State private var rashChoice: DiaperRashChoice
    @State private var note: String

    init(
        existing: NativeLogEntry? = nil,
        initialKind: JackDiaperKind? = nil,
        startDetailsExpanded: Bool = false
    ) {
        self.existing = existing
        self.initialKind = initialKind
        self.startDetailsExpanded = startDetailsExpanded
        let diaper = existing?.diaper
        _kind = State(initialValue: diaper?.kind ?? initialKind ?? .pee)
        _start = State(initialValue: existing?.start ?? Date())
        _stoolColor = State(initialValue: diaper?.stoolColor)
        _consistency = State(initialValue: diaper?.consistency)
        _wetAmount = State(initialValue: diaper?.wetAmount)
        _dirtyAmount = State(initialValue: diaper?.dirtyAmount)
        _rashChoice = State(initialValue: DiaperRashChoice(bool: diaper?.hasRash))
        _note = State(initialValue: diaper?.note ?? "")
        _detailsExpanded = State(initialValue: startDetailsExpanded || (diaper?.hasAnyDetails ?? false))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Kind", selection: $kind) {
                        Text("Wet").tag(JackDiaperKind.pee)
                        Text("Dirty").tag(JackDiaperKind.poo)
                        Text("Both").tag(JackDiaperKind.both)
                    }
                    .pickerStyle(.segmented)
                    DatePicker("Time", selection: $start, in: ...Date())
                }

                Section {
                    Button {
                        hubWithAnimation(Motion.gentle, reduceMotion: reduceMotion) {
                            detailsExpanded.toggle()
                        }
                    } label: {
                        HStack {
                            Text("Add details")
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .rotationEffect(.degrees(detailsExpanded ? 90 : 0))
                            .hubAnimation(Motion.snappy, value: detailsExpanded)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(detailsExpanded ? "Hides the optional details" : "Shows color, consistency, and more")

                    if detailsExpanded {
                        detailsContent
                            .transition(Motion.expand(reduceMotion))
                    }
                }
            }
            .hubCanvas()
            .hubSheetContent()
            .navigationTitle(existing == nil ? "Log a Diaper" : "Edit Diaper")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if existing != nil {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Delete", role: .destructive) { delete() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(isSaving)
                }
            }
        }
    }

    private var showsStoolDetails: Bool { kind == .poo || kind == .both }
    private var showsWetAmount: Bool { kind == .pee || kind == .both }
    private var showsDirtyAmount: Bool { kind == .poo || kind == .both }

    @ViewBuilder
    private var detailsContent: some View {
        if showsStoolDetails {
            VStack(alignment: .leading, spacing: 8) {
                Text("Color")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                DiaperColorSwatchRow(selection: $stoolColor)
                if let stoolColor, stoolColor.isPediatricianFlag {
                    Text(DiaperStoolColor.pediatricianMentionText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 8) {
                Text("Consistency")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                consistencyChipRow
            }
            .padding(.vertical, 4)
        }

        if showsWetAmount {
            VStack(alignment: .leading, spacing: 8) {
                Text("Wet amount")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                amountChipRow(selection: $wetAmount)
            }
            .padding(.vertical, 4)
        }

        if showsDirtyAmount {
            VStack(alignment: .leading, spacing: 8) {
                Text("Dirty amount")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                amountChipRow(selection: $dirtyAmount)
            }
            .padding(.vertical, 4)
        }

        VStack(alignment: .leading, spacing: 8) {
            Text("Diaper rash")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Picker("Diaper rash", selection: $rashChoice) {
                ForEach(DiaperRashChoice.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .padding(.vertical, 4)

        TextField("Note", text: $note, axis: .vertical)
            .lineLimit(2...4)
    }

    /// Tapping the already-selected chip clears it, since consistency is
    /// always optional.
    private var consistencyChipRow: some View {
        DiaperWrappingHStack(spacing: 8, runSpacing: 8) {
            ForEach(DiaperStoolConsistency.allCases) { option in
                FilterChip(title: option.title, isSelected: consistency == option) {
                    consistency = (consistency == option) ? nil : option
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Shared row for the wet/dirty amount pickers — tapping the already
    /// selected chip clears it, since amount is always optional.
    private func amountChipRow(selection: Binding<DiaperAmount?>) -> some View {
        DiaperWrappingHStack(spacing: 8, runSpacing: 8) {
            ForEach(DiaperAmount.allCases) { option in
                FilterChip(title: option.title, isSelected: selection.wrappedValue == option) {
                    selection.wrappedValue = (selection.wrappedValue == option) ? nil : option
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func save() {
        // An edit stays on the entry's own kid, whoever is selected now.
        guard let kidID = existing?.kidID ?? familyProfile.selectedKid?.id else { return }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = NativeLogEntry.diaper(
            id: existing?.id ?? UUID().uuidString,
            kidID: kidID,
            start: start,
            kind: kind,
            // Poop-only details don't make sense to keep when the kind no
            // longer includes a dirty change, and vice versa for wet amount.
            stoolColor: showsStoolDetails ? stoolColor : nil,
            consistency: showsStoolDetails ? consistency : nil,
            wetAmount: showsWetAmount ? wetAmount : nil,
            dirtyAmount: showsDirtyAmount ? dirtyAmount : nil,
            hasRash: rashChoice.boolValue,
            note: trimmedNote.isEmpty ? nil : trimmedNote
        )
        isSaving = true
        Task {
            await nativeLog.save(entry)
            jack.recomputeFromCache()
            isSaving = false
            dismiss()
        }
    }

    private func delete() {
        guard let existing else { return }
        isSaving = true
        Task {
            await nativeLog.delete(id: existing.id)
            jack.recomputeFromCache()
            isSaving = false
            dismiss()
        }
    }
}

#Preview("Log a Diaper") {
    DiaperLogEditorSheet()
        .hubPreview()
}

/// Left-aligned wrapping row used by the diaper editor's color swatches
/// and chips so they wrap onto the next line instead of clipping.
private struct DiaperWrappingHStack: Layout {
    var spacing: CGFloat = 8
    var runSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal: proposal, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(proposal: ProposedViewSize(width: bounds.width, height: bounds.height), subviews: subviews)
        for (subview, frame) in zip(subviews, result.frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        let maxWidth = proposal.width ?? .infinity
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, maxWidth.isFinite, x + size.width > maxWidth {
                x = 0
                y += rowHeight + runSpacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
            usedWidth = max(usedWidth, x - spacing)
        }
        let height = y + rowHeight
        let width = maxWidth.isFinite ? maxWidth : usedWidth
        return (CGSize(width: width, height: height), frames)
    }
}
