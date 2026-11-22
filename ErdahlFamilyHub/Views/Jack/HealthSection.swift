import SwiftUI

/// A child's medicine-dose and temperature log. General guidance only, not
/// medical advice — see the info button for the full disclaimer. The app
/// never suggests a dosing amount; it only tracks when the last dose of
/// each medicine was given against a minimum interval a parent sets, and
/// can optionally remind at the next-dose-OK time.
struct HealthSection: View {
    @Environment(JackHealthStore.self) private var health
    @Environment(JackStore.self) private var jack
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(EntitlementStore.self) private var entitlements

    @State private var showingDoseEditor = false
    @State private var showingTemperatureEditor = false
    @State private var editingInterval: MedicineIntervalEdit?
    @State private var showHistoryPaywall = false

    private var birthdate: Date? { familyProfile.kidBirthday ?? jack.birthdate }

    private var childName: String { familyProfile.kidName }

    /// `nil` when the birthday is unknown — every age-gated warning in this
    /// section (ibuprofen, acetaminophen) treats that the same as "too
    /// young," the cautious direction, rather than guessing an age.
    private var ageInMonths: Double? {
        birthdate.map { WHOGrowthStandards.ageInMonths(birthdate: $0, date: jack.clock()) }
    }

    private var ageInWeeks: Double? {
        birthdate.map { JackAgeMath.ageInWeeks(birthdate: $0, now: jack.clock()) }
    }

    /// Only the selected kid's doses/readings, so switching the Kids tab's
    /// child picker switches this log too.
    private var kidDoses: [MedicineDoseRecord] {
        guard let kidID = familyProfile.selectedKid?.id else { return [] }
        return health.doses(forKidID: kidID)
    }

    private var kidTemperatures: [TemperatureReading] {
        guard let kidID = familyProfile.selectedKid?.id else { return [] }
        return health.temperatures(forKidID: kidID)
    }

    /// `kidDoses`/`kidTemperatures` trimmed to `Entitlements.freeHistoryDays`
    /// when `.fullHistory` isn't unlocked — the "Dose history"/"Temperature
    /// history" lists only; `nextDoseRow` still uses the full, untrimmed log.
    private var visibleDoses: [MedicineDoseRecord] {
        guard !entitlements.isUnlocked(.fullHistory) else { return kidDoses }
        let cutoff = Entitlements.freeHistoryCutoff()
        return kidDoses.filter { $0.time >= cutoff }
    }

    private var visibleTemperatures: [TemperatureReading] {
        guard !entitlements.isUnlocked(.fullHistory) else { return kidTemperatures }
        let cutoff = Entitlements.freeHistoryCutoff()
        return kidTemperatures.filter { $0.date >= cutoff }
    }

    private var activeMedicineKeys: [String] {
        var seen = Set<String>()
        var keys: [String] = []
        for dose in kidDoses where seen.insert(dose.medicineKey).inserted {
            keys.append(dose.medicineKey)
        }
        return keys
    }

    var body: some View {
        Section {
            Text("General guidance, not medical advice. Logs what you gave — talk to \(childName)’s pediatrician about dosing amounts.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button {
                showingDoseEditor = true
            } label: {
                Label("Log a medicine dose", systemImage: "pills.fill")
            }

            Button {
                showingTemperatureEditor = true
            } label: {
                Label("Log a temperature", systemImage: "thermometer.medium")
            }

            if let callout = latestFeverCallout {
                feverCalloutView(callout)
            }

            ForEach(activeMedicineKeys, id: \.self) { key in
                nextDoseRow(for: key)
            }

            if !kidDoses.isEmpty {
                DisclosureGroup("Dose history") {
                    ForEach(visibleDoses) { dose in
                        doseRow(dose)
                            .swipeActions {
                                Button(role: .destructive) {
                                    Task { await health.deleteDose(id: dose.id) }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                    if visibleDoses.count < kidDoses.count {
                        SagePremiumLockedRow(title: "Older history is part of BrightDoor Premium") {
                            showHistoryPaywall = true
                        }
                    }
                }
            }

            if !kidTemperatures.isEmpty {
                DisclosureGroup("Temperature history") {
                    ForEach(visibleTemperatures) { reading in
                        temperatureRow(reading)
                            .swipeActions {
                                Button(role: .destructive) {
                                    Task { await health.deleteTemperature(id: reading.id) }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                    if visibleTemperatures.count < kidTemperatures.count {
                        SagePremiumLockedRow(title: "Older history is part of BrightDoor Premium") {
                            showHistoryPaywall = true
                        }
                    }
                }
            }
        } header: {
            HStack {
                Text("Medicine & fevers")
                Spacer()
                InfoButton(
                    title: "Medicine & fevers",
                    message: "General guidance, not medical advice. The app doesn’t suggest dosing amounts — log what \(childName)’s pediatrician or the package directed, and set the minimum time between doses yourself. Ibuprofen isn’t recommended for infants under 6 months (treated as under 6 months if the birthday isn’t set); for acetaminophen, ask a pediatrician first under 12 weeks. A fever of 100.4°F/38.0°C or higher under 3 months, or any reading over 104°F/40°C, calls for a call to the pediatrician now — call 911 for an emergency. Dose counts over 5/24h (acetaminophen) or 4/24h (ibuprofen) are a prompt to check with the pediatrician, not a hard limit."
                )
            }
        }
        .sheet(isPresented: $showHistoryPaywall) {
            PaywallView()
        }
        .sheet(isPresented: $showingDoseEditor) {
            MedicineDoseEditorSheet(ageInMonths: ageInMonths, ageInWeeks: ageInWeeks)
        }
        .sheet(isPresented: $showingTemperatureEditor) {
            TemperatureEditorSheet()
        }
        .sheet(item: $editingInterval) { edit in
            MedicineIntervalEditorSheet(medicineKey: edit.key, medicineTitle: edit.title)
        }
        .task {
            await health.fetchAll()
        }
    }

    private func nextDoseRow(for key: String) -> some View {
        let title = medicineTitle(for: key)
        let intervalHours = health.minimumIntervalHours(forKey: key)
        let nextOK = familyProfile.selectedKid.flatMap { health.nextDoseOK(forKey: key, kidID: $0.id) }
        let doseCount = JackMedicineDoseWarning.dosesInLast24Hours(kidDoses, medicineKey: key, asOf: jack.clock())
        let warnDoseCount = JackMedicineDoseWarning.shouldWarn(count: doseCount, forKey: key)
        return Button {
            editingInterval = MedicineIntervalEdit(key: key, title: title)
        } label: {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    if let nextOK {
                        Text("Next dose OK at \(JackMedicineSchedule.timeLabel(nextOK))")
                            .font(.caption)
                            .foregroundStyle(nextOK <= jack.clock() ? HubColor.sectionKids : .secondary)
                    }
                    Text("Minimum \(intervalHours.formatted(.number.precision(.fractionLength(0...1))))h between doses")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if doseCount > 0 {
                        Text(doseCount == 1 ? "1 dose in the last 24 hours" : "\(doseCount) doses in the last 24 hours")
                            .font(.caption2)
                            .foregroundStyle(warnDoseCount ? Color.red : .secondary)
                        if warnDoseCount {
                            Text("Check with \(childName)’s pediatrician before another dose.")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.red)
                        }
                    }
                }
                Spacer()
                Image(systemName: "slider.horizontal.3")
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
    }

    private func doseRow(_ dose: MedicineDoseRecord) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(dose.medicineName)
                    .font(.body.weight(.semibold))
                Spacer()
                Text(dose.amount)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(dose.time.formatted(date: .abbreviated, time: .shortened))
                .font(.caption)
                .foregroundStyle(.secondary)
            if dose.notifyEnabled {
                Label("Notify at next dose", systemImage: "bell.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func temperatureRow(_ reading: TemperatureReading) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(TemperatureText.string(reading))
                    .font(.body.weight(.semibold))
                Spacer()
                Text(reading.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let callout = feverCallout(for: FeverClassifier.classify(reading, ageInMonths: ageInMonths)) {
                Text(callout.title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(callout.tint)
            }
        }
        .padding(.vertical, 2)
    }

    /// Shown right under the Log buttons — recomputed from the most recent
    /// reading, so it's visible immediately after logging one, not just
    /// buried in history.
    private var latestFeverCallout: FeverCallout? {
        guard let latest = kidTemperatures.max(by: { $0.date < $1.date }) else { return nil }
        return feverCallout(for: FeverClassifier.classify(latest, ageInMonths: ageInMonths))
    }

    private struct FeverCallout {
        var title: String
        var message: String
        var tint: Color
    }

    /// `nil` for a normal reading. General guidance, not medical advice —
    /// prompts a call, never a diagnosis.
    private func feverCallout(for severity: FeverSeverity) -> FeverCallout? {
        switch severity {
        case .none:
            return nil
        case .callPediatricianNow:
            return FeverCallout(
                title: "Call your pediatrician now",
                message: "A fever at this age is worth a call, even if \(childName) otherwise seems okay.",
                tint: Color.red
            )
        case .emergency:
            return FeverCallout(
                title: "Call your pediatrician now",
                message: "A fever this high is worth an urgent call. Call 911 for an emergency — trouble breathing, unresponsive, or not improving quickly.",
                tint: Color.red
            )
        }
    }

    private func feverCalloutView(_ callout: FeverCallout) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "phone.fill")
                .font(.body.weight(.bold))
                .foregroundStyle(callout.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(callout.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(callout.tint)
                Text(callout.message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(callout.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: SageMetrics.tileRadius, style: .continuous))
    }

    private func medicineTitle(for key: String) -> String {
        if let item = JackMedicineCatalog.item(forKey: key) { return item.title }
        return kidDoses.first { $0.medicineKey == key }?.medicineName ?? key.capitalized
    }
}

private struct MedicineIntervalEdit: Identifiable {
    var key: String
    var title: String
    var id: String { key }
}

struct MedicineDoseEditorSheet: View {
    @Environment(JackHealthStore.self) private var health
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dismiss) private var dismiss

    private var childName: String { familyProfile.kidName }

    /// `nil` when the birthday is unknown — treated the same as "too
    /// young" for both age-gated warnings below, the cautious direction.
    let ageInMonths: Double?
    let ageInWeeks: Double?

    @State private var selection: MedicineSelection = .acetaminophen
    @State private var customName = ""
    @State private var amount = ""
    @State private var time = Date()
    @State private var notifyEnabled = false
    @State private var isSaving = false

    private enum MedicineSelection: String, CaseIterable, Identifiable {
        case acetaminophen
        case ibuprofen
        case other

        var id: String { rawValue }

        var title: String {
            switch self {
            case .acetaminophen: "Acetaminophen"
            case .ibuprofen: "Ibuprofen"
            case .other: "Other"
            }
        }
    }

    private var medicineKey: String {
        switch selection {
        case .acetaminophen: JackMedicineCatalog.acetaminophen.id
        case .ibuprofen: JackMedicineCatalog.ibuprofen.id
        case .other: customName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
    }

    private var medicineName: String {
        switch selection {
        case .acetaminophen: JackMedicineCatalog.acetaminophen.title
        case .ibuprofen: JackMedicineCatalog.ibuprofen.title
        case .other: customName.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private var showsIbuprofenWarning: Bool {
        guard selection == .ibuprofen, let minAge = JackMedicineCatalog.ibuprofen.minimumAgeMonths else { return false }
        guard let ageInMonths else { return true }
        return ageInMonths < minAge
    }

    private var showsAcetaminophenWarning: Bool {
        guard selection == .acetaminophen, let minWeeks = JackMedicineCatalog.acetaminophen.ageWarningThresholdWeeks else { return false }
        guard let ageInWeeks else { return true }
        return ageInWeeks < minWeeks
    }

    private var currentAgeWarning: String? {
        if showsIbuprofenWarning { return JackMedicineCatalog.ibuprofen.ageWarning }
        if showsAcetaminophenWarning { return JackMedicineCatalog.acetaminophen.ageWarning }
        return nil
    }

    private var canSave: Bool {
        !medicineKey.isEmpty && !amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSaving
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Medicine", selection: $selection) {
                        ForEach(MedicineSelection.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    if selection == .other {
                        TextField("Medicine name", text: $customName)
                    }
                    if let warning = currentAgeWarning {
                        Label(warning, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(Color.red)
                    }
                }

                Section {
                    TextField("Amount given, e.g. 5 mL", text: $amount)
                    DatePicker("Time", selection: $time)
                } footer: {
                    Text("Log the amount \(childName)’s pediatrician or the package directed. The app doesn’t suggest dosing amounts.")
                }

                Section {
                    Toggle("Notify me when next dose is OK", isOn: $notifyEnabled)
                } footer: {
                    Text("Minimum \(health.minimumIntervalHours(forKey: medicineKey).formatted(.number.precision(.fractionLength(0...1))))h between doses. Adjust this from the medicine row after saving.")
                }
            }
            .hubCanvas()
            .navigationTitle("Log a Dose")
            .navigationBarTitleDisplayMode(.inline)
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
    }

    private func save() {
        let key = medicineKey
        let name = medicineName
        let dose = MedicineDoseRecord.create(
            kidID: familyProfile.selectedKid?.id,
            medicineKey: key,
            medicineName: name,
            amount: amount.trimmingCharacters(in: .whitespacesAndNewlines),
            time: time,
            notifyEnabled: notifyEnabled
        )
        isSaving = true
        Haptics.tap()
        Task {
            await health.saveDose(dose)
            if notifyEnabled {
                let intervalHours = health.minimumIntervalHours(forKey: key)
                let nextOK = JackMedicineSchedule.nextDoseOK(lastDoseTime: time, intervalHours: intervalHours)
                await JackMedicineNotifier.schedule(doseID: dose.id, medicineName: name, childName: childName, childID: dose.kidID, lastDoseTime: time, at: nextOK)
            }
            isSaving = false
            dismiss()
        }
    }
}

struct TemperatureEditorSheet: View {
    @Environment(JackHealthStore.self) private var health
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dismiss) private var dismiss

    @State private var valueText = ""
    @State private var unit: TemperatureUnit = .f
    @State private var date = Date()
    @State private var isSaving = false

    private var parsedValue: Double? {
        Double(valueText.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Temperature", text: $valueText)
                        .keyboardType(.decimalPad)
                    Picker("Unit", selection: $unit) {
                        ForEach(TemperatureUnit.allCases) { unit in
                            Text(unit.label).tag(unit)
                        }
                    }
                    .pickerStyle(.segmented)
                    DatePicker("Time", selection: $date)
                }
            }
            .hubCanvas()
            .navigationTitle("Log a Temperature")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(parsedValue == nil || isSaving)
                }
            }
        }
    }

    private func save() {
        guard let value = parsedValue else { return }
        let reading = TemperatureReading.create(kidID: familyProfile.selectedKid?.id, value: value, unit: unit, date: date)
        isSaving = true
        Task {
            await health.saveTemperature(reading)
            isSaving = false
            dismiss()
        }
    }
}

struct MedicineIntervalEditorSheet: View {
    @Environment(JackHealthStore.self) private var health
    @Environment(\.dismiss) private var dismiss

    let medicineKey: String
    let medicineTitle: String

    @State private var hours: Double = 4
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $hours, in: 1...24, step: 0.5) {
                        LabeledContent("Minimum between doses", value: "\(hours.formatted(.number.precision(.fractionLength(0...1))))h")
                    }
                } footer: {
                    Text("Applies to \(medicineTitle) doses on both phones.")
                }
            }
            .hubCanvas()
            .navigationTitle(medicineTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(isSaving)
                }
            }
        }
        .onAppear {
            hours = health.minimumIntervalHours(forKey: medicineKey)
        }
    }

    private func save() {
        isSaving = true
        Task {
            await health.setMinimumIntervalHours(hours, forKey: medicineKey)
            isSaving = false
            dismiss()
        }
    }
}
