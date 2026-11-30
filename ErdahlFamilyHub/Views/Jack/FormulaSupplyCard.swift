import SwiftUI

/// Formula on hand for the selected kid — a compact card near Kids'
/// feeding section. Consumption since the last stock update is estimated
/// from logged bottle feeds (formula-only when the log distinguishes it,
/// every bottle otherwise — see `FormulaSupply`), and days remaining comes
/// from the trailing 7-day average. Dipping below the household's
/// threshold (`HubSettings.formulaLowStockThresholdDays`) queues "Formula"
/// onto the Groceries list, once per dip. The underlying number is synced
/// through `FormulaSupplyStore` so both parents see the same count.
struct FormulaSupplyCard: View {
    @Environment(JackStore.self) private var jack
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(HubSettings.self) private var settings
    @Environment(ReminderStore.self) private var reminders
    @Environment(FormulaSupplyStore.self) private var formulaSupply

    @State private var showingEditor = false

    var body: some View {
        if let kidID = familyProfile.selectedKid?.id {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                card(kidID: kidID, now: context.date)
            }
        }
    }

    private func card(kidID: String, now: Date) -> some View {
        let state = formulaSupply.state(forKidID: kidID)
        let samples = bottleSamples(kidID: kidID)
        let formulaOnly = FormulaSupply.isFormulaSpecific(samples: samples)
        let ozPerDay = FormulaSupply.averageDailyOz(samples: samples, formulaOnly: formulaOnly, now: now)
        let consumedSince = FormulaSupply.totalOz(samples: samples, formulaOnly: formulaOnly, from: state.updatedAt, to: now)
        let onHandOz = FormulaSupply.currentOnHandOz(baselineOz: state.onHandOz, consumedSinceOz: consumedSince)
        let daysRemaining = FormulaSupply.daysRemaining(onHandOz: onHandOz, ozPerDay: ozPerDay)
        // Never judge (or auto-add to Groceries) until a parent has actually
        // entered a stock count — a breastfeeding family that never set this
        // up shouldn't get "Formula" dropped onto their list.
        let isConfigured = state.updatedAt > Date.distantPast
        let isLow = isConfigured && FormulaSupply.isLow(daysRemaining: daysRemaining, thresholdDays: Double(settings.formulaLowStockThresholdDays))
        let tint = isLow ? HubColor.amber : HubColor.sage

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "takeoutbag.and.cup.and.straw.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(tint)
                Text("Formula supply")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Button("Edit") { showingEditor = true }
                    .font(.caption.weight(.bold))
            }
            if isConfigured {
                Text("\(Self.formatted(onHandOz)) oz on hand")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(tint)
                Text(daysRemainingText(daysRemaining))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            } else {
                Text("Using formula? Tap Edit to enter what's on hand and BrightDoor will estimate days left and add it to Groceries when you're running low.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if isConfigured, !formulaOnly, ozPerDay > 0 {
                Text("Based on all bottle feeds — these logs don't distinguish formula from breast milk.")
                    .font(.caption)
                    .foregroundStyle(HubColor.muted)
            }
            if let yield = state.containerYieldOz, yield > 0 {
                Button {
                    addContainer(kidID: kidID, state: state, currentOnHandOz: onHandOz, yield: yield)
                } label: {
                    Label("+1 container (\(Self.formatted(yield)) oz)", systemImage: "plus.circle.fill")
                        .font(.caption.weight(.bold))
                }
                .buttonStyle(.bordered)
                .tint(HubColor.sage)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sageCard()
        .task(id: kidID) {
            await handleLowStockChange(isLow, kidID: kidID, state: state)
        }
        .onChange(of: isLow) { _, newValue in
            Task { await handleLowStockChange(newValue, kidID: kidID, state: formulaSupply.state(forKidID: kidID)) }
        }
        .sheet(isPresented: $showingEditor) {
            FormulaSupplyEditorSheet(state: state, currentOnHandOz: onHandOz) { updated in
                Task { await formulaSupply.save(updated, forKidID: kidID) }
            }
        }
    }

    private func daysRemainingText(_ daysRemaining: Double?) -> String {
        guard let daysRemaining else { return "Log a bottle feed to estimate days remaining" }
        if daysRemaining < 1 { return "Less than a day left" }
        let rounded = Int(daysRemaining.rounded())
        return rounded == 1 ? "About 1 day left" : "About \(rounded) days left"
    }

    private func addContainer(kidID: String, state: FormulaSupplyState, currentOnHandOz: Double, yield: Double) {
        var updated = state
        updated.onHandOz = currentOnHandOz + yield
        updated.updatedAt = Date()
        Task { await formulaSupply.save(updated, forKidID: kidID) }
    }

    /// Makes sure a Groceries reminder exists the moment stock first reads
    /// as low, skipping it when one's already on the list for this kid, and
    /// never repeating within the same dip. With more than one kid, the
    /// reminder title includes the child's name so one kid's reminder does
    /// not hide the other's. Resets the "already reminded" flag once stock
    /// recovers, so the next dip gets its own reminder.
    private func handleLowStockChange(_ isLow: Bool, kidID: String, state: FormulaSupplyState) async {
        if FormulaSupply.shouldCheckGroceryReminder(isLow: isLow, lowStockReminderAdded: state.lowStockReminderAdded) {
            let kids = familyProfile.profile?.kids ?? []
            let includeKidName = kids.count > 1
            let kidName = kids.first(where: { $0.id == kidID })?.name
            let openTitles = reminders.groceryItems.filter { !$0.isCompleted }.map(\.displayTitle)
            if !FormulaSupply.hasExistingGroceryReminder(openTitles: openTitles, kidName: kidName, includeKidName: includeKidName) {
                let title = FormulaSupply.groceryReminderTitle(
                    brand: settings.formulaBrandName.nilIfBlank,
                    kidName: kidName,
                    includeKidName: includeKidName
                )
                do {
                    try await reminders.addGrocery(title: title)
                } catch {
                    reminders.report(error)
                }
            }
            var updated = state
            updated.lowStockReminderAdded = true
            await formulaSupply.save(updated, forKidID: kidID)
        } else {
            let reset = FormulaSupply.resetLowStockFlagIfReplenished(state, isLow: isLow)
            if reset != state {
                await formulaSupply.save(reset, forKidID: kidID)
            }
        }
    }

    /// Bottle feeds for `kidID`, converted to prepared-oz with whatever
    /// formula signal `bottleType` carries — the same feed source
    /// `JackView`'s own `allFeeds` uses.
    private func bottleSamples(kidID: String) -> [FormulaBottleSample] {
        let feeds = usesFirstKidData(kidID) ? jack.feedEvents : nativeLog.feedEvents(forKidID: kidID)
        return feeds.filter { $0.kind == .bottle }.compactMap { feed -> FormulaBottleSample? in
            guard let amount = feed.bottleAmount, let unit = feed.bottleUnit else { return nil }
            let oz = VolumeUnit.oz.amount(amount, convertedFrom: unit)
            let isFormula = feed.bottleType?.nilIfBlank.map { $0.localizedCaseInsensitiveContains("formula") }
            return FormulaBottleSample(start: feed.start, oz: oz, isFormula: isFormula)
        }
    }

    private func usesFirstKidData(_ kidID: String) -> Bool {
        familyProfile.isFirstKid(kidID)
    }

    private static func formatted(_ value: Double) -> String {
        WeeklyTrendSummary.decimalFormat(value)
    }
}

/// Record formula on hand either as a total oz, or as containers × oz per
/// container. The container size (optional) is remembered so the card's
/// "+1 container" button can skip reopening this sheet.
struct FormulaSupplyEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    var state: FormulaSupplyState
    var currentOnHandOz: Double
    var onSave: (FormulaSupplyState) -> Void

    private enum EntryMode: String, CaseIterable, Identifiable {
        case totalOz = "Total oz"
        case containers = "Containers"
        var id: String { rawValue }
    }

    @State private var mode: EntryMode = .totalOz
    @State private var totalOzText: String
    @State private var containerCountText = "1"
    @State private var containerYieldText: String

    init(state: FormulaSupplyState, currentOnHandOz: Double, onSave: @escaping (FormulaSupplyState) -> Void) {
        self.state = state
        self.currentOnHandOz = currentOnHandOz
        self.onSave = onSave
        _totalOzText = State(initialValue: Self.formatted(currentOnHandOz))
        _containerYieldText = State(initialValue: state.containerYieldOz.map(Self.formatted) ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Enter as", selection: $mode) {
                        ForEach(EntryMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if mode == .totalOz {
                        HStack {
                            TextField("Total oz on hand", text: $totalOzText)
                                .keyboardType(.decimalPad)
                            Text("oz").foregroundStyle(.secondary)
                        }
                    } else {
                        HStack {
                            TextField("Containers", text: $containerCountText)
                                .keyboardType(.decimalPad)
                            Text("container(s)").foregroundStyle(.secondary)
                        }
                        if let total = containerTotalOz {
                            Text("= \(Self.formatted(total)) oz")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    SageSectionHeader("On hand")
                } footer: {
                    Text("Replaces the current amount on hand.")
                }
                Section {
                    HStack {
                        TextField("Oz per container", text: $containerYieldText)
                            .keyboardType(.decimalPad)
                        Text("oz").foregroundStyle(.secondary)
                    }
                } header: {
                    SageSectionHeader("Container size")
                } footer: {
                    Text("Optional — used above in Containers mode, and by the “+1 container” button.")
                }
            }
            .navigationTitle("Formula on Hand")
            .navigationBarTitleDisplayMode(.inline)
            .hubCanvas()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!canSave)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var containerTotalOz: Double? {
        guard let count = DecimalInput.parse(containerCountText, max: DecimalInput.maxFormulaOunces), let yield = DecimalInput.parse(containerYieldText, max: DecimalInput.maxFormulaOunces), count > 0, yield > 0 else {
            return nil
        }
        return count * yield
    }

    private var canSave: Bool {
        switch mode {
        case .totalOz: return DecimalInput.parse(totalOzText, max: DecimalInput.maxFormulaOunces) != nil
        case .containers: return containerTotalOz != nil
        }
    }

    private func save() {
        let newOz: Double
        switch mode {
        case .totalOz: newOz = DecimalInput.parse(totalOzText, max: DecimalInput.maxFormulaOunces) ?? 0
        case .containers: newOz = containerTotalOz ?? 0
        }
        let yieldValue = DecimalInput.parse(containerYieldText, max: DecimalInput.maxFormulaOunces)
        var updated = state
        updated.onHandOz = max(0, newOz)
        updated.containerYieldOz = (yieldValue ?? 0) > 0 ? yieldValue : nil
        updated.updatedAt = Date()
        onSave(updated)
        dismiss()
    }

    private static func formatted(_ value: Double) -> String {
        WeeklyTrendSummary.decimalFormat(value)
    }
}

#Preview("Formula Supply") {
    List {
        Section {
            FormulaSupplyCard()
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
        }
    }
    .hubPreview()
}
