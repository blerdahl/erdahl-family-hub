import SwiftUI

/// Diapers and wipes on hand for the selected kid — same days-remaining,
/// low-stock, and "add to Groceries once per dip" idea as
/// `FormulaSupplyCard`, generalized by `SupplyEstimate` to "N packs x M per
/// pack" instead of oz. Each logged diaper change
/// (`JackNativeLogStore.diaperEvents`) counts as one diaper used and
/// `wipesPerChange` wipes used. Shown in Pantry and on the Kids tab, behind
/// `HubSettings.supplyNudgesEnabled`.
struct DiaperSupplyCard: View {
    @Environment(JackStore.self) private var jack
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(HubSettings.self) private var settings
    @Environment(ReminderStore.self) private var reminders
    @Environment(DiaperSupplyStore.self) private var diaperSupply

    @State private var showingEditor = false

    var body: some View {
        if settings.supplyNudgesEnabled, let kidID = familyProfile.selectedKid?.id {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                card(kidID: kidID, now: context.date)
            }
        }
    }

    private func card(kidID: String, now: Date) -> some View {
        let state = diaperSupply.state(forKidID: kidID)
        let changeDates = diaperEvents(kidID: kidID).map(\.start)

        let diaperUsed = SupplyEstimate.usedSince(baseline: state.updatedAt, changeDates: changeDates, perChange: 1, now: now)
        let diaperOnHand = SupplyEstimate.onHand(baseline: state.diaperBaselineCount, used: diaperUsed)
        let diaperPerDay = SupplyEstimate.averageDailyUse(changeDates: changeDates, perChange: 1, now: now)
        let diaperDaysRemaining = SupplyEstimate.daysRemaining(onHand: diaperOnHand, perDay: diaperPerDay)
        let diaperIsLow = state.isDiaperConfigured
            && SupplyEstimate.isLow(daysRemaining: diaperDaysRemaining, thresholdDays: SupplyEstimate.defaultLowStockThresholdDays)

        let wipesPerChange = Double(max(1, state.wipesPerChange))
        let wipeUsed = SupplyEstimate.usedSince(baseline: state.updatedAt, changeDates: changeDates, perChange: wipesPerChange, now: now)
        let wipeOnHand = SupplyEstimate.onHand(baseline: state.wipeBaselineCount, used: wipeUsed)
        let wipePerDay = SupplyEstimate.averageDailyUse(changeDates: changeDates, perChange: wipesPerChange, now: now)
        let wipeDaysRemaining = SupplyEstimate.daysRemaining(onHand: wipeOnHand, perDay: wipePerDay)
        let wipeIsLow = state.isWipeConfigured
            && SupplyEstimate.isLow(daysRemaining: wipeDaysRemaining, thresholdDays: SupplyEstimate.defaultLowStockThresholdDays)

        let tint = (diaperIsLow || wipeIsLow) ? HubColor.amber : HubColor.sage

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "shippingbox.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(tint)
                Text("Diaper & wipes supply")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Button("Edit") { showingEditor = true }
                    .font(.caption.weight(.bold))
            }
            if state.isDiaperConfigured {
                supplyRow(title: "Diapers", matchWord: "diaper", daysRemaining: diaperDaysRemaining, isLow: diaperIsLow)
            }
            if state.isWipeConfigured {
                supplyRow(title: "Wipes", matchWord: "wipe", daysRemaining: wipeDaysRemaining, isLow: wipeIsLow)
            }
            if !state.isDiaperConfigured, !state.isWipeConfigured {
                Text("Tap Edit to enter diapers and wipes on hand, and BrightDoor will estimate days left and offer to add them to Groceries when you're running low.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sageCard()
        .task(id: kidID) {
            await handleLowStockChange(itemID: "diapers-\(kidID)", groceryTitle: "Diapers", matchWord: "diaper", isLow: diaperIsLow, kidID: kidID, flag: \.diaperLowStockReminderAdded)
            await handleLowStockChange(itemID: "wipes-\(kidID)", groceryTitle: "Wipes", matchWord: "wipe", isLow: wipeIsLow, kidID: kidID, flag: \.wipeLowStockReminderAdded)
        }
        .onChange(of: diaperIsLow) { _, newValue in
            Task {
                await handleLowStockChange(itemID: "diapers-\(kidID)", groceryTitle: "Diapers", matchWord: "diaper", isLow: newValue, kidID: kidID, flag: \.diaperLowStockReminderAdded)
            }
        }
        .onChange(of: wipeIsLow) { _, newValue in
            Task {
                await handleLowStockChange(itemID: "wipes-\(kidID)", groceryTitle: "Wipes", matchWord: "wipe", isLow: newValue, kidID: kidID, flag: \.wipeLowStockReminderAdded)
            }
        }
        .sheet(isPresented: $showingEditor) {
            DiaperSupplyEditorSheet(state: state) { updated in
                Task { await diaperSupply.save(updated, forKidID: kidID) }
            }
        }
    }

    private func supplyRow(title: String, matchWord: String, daysRemaining: Double?, isLow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(daysRemainingText(daysRemaining))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isLow ? HubColor.amber : Color.secondary)
            }
            if isLow {
                if hasExistingReminder(matching: matchWord) {
                    Label("On the Groceries list", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HubColor.sage)
                } else {
                    Button {
                        Task { await addToGroceries(groceryTitle(title)) }
                    } label: {
                        Label("Add \(title) to Groceries", systemImage: "cart.badge.plus")
                            .font(.caption.weight(.bold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(HubColor.amber)
                    .controlSize(.small)
                }
            }
        }
    }

    private func addToGroceries(_ title: String) async {
        do {
            try await reminders.addGrocery(title: title)
        } catch {
            reminders.report(error)
        }
    }

    private func daysRemainingText(_ daysRemaining: Double?) -> String {
        guard let daysRemaining else { return "Log a change to estimate days remaining" }
        if daysRemaining < 1 { return "Less than a day left" }
        let rounded = Int(daysRemaining.rounded())
        return rounded == 1 ? "About 1 day left" : "About \(rounded) days left"
    }

    /// Makes sure a Groceries reminder exists the moment this item first
    /// reads as low, skipping it when one's already on the list (title
    /// containing `matchWord`, case-insensitively) and never repeating
    /// within the same dip. Resets that "already reminded" flag once stock
    /// recovers, so the next dip gets its own reminder — same shape as
    /// `FormulaSupplyCard.handleLowStockChange`, generalized to either item
    /// via `flag`.
    private func handleLowStockChange(
        itemID: String,
        groceryTitle: String,
        matchWord: String,
        isLow: Bool,
        kidID: String,
        flag: WritableKeyPath<DiaperSupplyState, Bool>
    ) async {
        let state = diaperSupply.state(forKidID: kidID)
        if SupplyEstimate.shouldCheckGroceryReminder(isLow: isLow, lowStockReminderAdded: state[keyPath: flag]) {
            // One heads-up per dip. Adding to Groceries stays a one-tap
            // choice on the card rather than happening automatically.
            var updated = state
            updated[keyPath: flag] = true
            await diaperSupply.save(updated, forKidID: kidID)
            if settings.supplyNudgesEnabled, !hasExistingReminder(matching: matchWord) {
                await SupplyLowStockNotifier.schedule(
                    itemID: itemID,
                    title: "\(self.groceryTitle(groceryTitle)) running low",
                    body: "About 3 days of \(groceryTitle.lowercased()) left. Open Pantry to add them to Groceries."
                )
            }
        } else {
            let reset = SupplyEstimate.resetLowStockReminder(isLow: isLow, lowStockReminderAdded: state[keyPath: flag])
            if reset != state[keyPath: flag] {
                var updated = state
                updated[keyPath: flag] = reset
                await diaperSupply.save(updated, forKidID: kidID)
            }
        }
    }

    /// With more than one kid, reminders name the child (like formula), so
    /// one kid's "Diapers" on the list doesn't hide another kid's dip.
    private var includeKidName: Bool {
        (familyProfile.profile?.kids.count ?? 0) > 1
    }

    private func groceryTitle(_ base: String) -> String {
        DiaperSupplyReminder.title(base: base, kidName: familyProfile.selectedKid?.name, includeKidName: includeKidName)
    }

    private func hasExistingReminder(matching word: String) -> Bool {
        DiaperSupplyReminder.hasExisting(
            openTitles: reminders.groceryItems.filter { !$0.isCompleted }.map(\.displayTitle),
            matchWord: word,
            kidName: familyProfile.selectedKid?.name,
            includeKidName: includeKidName
        )
    }

    /// Diaper changes for `kidID`, the same source `FormulaSupplyCard` uses
    /// for bottle feeds — the first kid reads `jack`'s cached array, every
    /// other kid reads `JackNativeLogStore` directly.
    private func diaperEvents(kidID: String) -> [JackDiaperEvent] {
        usesFirstKidData(kidID) ? jack.diaperEvents : nativeLog.diaperEvents(forKidID: kidID)
    }

    private func usesFirstKidData(_ kidID: String) -> Bool {
        familyProfile.isFirstKid(kidID)
    }
}

/// Record diapers and wipes on hand as packs times a per-pack count, plus
/// how many wipes one change typically uses. Mirrors
/// `FormulaSupplyEditorSheet`'s "replaces the current amount" semantics.
struct DiaperSupplyEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    var state: DiaperSupplyState
    var onSave: (DiaperSupplyState) -> Void

    @State private var diaperPacks: Int
    @State private var diapersPerPack: Int
    @State private var wipePacks: Int
    @State private var wipesPerPack: Int
    @State private var wipesPerChange: Int

    init(state: DiaperSupplyState, onSave: @escaping (DiaperSupplyState) -> Void) {
        self.state = state
        self.onSave = onSave
        _diaperPacks = State(initialValue: state.diaperPacks)
        _diapersPerPack = State(initialValue: state.diapersPerPack)
        _wipePacks = State(initialValue: state.wipePacks)
        _wipesPerPack = State(initialValue: state.wipesPerPack)
        _wipesPerChange = State(initialValue: state.wipesPerChange > 0 ? state.wipesPerChange : SupplyEstimate.defaultWipesPerChange)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("Packs on hand: \(diaperPacks)", value: $diaperPacks, in: 0...50)
                    Stepper("Diapers per pack: \(diapersPerPack)", value: $diapersPerPack, in: 0...200, step: 4)
                } header: {
                    SageSectionHeader("Diapers")
                } footer: {
                    Text("Replaces the current amount on hand.")
                }
                Section {
                    Stepper("Packs on hand: \(wipePacks)", value: $wipePacks, in: 0...50)
                    Stepper("Wipes per pack: \(wipesPerPack)", value: $wipesPerPack, in: 0...200, step: 10)
                } header: {
                    SageSectionHeader("Wipes")
                } footer: {
                    Text("Replaces the current amount on hand.")
                }
                Section {
                    Stepper("Wipes per change: \(wipesPerChange)", value: $wipesPerChange, in: 1...10)
                } header: {
                    SageSectionHeader("Wipes per change")
                } footer: {
                    Text("Each logged diaper change counts as 1 diaper and this many wipes used.")
                }
            }
            .navigationTitle("Diapers & Wipes on Hand")
            .navigationBarTitleDisplayMode(.inline)
            .hubCanvas()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        var updated = state
        updated.diaperPacks = max(0, diaperPacks)
        updated.diapersPerPack = max(0, diapersPerPack)
        updated.wipePacks = max(0, wipePacks)
        updated.wipesPerPack = max(0, wipesPerPack)
        updated.wipesPerChange = max(1, wipesPerChange)
        updated.updatedAt = Date()
        onSave(updated)
        dismiss()
    }
}

#Preview("Diaper Supply") {
    List {
        Section {
            DiaperSupplyCard()
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
        }
    }
    .hubPreview()
}
