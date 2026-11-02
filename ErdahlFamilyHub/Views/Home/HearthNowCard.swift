import SwiftUI

/// "<Name> now" card on Home: a quick-glance, quick-log snapshot of whichever
/// child is young enough to still be tracked day to day (has a feed/diaper/
/// sleep log, or is under ~3), with one-tap Feed/Diaper/Sleep logging into
/// the same native log `FeedLogSection`/`DiaperLogSection`/`SleepLogSection`
/// write to. Hidden entirely when no kid qualifies.
struct HearthNowCard: View {
    @Environment(JackStore.self) private var jack
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(HubNavigation.self) private var navigation

    @State private var showingFeedSheet = false
    @State private var showingFeedAmountSheet = false
    @State private var showingDiaperSheet = false
    @State private var showingSleepSheet = false
    @State private var pendingConfirmation: PendingConfirmation?

    var body: some View {
        if let kid = displayedKid {
            card(for: kid)
        }
    }

    private func card(for kid: FamilyKidProfile) -> some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            HubSectionCard(icon: "heart.fill", title: "\(displayName(kid)) now", tint: HubColor.sectionKids) {
                VStack(alignment: .leading, spacing: 12) {
                    if eligibleKids.count > 1 {
                        childPicker
                    }
                    Button {
                        openKidDetail(kid)
                    } label: {
                        statusSummary(kid, now: context.date)
                    }
                    .buttonStyle(.plain)
                    actionRow(kid)
                    if let pendingConfirmation {
                        confirmationBar(pendingConfirmation)
                    }
                }
            }
        }
        .sheet(isPresented: $showingFeedSheet) { FeedLogEditorSheet() }
        .sheet(isPresented: $showingFeedAmountSheet) {
            QuickFeedAmountSheet(
                kid: kid,
                lastFeed: feedEvents(for: kid).max(by: { $0.start < $1.start })
            ) { fields in
                quickLogFeedAmount(kid, fields: fields)
            }
        }
        .sheet(isPresented: $showingDiaperSheet) { DiaperLogEditorSheet() }
        .sheet(isPresented: $showingSleepSheet) { SleepLogEditorSheet() }
        .animation(.default, value: pendingConfirmation != nil)
    }

    private func displayName(_ kid: FamilyKidProfile) -> String {
        kid.name.nilIfBlank ?? "Child"
    }

    // MARK: - Status summary

    private func statusSummary(_ kid: FamilyKidProfile, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let age = HearthAgeStamp.text(birthday: kid.birthday, now: now, calendar: jack.calendar) {
                Text(age)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            statusLine(systemImage: "fork.knife", text: feedStatusText(kid, now: now))
            statusLine(systemImage: "drop.fill", text: diaperStatusText(kid, now: now))
            statusLine(systemImage: sleepSystemImage(kid), text: sleepStatusText(kid))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func statusLine(systemImage: String, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HubColor.sectionKids)
                .frame(width: 20)
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
        }
    }

    private func feedStatusText(_ kid: FamilyKidProfile, now: Date) -> String {
        guard let last = feedEvents(for: kid).max(by: { $0.start < $1.start }) else {
            return "No feed logged yet"
        }
        return "Fed \(JackSummary.timeSince(from: last.start, to: now))"
    }

    private func diaperStatusText(_ kid: FamilyKidProfile, now: Date) -> String {
        guard let last = diaperEvents(for: kid).max(by: { $0.start < $1.start }) else {
            return "No diaper logged yet"
        }
        return "Diaper \(JackSummary.timeSince(from: last.start, to: now))"
    }

    private func sleepStatusText(_ kid: FamilyKidProfile) -> String {
        if let active = nativeLog.activeSleep(forKidID: kid.id) {
            return "Asleep since \(timeLabel(active.start))"
        }
        if let lastEnd = sleepEvents(for: kid).max(by: { $0.end < $1.end })?.end {
            return "Awake since \(timeLabel(lastEnd))"
        }
        return "No sleep logged yet"
    }

    private func sleepSystemImage(_ kid: FamilyKidProfile) -> String {
        nativeLog.activeSleep(forKidID: kid.id) != nil ? "moon.zzz.fill" : "sun.max.fill"
    }

    private func timeLabel(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    // MARK: - Child picker

    private var childPicker: some View {
        Picker("Child", selection: displayedKidIDBinding) {
            ForEach(eligibleKids) { kid in
                Text(displayName(kid)).tag(kid.id)
            }
        }
        .pickerStyle(.segmented)
    }

    private var displayedKidIDBinding: Binding<String> {
        Binding(
            get: { displayedKid?.id ?? "" },
            set: { selectChild(id: $0) }
        )
    }

    // MARK: - One-tap actions

    private func actionRow(_ kid: FamilyKidProfile) -> some View {
        HStack(spacing: 10) {
            feedButton(kid)
            diaperButton(kid)
            sleepButton(kid)
        }
    }

    private func feedButton(_ kid: FamilyKidProfile) -> some View {
        Button {
            showingFeedAmountSheet = true
        } label: {
            Label("Feed", systemImage: "fork.knife")
        }
        .buttonStyle(HearthPillButtonStyle(tint: HubColor.sectionKids))
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                showingFeedSheet = true
            }
        )
        .accessibilityHint("Long press for more feed options")
    }

    private func diaperButton(_ kid: FamilyKidProfile) -> some View {
        HStack(spacing: 2) {
            Menu {
                Button("Wet") { quickLogDiaper(kid, kind: .pee) }
                Button("Dirty") { quickLogDiaper(kid, kind: .poo) }
                Button("Both") { quickLogDiaper(kid, kind: .both) }
            } label: {
                Label("Diaper", systemImage: "drop.fill")
                    .frame(maxWidth: .infinity)
            }
            Button {
                showingDiaperSheet = true
            } label: {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Log a diaper in detail")
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(HubColor.sectionKids)
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .overlay {
            Capsule().strokeBorder(HubColor.sectionKids, lineWidth: 1)
        }
    }

    private func sleepButton(_ kid: FamilyKidProfile) -> some View {
        let isAsleep = nativeLog.activeSleep(forKidID: kid.id) != nil
        return Button {
            toggleSleep(kid)
        } label: {
            Label(isAsleep ? "Wake" : "Sleep", systemImage: isAsleep ? "sun.max.fill" : "moon.zzz.fill")
        }
        .buttonStyle(HearthPillButtonStyle(tint: HubColor.sectionKids))
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                showingSleepSheet = true
            }
        )
        .accessibilityHint("Long press to log sleep manually")
    }

    private func confirmationBar(_ confirmation: PendingConfirmation) -> some View {
        HStack {
            Label(confirmation.message, systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(HubColor.sage)
            Spacer()
            Button("Undo", action: undo)
                .font(.caption.weight(.bold))
        }
        .transition(.opacity)
    }

    private func quickLogFeedAmount(_ kid: FamilyKidProfile, fields: NativeFeedFields) {
        selectChild(id: kid.id)
        let entry = NativeLogEntry.feed(kidID: kid.id, fields: fields)
        Haptics.tap()
        Task {
            await nativeLog.save(entry)
            jack.recomputeFromCache()
        }
        beginUndo(message: "Logged a feed") {
            await nativeLog.delete(id: entry.id)
            jack.recomputeFromCache()
        }
    }

    private func quickLogDiaper(_ kid: FamilyKidProfile, kind: JackDiaperKind) {
        selectChild(id: kid.id)
        let entry = NativeLogEntry.diaper(kidID: kid.id, kind: kind)
        Haptics.tap()
        Task {
            await nativeLog.save(entry)
            jack.recomputeFromCache()
        }
        beginUndo(message: "Logged a diaper") {
            await nativeLog.delete(id: entry.id)
            jack.recomputeFromCache()
        }
    }

    private func toggleSleep(_ kid: FamilyKidProfile) {
        selectChild(id: kid.id)
        Haptics.tap()
        if let active = nativeLog.activeSleep(forKidID: kid.id) {
            var updated = active
            updated.sleep?.end = Date()
            Task {
                await nativeLog.save(updated)
                jack.recomputeFromCache()
            }
            beginUndo(message: "Logged sleep end") {
                await nativeLog.save(active)
                jack.recomputeFromCache()
            }
        } else {
            let entry = NativeLogEntry.sleep(kidID: kid.id)
            Task {
                await nativeLog.save(entry)
            }
            beginUndo(message: "Started sleep") {
                await nativeLog.delete(id: entry.id)
            }
        }
    }

    private struct PendingConfirmation: Identifiable {
        let id = UUID()
        let message: String
        let revert: () async -> Void
    }

    private func beginUndo(message: String, revert: @escaping () async -> Void) {
        let confirmation = PendingConfirmation(message: message, revert: revert)
        pendingConfirmation = confirmation
        Task {
            try? await Task.sleep(for: .seconds(5))
            if pendingConfirmation?.id == confirmation.id {
                pendingConfirmation = nil
            }
        }
    }

    private func undo() {
        guard let confirmation = pendingConfirmation else { return }
        pendingConfirmation = nil
        Task { await confirmation.revert() }
    }

    private func openKidDetail(_ kid: FamilyKidProfile) {
        selectChild(id: kid.id)
        navigation.tab = .kids
    }

    private func selectChild(id: String) {
        guard id != familyProfile.selectedKid?.id else { return }
        familyProfile.selectKid(id)
        Task { await jack.refresh() }
    }

    // MARK: - Which kid(s) qualify

    /// The kid this card is currently showing: the globally selected kid when
    /// it qualifies, otherwise the youngest kid that does. `nil` hides the
    /// card (no kids, or none young enough / with any logs).
    private var displayedKid: FamilyKidProfile? {
        let eligible = eligibleKids
        guard !eligible.isEmpty else { return nil }
        if let selected = familyProfile.selectedKid, eligible.contains(where: { $0.id == selected.id }) {
            return selected
        }
        return eligible.first
    }

    /// Kids young enough to still be tracked day to day, youngest first:
    /// anyone under ~3, plus anyone older who already has a feed, diaper, or
    /// sleep entry (so a log made while they were younger keeps showing).
    private var eligibleKids: [FamilyKidProfile] {
        let kids = familyProfile.profile?.kids ?? []
        let now = jack.clock()
        return kids
            .filter { isEligible($0, now: now) }
            .sorted { $0.birthday > $1.birthday }
    }

    private func isEligible(_ kid: FamilyKidProfile, now: Date) -> Bool {
        if WHOGrowthCurve.ageInMonths(birthdate: kid.birthday, date: now) < 36 {
            return true
        }
        return hasLoggingData(kid)
    }

    private func hasLoggingData(_ kid: FamilyKidProfile) -> Bool {
        if !nativeLog.feedEvents(forKidID: kid.id).isEmpty { return true }
        if !nativeLog.diaperEvents(forKidID: kid.id).isEmpty { return true }
        if !nativeLog.sleepEvents(forKidID: kid.id).isEmpty { return true }
        if nativeLog.activeSleep(forKidID: kid.id) != nil { return true }
        guard kid.id == familyProfile.selectedKid?.id else { return false }
        return !jack.feedEvents.isEmpty || !jack.diaperEvents.isEmpty || !jack.sleepEvents.isEmpty
    }

    // MARK: - Events, per kid

    /// The currently-selected kid's events are already merged with
    /// Huckleberry (see `JackStore`); any other kid only has what's been
    /// logged natively, since Huckleberry only tracks one child at a time.
    private func feedEvents(for kid: FamilyKidProfile) -> [JackFeedEvent] {
        kid.id == familyProfile.selectedKid?.id ? jack.feedEvents : nativeLog.feedEvents(forKidID: kid.id)
    }

    private func diaperEvents(for kid: FamilyKidProfile) -> [JackDiaperEvent] {
        kid.id == familyProfile.selectedKid?.id ? jack.diaperEvents : nativeLog.diaperEvents(forKidID: kid.id)
    }

    private func sleepEvents(for kid: FamilyKidProfile) -> [JackSleepEvent] {
        kid.id == familyProfile.selectedKid?.id ? jack.sleepEvents : nativeLog.sleepEvents(forKidID: kid.id)
    }
}

/// Matches `hearthCard`'s capsule-pill look for the card's own Feed/Sleep
/// buttons, so they read the same as the Diaper control next to them (which
/// can't use a plain `ButtonStyle` since it combines a menu and a chevron).
private struct HearthPillButtonStyle: ButtonStyle {
    var tint: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .overlay {
                Capsule().strokeBorder(tint, lineWidth: 1)
            }
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// A short age readout for the "<Name> now" card: days while under two
/// weeks, weeks while under twelve, then calendar months, then years —
/// separate from `JackSummary.ageText`, which stops at weeks and always
/// appends "old" for the Kids tab header.
private enum HearthAgeStamp {
    static func text(birthday: Date, now: Date, calendar: Calendar) -> String? {
        let birthDay = calendar.startOfDay(for: birthday)
        let today = calendar.startOfDay(for: now)
        guard birthDay <= today else { return nil }
        let days = calendar.dateComponents([.day], from: birthDay, to: today).day ?? 0
        if days == 0 { return "Newborn" }
        if days < 14 {
            return days == 1 ? "1 day" : "\(days) days"
        }
        if days < 84 {
            let weeks = days / 7
            return weeks == 1 ? "1 week" : "\(weeks) weeks"
        }
        let months = calendar.dateComponents([.month], from: birthDay, to: today).month ?? 0
        if months < 24 {
            return months <= 1 ? "1 month" : "\(months) months"
        }
        let years = months / 12
        return years == 1 ? "1 year" : "\(years) years"
    }
}

private enum QuickBreastSide: Equatable {
    case left
    case right
}

/// Compact amount-entry sheet for the "<Name> now" card's Feed button, so a
/// bottle amount or nursing side/duration can be recorded without leaving
/// Home. Saves through the same `NativeFeedFields`/`NativeLogEntry.feed`
/// shape `FeedLogEditorSheet` (the Kids tab's full feed sheet) uses, so the
/// entry shows up in the same history and charts either way.
private struct QuickFeedAmountSheet: View {
    @Environment(\.dismiss) private var dismiss

    var kid: FamilyKidProfile
    var lastFeed: JackFeedEvent?
    var onLog: (NativeFeedFields) -> Void

    @State private var feedKind: JackFeedKind
    @State private var bottleUnit: VolumeUnit
    @State private var bottleAmountText: String
    @State private var breastSide: QuickBreastSide
    @State private var breastMinutes: Double

    init(kid: FamilyKidProfile, lastFeed: JackFeedEvent?, onLog: @escaping (NativeFeedFields) -> Void) {
        self.kid = kid
        self.lastFeed = lastFeed
        self.onLog = onLog

        let unit = lastFeed?.bottleUnit ?? .oz
        _bottleUnit = State(initialValue: unit)
        if let amount = lastFeed?.bottleAmount, amount > 0 {
            _bottleAmountText = State(initialValue: Self.formatAmount(amount))
        } else {
            _bottleAmountText = State(initialValue: Self.defaultChip(for: unit))
        }
        // Solids have no amount/duration to prefill in this quick sheet, so
        // they fall back to Bottle; the full Kids feed sheet still handles solids.
        _feedKind = State(initialValue: lastFeed?.kind == .breast ? .breast : .bottle)

        let lastLeft = lastFeed?.leftSeconds ?? 0
        let lastRight = lastFeed?.rightSeconds ?? 0
        _breastSide = State(initialValue: lastRight > lastLeft ? .right : .left)
        let lastSeconds = max(lastLeft, lastRight)
        _breastMinutes = State(initialValue: lastSeconds > 0 ? (lastSeconds / 60).rounded() : 10)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Picker("Type", selection: $feedKind) {
                    Text("Bottle").tag(JackFeedKind.bottle)
                    Text("Breast").tag(JackFeedKind.breast)
                }
                .pickerStyle(.segmented)

                switch feedKind {
                case .bottle:
                    bottleSection
                case .breast:
                    breastSection
                case .solids:
                    EmptyView()
                }

                Spacer(minLength: 0)

                Button {
                    onLog(fields)
                    dismiss()
                } label: {
                    Text("Log")
                        .font(.headline.weight(.bold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(HubColor.sectionKids)
                .disabled(!canSave)
            }
            .padding(20)
            .navigationTitle("Log a Feed for \(kid.name.nilIfBlank ?? "Child")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.height(340), .medium])
        .presentationDragIndicator(.visible)
    }

    private var bottleSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Unit", selection: $bottleUnit) {
                Text(VolumeUnit.oz.label).tag(VolumeUnit.oz)
                Text(VolumeUnit.ml.label).tag(VolumeUnit.ml)
            }
            .pickerStyle(.segmented)
            .onChange(of: bottleUnit) { _, newUnit in
                bottleAmountText = Self.defaultChip(for: newUnit)
            }

            HStack(spacing: 8) {
                ForEach(Self.chips(for: bottleUnit), id: \.self) { chip in
                    chipButton(chip)
                }
            }

            HStack(spacing: 12) {
                TextField("Amount", text: $bottleAmountText)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                Text(bottleUnit.label)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Stepper("", onIncrement: { adjustAmount(by: stepSize) }, onDecrement: { adjustAmount(by: -stepSize) })
                    .labelsHidden()
            }
        }
    }

    private var breastSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Side", selection: $breastSide) {
                Text("Left").tag(QuickBreastSide.left)
                Text("Right").tag(QuickBreastSide.right)
            }
            .pickerStyle(.segmented)
            Stepper("\(Int(breastMinutes)) min", value: $breastMinutes, in: 0...60, step: 1)
        }
    }

    private func chipButton(_ amount: Double) -> some View {
        let isSelected = Double(bottleAmountText) == amount
        return Button {
            bottleAmountText = Self.formatAmount(amount)
        } label: {
            Text(Self.formatAmount(amount))
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.bordered)
        .tint(isSelected ? HubColor.sectionKids : .secondary)
    }

    private var stepSize: Double { bottleUnit == .oz ? 0.5 : 10 }

    private func adjustAmount(by delta: Double) {
        let current = Double(bottleAmountText) ?? 0
        bottleAmountText = Self.formatAmount(max(0, current + delta))
    }

    private var canSave: Bool {
        switch feedKind {
        case .bottle:
            guard let amount = Double(bottleAmountText) else { return false }
            return amount.isFinite && amount > 0
        case .breast:
            return breastMinutes > 0
        case .solids:
            return false
        }
    }

    private var fields: NativeFeedFields {
        var fields = NativeFeedFields(feedKind: feedKind)
        switch feedKind {
        case .bottle:
            fields.bottleAmount = Double(bottleAmountText)
            fields.bottleUnit = bottleUnit
        case .breast:
            let seconds = breastMinutes * 60
            switch breastSide {
            case .left: fields.leftSeconds = seconds
            case .right: fields.rightSeconds = seconds
            }
        case .solids:
            break
        }
        return fields
    }

    private static let ozChips: [Double] = [1, 2, 3, 4, 5]
    private static let mlChips: [Double] = [30, 60, 90, 120, 150]

    private static func chips(for unit: VolumeUnit) -> [Double] {
        unit == .oz ? ozChips : mlChips
    }

    private static func defaultChip(for unit: VolumeUnit) -> String {
        formatAmount(unit == .oz ? 4 : 120)
    }

    private static func formatAmount(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }
}

#Preview("Quick Feed Amount") {
    QuickFeedAmountSheet(
        kid: FamilyKidProfile.create(name: "Kid", birthday: .now),
        lastFeed: nil
    ) { _ in }
}

#Preview("Hearth Now") {
    ScrollView {
        HearthNowCard()
            .padding()
    }
    .hubPreview()
}
