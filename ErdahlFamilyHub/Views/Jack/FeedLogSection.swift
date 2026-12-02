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
    @State private var leftMinutesText: String
    @State private var rightMinutesText: String
    @State private var breastMode: BreastEntryMode = .timer
    @State private var solidFoodID: String?
    @State private var isSaving = false

    init(existing: NativeLogEntry? = nil) {
        self.existing = existing
        let fields = existing?.feed
        _feedKind = State(initialValue: fields?.feedKind ?? .bottle)
        _start = State(initialValue: existing?.start ?? Date())
        if let amount = fields?.bottleAmount, amount > 0 {
            _bottleAmountText = State(initialValue: WeeklyTrendSummary.decimalFormat(amount))
        } else {
            _bottleAmountText = State(initialValue: "")
        }
        _bottleUnit = State(initialValue: fields?.bottleUnit ?? .oz)
        _leftMinutesText = State(initialValue: Self.minutesText(fromSeconds: fields?.leftSeconds))
        _rightMinutesText = State(initialValue: Self.minutesText(fromSeconds: fields?.rightSeconds))
        _solidFoodID = State(initialValue: fields?.solidFoodID)
    }

    private static func minutesText(fromSeconds seconds: Double?) -> String {
        guard let seconds, seconds > 0 else { return "" }
        return String(Int((seconds / 60).rounded()))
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
                    DatePicker("Time", selection: $start, in: ...Date())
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
                    .accessibilityIdentifier("feed-amount-field")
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

    /// A *new* feed offers a choice between the shared `NursingTimerCard`/
    /// `NursingTimerStore` — the real running timer also used from
    /// `QuickFeedAmountSheet` — and typed-in minutes, via the shared
    /// `BreastEntryMode` picker. Editing an *already-saved* entry instead
    /// always shows the manual left/right/start editor: that entry's time
    /// already happened, so there's nothing live to hijack, just two
    /// durations and a start time to adjust.
    @ViewBuilder
    private var breastSection: some View {
        if existing == nil {
            Section("Nursing") {
                Picker("Entry method", selection: $breastMode) {
                    Text("Timer").tag(BreastEntryMode.timer)
                    Text("Enter manually").tag(BreastEntryMode.manual)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("nursing-mode-picker")

                switch breastMode {
                case .timer:
                    if let kid = familyProfile.selectedKid {
                        NursingTimerCard(
                            kid: kid,
                            onStopAndSave: { kidID, startedAt, fields in
                                saveNursingResult(kidID: kidID, startedAt: startedAt, fields: fields)
                            },
                            onCancel: { dismiss() }
                        )
                    }
                case .manual:
                    BreastMinutesFields(leftMinutesText: $leftMinutesText, rightMinutesText: $rightMinutesText, start: $start, showsStart: false)
                }
            }
        } else {
            existingEntryBreastSection
        }
    }

    private var existingEntryBreastSection: some View {
        Section("Nursing") {
            BreastMinutesFields(leftMinutesText: $leftMinutesText, rightMinutesText: $rightMinutesText, start: $start, showsStart: false)
        }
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

    private var manualEntry: BreastManualEntry {
        BreastManualEntry(
            leftMinutes: BreastManualEntry.minutes(fromText: leftMinutesText),
            rightMinutes: BreastManualEntry.minutes(fromText: rightMinutesText),
            start: start
        )
    }

    private var canSave: Bool {
        switch feedKind {
        case .bottle:
            guard let amount = DecimalInput.parse(bottleAmountText, max: DecimalInput.maxFeedAmount) else { return false }
            return amount.isFinite && amount > 0
        case .breast:
            // A *new* breast feed in Timer mode saves through
            // `NursingTimerCard`'s own Stop & Save button instead — see
            // `breastSection` — so this toolbar Save stays disabled for it.
            if existing == nil && breastMode == .timer { return false }
            return manualEntry.isSavable
        case .solids:
            return solidFoodID != nil
        }
    }

    private func save() {
        // An edit stays on the entry's own kid, whoever is selected now.
        guard let kidID = existing?.kidID ?? familyProfile.selectedKid?.id else { return }

        var fields = NativeFeedFields(feedKind: feedKind)
        switch feedKind {
        case .bottle:
            fields.bottleAmount = DecimalInput.parse(bottleAmountText, max: DecimalInput.maxFeedAmount)
            fields.bottleUnit = bottleUnit
        case .breast:
            fields.leftSeconds = manualEntry.leftSeconds
            fields.rightSeconds = manualEntry.rightSeconds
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
