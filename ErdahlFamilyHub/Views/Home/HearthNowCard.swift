import SwiftUI

/// "<Name>" card on Home: a quick-glance, quick-log snapshot of whichever
/// child is young enough to still be tracked day to day (has a feed/diaper/
/// sleep log, or is under ~3), with one-tap Feed/Diaper/Sleep logging into
/// the same native log `FeedLogSection`/`DiaperLogSection`/`SleepLogSection`
/// write to. Hidden entirely when no kid qualifies.
struct HearthNowCard: View {
    @Environment(\.homeVariant) private var variant
    private var variantIcon: Color { variant == .b ? HVColor.bSecondary : (variant.isAlternative ? HVColor.secondary : HubColor.amber) }
    private func variantIconColor(_ classic: Color) -> Color {
        variant == .b ? HVColor.bSecondary : (variant.isAlternative ? HVColor.secondary : classic)
    }
    @ScaledMetric(relativeTo: .largeTitle) private var feedHeroSize: CGFloat = 34
    @Environment(JackStore.self) private var jack
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(HubNavigation.self) private var navigation
    @Environment(NursingTimerStore.self) private var nursingTimer
    @Environment(EntitlementStore.self) private var entitlements

    @State private var showingFeedSheet = false
    @State private var showingFeedAmountSheet = false
    @State private var diaperEditorLaunch: DiaperEditorLaunch?
    @State private var showingSleepSheet = false
    @State private var showingDiaperChoice = false
    @State private var pendingUndo: QuickLogUndo?

    var body: some View {
        if let kid = displayedKid {
            card(for: kid)
        }
    }

    private func card(for kid: FamilyKidProfile) -> some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            HubSectionCard(icon: "heart.fill", title: "\(displayName(kid))", tint: HubColor.sage, titleOutside: true) {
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
                    actionRow(kid, now: context.date)
                    if nursingTimer.session != nil {
                        NursingProgressChip { showingFeedAmountSheet = true }
                    }
                    if let pendingUndo {
                        QuickLogUndoBar(undo: pendingUndo, onUndo: undo)
                    }
                }
            }
        }
        .sheet(isPresented: $showingFeedSheet) { FeedLogEditorSheet() }
        .sheet(isPresented: $showingFeedAmountSheet) {
            QuickFeedAmountSheet(
                kid: kid,
                lastFeed: feedEvents(for: kid).max(by: { $0.start < $1.start }),
                preferBreastTab: nursingTimer.session != nil
            ) { kidID, startedAt, fields in
                quickLogFeedAmount(kidID: kidID, startedAt: startedAt, fields: fields)
            }
        }
        .sheet(item: $diaperEditorLaunch) { launch in
            DiaperLogEditorSheet(
                existing: launch.existing,
                initialKind: launch.initialKind,
                startDetailsExpanded: launch.startDetailsExpanded
            )
        }
        .sheet(isPresented: $showingSleepSheet) { SleepLogEditorSheet() }
        .hubAnimation(Motion.standard, value: pendingUndo != nil, fadeWhenReduced: true)
    }

    private func displayName(_ kid: FamilyKidProfile) -> String {
        kid.name.nilIfBlank ?? "Child"
    }

    // MARK: - Status summary

    private func statusSummary(_ kid: FamilyKidProfile, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let birthday = kid.birthday, let age = HearthAgeStamp.text(birthday: birthday, now: now, calendar: jack.calendar) {
                Text(age)
                    .font(.subheadline.weight(.semibold))
                    // `HubColor.textSecondary`, not plain `.secondary` —
                    // Nov 15 feedback flagged this exact caption as dim in dark
                    // mode; same light-mode look, brighter dark value.
                    .foregroundStyle(HubColor.textSecondary)
            }
            feedHero(kid, now: now)
            statusLine(systemImage: "drop.fill", tint: HubColor.plum, text: diaperStatusText(kid, now: now))
            statusLine(systemImage: sleepSystemImage(kid), tint: HubColor.sage, text: sleepStatusText(kid))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// Icon tint matches the Feed/Sleep/Diaper tile directly below it
    /// (amber/sage/mauve) — was a single reddish (`sectionKids`) tint for
    /// all three lines.
    /// "Fed" as a small label with the time since the last feed as a big
    /// rounded figure — the child card's hero number.
    private func feedHero(_ kid: FamilyKidProfile, now: Date) -> some View {
        let last = feedEvents(for: kid).max(by: { $0.start < $1.start })
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "fork.knife")
                .font(.body.weight(variant.isAlternative ? .regular : .semibold))
                .foregroundStyle(variantIcon)
                .frame(width: 22)
            if let last {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Fed")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HubColor.textSecondary)
                    Text(JackSummary.timeSince(from: last.start, to: now))
                        .font(.system(size: variant == .b ? feedHeroSize + 6 : feedHeroSize, weight: variant == .b ? .light : (variant.isAlternative ? .semibold : .bold), design: .default))
                        .tracking(variant.isAlternative ? -0.8 : 0)
                        .foregroundStyle(variant == .b ? HVColor.bInk : .primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            } else {
                Text("No feed logged yet")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(feedStatusText(kid, now: now))
    }

    private func statusLine(systemImage: String, tint: Color, text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.body.weight(variant.isAlternative ? .regular : .semibold))
                .foregroundStyle(variantIconColor(tint))
                .frame(width: 22)
            Text(text)
                .font(.body.weight(.semibold))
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
        SageKidSwitcher(kids: eligibleKids, selection: displayedKidIDBinding)
    }

    private var displayedKidIDBinding: Binding<String> {
        Binding(
            get: { displayedKid?.id ?? "" },
            set: { selectChild(id: $0) }
        )
    }

    // MARK: - One-tap actions

    /// Amber Feed / mauve Diaper / sage Sleep tiles — was a reddish
    /// (`sectionKids`) outline capsule row, the other prominent red patch
    /// in the 7801 feedback. `SageDiaperTile` is shared with the Kids tab's
    /// own "Right now" row so diaper logging behaves identically on both
    /// screens (tap reveals Wet/Dirty/Both, long press opens the full
    /// editor) — everything these tiles tap into (`quickLogFeedAmount`,
    /// `quickLogDiaper`, `toggleSleep`, and the three sheets below) is
    /// unchanged from before.
    private func actionRow(_ kid: FamilyKidProfile, now: Date) -> some View {
        HStack(spacing: 10) {
            feedTile(kid, now: now)
            sleepTile(kid, now: now)
            diaperTile(kid, now: now)
        }
    }

    private func feedTile(_ kid: FamilyKidProfile, now: Date) -> some View {
        SageTile(systemImage: "fork.knife", title: "Feed", tint: HubColor.amber, action: {
            showingFeedAmountSheet = true
        }) {
            let last = feedEvents(for: kid).max(by: { $0.start < $1.start })
            if let last {
                // `lineLimit(2)`, not 1 — "Last: 8 hr 37 min ago" still
                // truncated to "Last: 8 hr a…" on iPhone SE even after
                // `minimumScaleFactor` bottomed out (TestFlight screenshot
                // run 6af66827bcee0892d66ca335). `SageMetrics.tileHeight`
                // already has room for exactly one wrapped extra line.
                Text(JackSummary.shortTimeSince(from: last.start, to: now))
                    .font(.body.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            } else {
                Text("No feed yet")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(HubColor.muted)
            }
            Text(feedDetailLine(kid, last: last))
                .font(.subheadline)
                .foregroundStyle(HubColor.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                // The editor logs for the selected kid; make that the kid
                // this card shows (it can fall back to the youngest).
                selectChild(id: kid.id)
                showingFeedSheet = true
            }
        )
        .accessibilityHint("Long press for more feed options")
        .accessibilityIdentifier("home-log-feed")
    }

    private func sleepTile(_ kid: FamilyKidProfile, now: Date) -> some View {
        let isAsleep = nativeLog.activeSleep(forKidID: kid.id) != nil
        return SageTile(
            systemImage: isAsleep ? "moon.zzz.fill" : "sun.max.fill",
            title: "Sleep",
            tint: HubColor.sage,
            action: { toggleSleep(kid) }
        ) {
            Text(isAsleep ? "Asleep" : (sleepEvents(for: kid).isEmpty && nativeLog.activeSleep(forKidID: kid.id) == nil ? "No sleep yet" : "Awake"))
                .font(.body.weight(.semibold))
                .foregroundStyle((!isAsleep && sleepEvents(for: kid).isEmpty) ? HubColor.muted : HubColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            sleepDetail(kid, now: now)
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                selectChild(id: kid.id)
                showingSleepSheet = true
            }
        )
        .accessibilityHint("Long press to log sleep manually")
        .accessibilityIdentifier("home-log-sleep")
    }

    private func diaperTile(_ kid: FamilyKidProfile, now: Date) -> some View {
        SageDiaperTile(
            subtitle: diaperSubtitle(kid),
            detail: diaperDetail(kid, now: now),
            showingChoice: $showingDiaperChoice,
            onChoose: { kind in quickLogDiaper(kid, kind: kind) },
            onLongPress: {
                selectChild(id: kid.id)
                diaperEditorLaunch = DiaperEditorLaunch(startDetailsExpanded: true)
            },
            onLongPressKind: { kind in
                selectChild(id: kid.id)
                diaperEditorLaunch = DiaperEditorLaunch(initialKind: kind, startDetailsExpanded: true)
            }
        )
        .accessibilityIdentifier("home-log-diaper")
    }

    private func diaperSubtitle(_ kid: FamilyKidProfile) -> String {
        guard let last = diaperEvents(for: kid).max(by: { $0.start < $1.start }) else {
            return "No diaper yet"
        }
        switch last.kind {
        case .pee: return "Wet"
        case .poo: return "Dirty"
        case .both: return "Wet & dirty"
        case .dry: return "Dry"
        }
    }

    private func diaperDetail(_ kid: FamilyKidProfile, now: Date) -> String {
        guard let last = diaperEvents(for: kid).max(by: { $0.start < $1.start }) else { return " " }
        return JackSummary.shortTimeSince(from: last.start, to: now)
    }

    private func feedAmountText(_ feed: JackFeedEvent) -> String? {
        switch feed.kind {
        case .bottle:
            guard let amount = feed.bottleAmount, amount > 0, let unit = feed.bottleUnit else { return nil }
            return "\(WeeklyTrendSummary.decimalFormat(amount)) \(unit.label)"
        case .breast:
            let seconds = max(feed.leftSeconds ?? 0, feed.rightSeconds ?? 0)
            guard seconds > 0 else { return nil }
            return "\(Int((seconds / 60).rounded())) min"
        case .solids:
            return "Solids"
        }
    }

    private func feedDetailLine(_ kid: FamilyKidProfile, last: JackFeedEvent?) -> String {
        guard let last else { return " " }
        var parts: [String] = []
        if let detail = feedAmountText(last) { parts.append(detail) }
        // The next-feed estimate has its own card right below, so the
        // tile only shows the amount (and keeps it on one line).
        return parts.isEmpty ? " " : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func sleepDetail(_ kid: FamilyKidProfile, now: Date) -> some View {
        if let active = nativeLog.activeSleep(forKidID: kid.id) {
            Text(active.start, style: .timer)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(HubColor.sage)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        } else if let lastEnd = sleepEvents(for: kid).max(by: { $0.end < $1.end })?.end {
            Text("Woke \(JackSummary.shortTimeSince(from: lastEnd, to: now).lowercased())")
                .font(.subheadline)
                .foregroundStyle(HubColor.muted)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        } else {
            Text(" ")
                .font(.subheadline)
        }
    }

    private func quickLogFeedAmount(kidID: String, startedAt: Date, fields: NativeFeedFields) {
        selectChild(id: kidID)
        let entry = NativeLogEntry.feed(kidID: kidID, start: startedAt, fields: fields)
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
        showingDiaperChoice = false
        let entry = NativeLogEntry.diaper(kidID: kid.id, kind: kind)
        Haptics.tap()
        Task {
            await nativeLog.save(entry)
            jack.recomputeFromCache()
        }
        beginUndo(
            message: kind.quickLogConfirmation,
            secondaryTitle: "Add details",
            secondaryAction: {
                pendingUndo = nil
                diaperEditorLaunch = DiaperEditorLaunch(existing: entry, startDetailsExpanded: true)
            }
        ) {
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
                jack.recomputeFromCache()
            }
            beginUndo(message: "Started sleep") {
                await nativeLog.delete(id: entry.id)
                jack.recomputeFromCache()
            }
        }
    }

    private func beginUndo(
        message: String,
        secondaryTitle: String? = nil,
        secondaryAction: (() -> Void)? = nil,
        revert: @escaping () async -> Void
    ) {
        let undo = QuickLogUndo(
            message: message,
            revert: revert,
            secondaryTitle: secondaryTitle,
            secondaryAction: secondaryAction
        )
        pendingUndo = undo
        Task {
            try? await Task.sleep(for: .seconds(5))
            if pendingUndo?.id == undo.id {
                pendingUndo = nil
            }
        }
    }

    private func undo() {
        guard let pendingUndo else { return }
        self.pendingUndo = nil
        Task { await pendingUndo.revert() }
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
            .sorted { ($0.birthday ?? .distantPast) > ($1.birthday ?? .distantPast) }
    }

    /// A kid with no birthday on file can't be judged "under 3" — rather
    /// than guess, they're only eligible once they have an actual logged
    /// entry.
    private func isEligible(_ kid: FamilyKidProfile, now: Date) -> Bool {
        if let birthday = kid.birthday, WHOGrowthStandards.ageInMonths(birthdate: birthday, date: now) < 36 {
            return true
        }
        return hasLoggingData(kid)
    }

    private func hasLoggingData(_ kid: FamilyKidProfile) -> Bool {
        if !nativeLog.feedEvents(forKidID: kid.id).isEmpty { return true }
        if !nativeLog.diaperEvents(forKidID: kid.id).isEmpty { return true }
        if !nativeLog.sleepEvents(forKidID: kid.id).isEmpty { return true }
        if nativeLog.activeSleep(forKidID: kid.id) != nil { return true }
        guard usesFirstKidData(for: kid) else { return false }
        return !jack.feedEvents.isEmpty || !jack.diaperEvents.isEmpty || !jack.sleepEvents.isEmpty
    }

    // MARK: - Events, per kid

    /// The family's first kid reads `jack`'s cached events (see
    /// `JackStore`); every other kid only has what's been logged natively.
    private func usesFirstKidData(for kid: FamilyKidProfile) -> Bool {
        familyProfile.isFirstKid(kid.id)
    }

    private func feedEvents(for kid: FamilyKidProfile) -> [JackFeedEvent] {
        usesFirstKidData(for: kid) ? jack.feedEvents : nativeLog.feedEvents(forKidID: kid.id)
    }

    private func diaperEvents(for kid: FamilyKidProfile) -> [JackDiaperEvent] {
        usesFirstKidData(for: kid) ? jack.diaperEvents : nativeLog.diaperEvents(forKidID: kid.id)
    }

    private func sleepEvents(for kid: FamilyKidProfile) -> [JackSleepEvent] {
        usesFirstKidData(for: kid) ? jack.sleepEvents : nativeLog.sleepEvents(forKidID: kid.id)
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

/// Compact amount-entry sheet for the "<Name> now" card's Feed button, so a
/// bottle amount can be recorded, or a nursing session started/controlled,
/// without leaving Home. Bottle saves right away through the same
/// `NativeFeedFields`/`NativeLogEntry.feed` shape `FeedLogEditorSheet` (the
/// Kids tab's full feed sheet) uses; Breast hands off to the shared
/// `NursingTimerCard`/`NursingTimerStore` so a real running timer — not a
/// preset duration — is what gets logged. Shared with the Kids tab's own
/// "Right now" Feed card and Ask's quick-log bar.
struct QuickFeedAmountSheet: View {
    @Environment(\.dismiss) private var dismiss

    var kid: FamilyKidProfile
    var lastFeed: JackFeedEvent?
    /// Opens straight to the Breast tab — set by callers when a nursing
    /// session is already running, so reopening this sheet shows the timer
    /// immediately instead of whichever tab `lastFeed.kind` would pick.
    var preferBreastTab: Bool = false
    var onLog: (_ kidID: String, _ startedAt: Date, _ fields: NativeFeedFields) -> Void

    @State private var feedKind: JackFeedKind
    @State private var bottleUnit: VolumeUnit
    @State private var bottleAmountText: String
    @State private var breastMode: BreastEntryMode = .timer

    init(
        kid: FamilyKidProfile,
        lastFeed: JackFeedEvent?,
        preferBreastTab: Bool = false,
        onLog: @escaping (_ kidID: String, _ startedAt: Date, _ fields: NativeFeedFields) -> Void
    ) {
        self.kid = kid
        self.lastFeed = lastFeed
        self.preferBreastTab = preferBreastTab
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
        _feedKind = State(initialValue: (preferBreastTab || lastFeed?.kind == .breast) ? .breast : .bottle)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Picker("Type", selection: $feedKind) {
                        Text("Bottle").tag(JackFeedKind.bottle)
                        Text("Breast").tag(JackFeedKind.breast)
                    }
                    .pickerStyle(.segmented)

                    switch feedKind {
                    case .bottle:
                        bottleSection
                        logBottleButton
                    case .breast:
                        // A real running timer, not a preset duration, or
                        // typed-in minutes for a feed that already
                        // happened — see `NewBreastFeedCard`. Switching
                        // tabs or entry methods does not cancel a timer
                        // session already running here.
                        NewBreastFeedCard(
                            kid: kid,
                            mode: $breastMode,
                            onLog: { kidID, startedAt, fields in
                                onLog(kidID, startedAt, fields)
                                dismiss()
                            },
                            onCancelTimer: { dismiss() }
                        )
                    case .solids:
                        EmptyView()
                    }
                }
                .padding(20)
            }
            .navigationTitle("Log a Feed for \(kid.name.nilIfBlank ?? "Child")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        // Manual mode adds a DatePicker and Save button that won't fit in
        // 340pt alongside the picker and fields — see `BreastMinutesFields`.
        .presentationDetents(
            feedKind == .breast && breastMode == .manual
                ? [.medium, .large]
                : [.height(340), .medium, .large]
        )
        .presentationDragIndicator(.visible)
    }

    private var logBottleButton: some View {
        Button {
            onLog(kid.id, Date(), fields)
            dismiss()
        } label: {
            Text("Log")
                .font(.headline.weight(.bold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(HubColor.amber)
        .disabled(!canSave)
        .accessibilityIdentifier("quick-feed-log")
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
                    .accessibilityIdentifier("feed-amount-field")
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

    private func chipButton(_ amount: Double) -> some View {
        let isSelected = DecimalInput.parse(bottleAmountText, max: DecimalInput.maxFeedAmount) == amount
        return Button {
            bottleAmountText = Self.formatAmount(amount)
        } label: {
            Text(Self.formatAmount(amount))
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.bordered)
        .tint(isSelected ? HubColor.amber : .secondary)
    }

    private var stepSize: Double { bottleUnit == .oz ? 0.5 : 10 }

    private func adjustAmount(by delta: Double) {
        let current = DecimalInput.parse(bottleAmountText, max: DecimalInput.maxFeedAmount) ?? 0
        bottleAmountText = Self.formatAmount(max(0, current + delta))
    }

    private var canSave: Bool {
        guard let amount = DecimalInput.parse(bottleAmountText, max: DecimalInput.maxFeedAmount) else { return false }
        return amount.isFinite && amount > 0
    }

    private var fields: NativeFeedFields {
        var fields = NativeFeedFields(feedKind: .bottle)
        fields.bottleAmount = DecimalInput.parse(bottleAmountText, max: DecimalInput.maxFeedAmount)
        fields.bottleUnit = bottleUnit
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
        WeeklyTrendSummary.decimalFormat(value)
    }
}

#Preview("Quick Feed Amount") {
    QuickFeedAmountSheet(
        kid: FamilyKidProfile.create(name: "Kid", birthday: .now),
        lastFeed: nil
    ) { _, _, _ in }
    .hubPreview()
}

#Preview("Hearth Now") {
    ScrollView {
        HearthNowCard()
            .padding()
    }
    .hubPreview()
}
