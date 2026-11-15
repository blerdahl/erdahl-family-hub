import SwiftUI

/// Entry point for native feed logging in the Kids tab, so a feed can be
/// logged in BrightDoor — see docs/differentiation.md ("Household and baby
/// in one app", "3 taps or fewer from the Home tab"). See
/// `SleepLogSection` for sleep and `DiaperLogSection` for diapers.
struct FeedLogSection: View {
    @State private var showingAdd = false

    var body: some View {
        Section {
            Button {
                showingAdd = true
            } label: {
                Label("Log a feed", systemImage: "plus")
            }
        }
        .sheet(isPresented: $showingAdd) {
            FeedLogEditorSheet()
        }
    }
}

private enum BreastSide: Equatable {
    case left
    case right
}

struct FeedLogEditorSheet: View {
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(JackStore.self) private var jack
    @Environment(JackSolidsStore.self) private var solids
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dismiss) private var dismiss

    /// The entry being edited, if this sheet was opened on an existing log
    /// rather than to create a new one. Saving keeps its id so the edit
    /// replaces it in place; a Delete button becomes available.
    var existing: NativeLogEntry?

    @State private var feedKind: JackFeedKind
    @State private var start: Date
    @State private var bottleAmountText: String
    @State private var bottleUnit: VolumeUnit
    @State private var leftSeconds: Double
    @State private var rightSeconds: Double
    @State private var runningSide: BreastSide?
    @State private var runningSince: Date?
    @State private var solidFoodID: String?
    @State private var isSaving = false

    init(existing: NativeLogEntry? = nil) {
        self.existing = existing
        let fields = existing?.feed
        _feedKind = State(initialValue: fields?.feedKind ?? .bottle)
        _start = State(initialValue: existing?.start ?? Date())
        if let amount = fields?.bottleAmount, amount > 0 {
            _bottleAmountText = State(initialValue: amount.rounded() == amount ? String(Int(amount)) : String(format: "%.1f", amount))
        } else {
            _bottleAmountText = State(initialValue: "")
        }
        _bottleUnit = State(initialValue: fields?.bottleUnit ?? .oz)
        _leftSeconds = State(initialValue: fields?.leftSeconds ?? 0)
        _rightSeconds = State(initialValue: fields?.rightSeconds ?? 0)
        _solidFoodID = State(initialValue: fields?.solidFoodID)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Kind", selection: $feedKind) {
                        Text("Bottle").tag(JackFeedKind.bottle)
                        Text("Breast").tag(JackFeedKind.breast)
                        Text("Solids").tag(JackFeedKind.solids)
                    }
                    .pickerStyle(.segmented)
                    DatePicker("Time", selection: $start)
                }

                switch feedKind {
                case .bottle:
                    bottleSection
                case .breast:
                    breastSection
                case .solids:
                    solidsSection
                }
            }
            .hubCanvas()
            .navigationTitle(existing == nil ? "Log a Feed" : "Edit Feed")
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
                        .disabled(!canSave || isSaving)
                }
            }
            .task {
                await solids.fetchAll()
            }
        }
    }

    private var bottleSection: some View {
        Section("Bottle") {
            HStack {
                TextField("Amount", text: $bottleAmountText)
                    .keyboardType(.decimalPad)
                Picker("Unit", selection: $bottleUnit) {
                    Text(VolumeUnit.oz.label).tag(VolumeUnit.oz)
                    Text(VolumeUnit.ml.label).tag(VolumeUnit.ml)
                }
                .pickerStyle(.segmented)
                .frame(width: 140)
            }
        }
    }

    /// A *new* feed hands off to the shared `NursingTimerCard`/
    /// `NursingTimerStore` — the real running timer also used from
    /// `QuickFeedAmountSheet` — so leaving and returning to this sheet
    /// doesn't lose elapsed time. Editing an *already-saved* entry instead
    /// keeps the plain manual left/right editor below: that entry's time
    /// already happened, so there's nothing live to hijack, just two
    /// durations to adjust.
    @ViewBuilder
    private var breastSection: some View {
        if existing == nil {
            Section("Nursing") {
                if let kid = familyProfile.selectedKid {
                    NursingTimerCard(
                        kid: kid,
                        onStopAndSave: { kidID, startedAt, fields in
                            saveNursingResult(kidID: kidID, startedAt: startedAt, fields: fields)
                        },
                        onCancel: { dismiss() }
                    )
                }
            }
        } else {
            existingEntryBreastSection
        }
    }

    private var existingEntryBreastSection: some View {
        Section("Nursing") {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                HStack(spacing: 16) {
                    breastTimerButton(.left, now: context.date)
                    breastTimerButton(.right, now: context.date)
                }
            }
            Text("Tap a side to start or stop its timer.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func breastTimerButton(_ side: BreastSide, now: Date) -> some View {
        let isRunning = runningSide == side
        return Button {
            toggle(side)
        } label: {
            VStack(spacing: 6) {
                Text(side == .left ? "Left" : "Right")
                    .font(.subheadline.weight(.semibold))
                Text(Self.timeText(displaySeconds(side, now: now)))
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(isRunning ? HubColor.sectionKids.opacity(0.18) : Color.secondary.opacity(0.1))
            .foregroundStyle(isRunning ? HubColor.sectionKids : .primary)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    private var kidFoods: [SolidFoodEntry] {
        guard let kidID = familyProfile.selectedKid?.id else { return [] }
        return solids.foods(forKidID: kidID)
    }

    private var solidsSection: some View {
        Section("Food") {
            if kidFoods.isEmpty {
                Text("No foods logged yet. Log one in Starting solids first.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Picker("Food", selection: $solidFoodID) {
                    Text("Choose a food").tag(String?.none)
                    ForEach(kidFoods.reversed()) { food in
                        Text(food.name.isEmpty ? "Food" : food.name).tag(Optional(food.id))
                    }
                }
            }
        }
    }

    private func toggle(_ side: BreastSide) {
        let now = Date()
        commitRunningElapsed(until: now)
        runningSide = (runningSide == side) ? nil : side
        runningSince = runningSide == nil ? nil : now
    }

    private func commitRunningElapsed(until now: Date) {
        guard let runningSide, let runningSince else { return }
        let elapsed = max(0, now.timeIntervalSince(runningSince))
        switch runningSide {
        case .left: leftSeconds += elapsed
        case .right: rightSeconds += elapsed
        }
    }

    private func displaySeconds(_ side: BreastSide, now: Date) -> Double {
        let base = side == .left ? leftSeconds : rightSeconds
        guard runningSide == side, let runningSince else { return base }
        return base + max(0, now.timeIntervalSince(runningSince))
    }

    private static func timeText(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private var canSave: Bool {
        switch feedKind {
        case .bottle:
            guard let amount = Double(bottleAmountText) else { return false }
            return amount.isFinite && amount > 0
        case .breast:
            // A *new* breast feed saves through `NursingTimerCard`'s own
            // Stop & Save button instead — see `breastSection` — so this
            // toolbar Save stays disabled for it.
            guard existing != nil else { return false }
            return leftSeconds > 0 || rightSeconds > 0 || runningSide != nil
        case .solids:
            return solidFoodID != nil
        }
    }

    private func save() {
        guard let kidID = familyProfile.selectedKid?.id else { return }
        let now = Date()
        commitRunningElapsed(until: now)
        runningSide = nil
        runningSince = nil

        var fields = NativeFeedFields(feedKind: feedKind)
        switch feedKind {
        case .bottle:
            fields.bottleAmount = Double(bottleAmountText)
            fields.bottleUnit = bottleUnit
        case .breast:
            fields.leftSeconds = leftSeconds > 0 ? leftSeconds : nil
            fields.rightSeconds = rightSeconds > 0 ? rightSeconds : nil
        case .solids:
            fields.solidFoodID = solidFoodID
        }

        let entry = NativeLogEntry.feed(id: existing?.id ?? UUID().uuidString, kidID: kidID, start: start, fields: fields)
        isSaving = true
        Task {
            await nativeLog.save(entry)
            jack.recomputeFromCache()
            isSaving = false
            dismiss()
        }
    }

    /// Save path for a brand-new breast feed, started and controlled
    /// through `NursingTimerCard`/`NursingTimerStore` rather than this
    /// sheet's own `@State` — see `breastSection`.
    private func saveNursingResult(kidID: String, startedAt: Date, fields: NativeFeedFields) {
        let entry = NativeLogEntry.feed(kidID: kidID, start: startedAt, fields: fields)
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

#Preview("Log a Feed") {
    FeedLogEditorSheet()
        .hubPreview()
}
