import SwiftUI

/// "<Name>" card on Home: a quick-glance, quick-log snapshot of whichever
/// child is young enough to still be tracked day to day (has a feed/diaper/
/// sleep log, or is under ~3), with one-tap Feed/Diaper/Sleep logging into
/// the same native log `FeedLogSection`/`DiaperLogSection`/`SleepLogSection`
/// write to. Hidden entirely when no kid qualifies.
struct HearthNowCard: View {
    @Environment(\.homeVariant) private var variant
    @Environment(\.skyHome) private var skyHome
    @Environment(\.hubIPadWide) private var iPadWide
    @Environment(\.colorScheme) private var colorScheme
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
          if skyHome {
            if iPadWide {
                skyCard(for: kid, now: context.date)
            } else {
                phoneHeroKidCard(for: kid, now: context.date)
            }
          } else {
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
        HStack(alignment: skyHome ? .top : .center, spacing: 10) {
            feedTile(kid, now: now)
            sleepTile(kid, now: now)
            diaperTile(kid, now: now)
        }
    }

    private func feedTile(_ kid: FamilyKidProfile, now: Date) -> some View {
        SageTile(systemImage: "fork.knife", title: "Feed", tint: skyHome ? HubColor.accentFeed : HubColor.amber, action: {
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
            tint: skyHome ? HubColor.accentSleep : HubColor.sage,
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
        return nativeLog.activeSleep(forKidID: kid.id) != nil
    }

    // MARK: - Events, per kid

    /// The family's first kid reads `jack`'s cached events (see
    /// `JackStore`); every other kid only has what's been logged natively.
    private func usesFirstKidData(for kid: FamilyKidProfile) -> Bool {
        familyProfile.isFirstKid(kid.id)
    }

    /// Every kid, including the first, reads the live native log. `jack`
    /// keeps its own copy of the first kid's events, refreshed only when
    /// something asks it to recompute, so reading that copy could leave
    /// this card showing an older feed, diaper, or sleep than the log has.
    private func feedEvents(for kid: FamilyKidProfile) -> [JackFeedEvent] {
        nativeLog.feedEvents(forKidID: kid.id)
    }

    private func diaperEvents(for kid: FamilyKidProfile) -> [JackDiaperEvent] {
        nativeLog.diaperEvents(forKidID: kid.id)
    }

    private func sleepEvents(for kid: FamilyKidProfile) -> [JackSleepEvent] {
        nativeLog.sleepEvents(forKidID: kid.id)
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

// MARK: - r18 Sky child card

extension HearthNowCard {
    /// Home Hero kid card for iPhone (`home-v2-hero.png`): terracotta avatar,
    /// name/age, compact Wren/Theo pill switch, 3 soft-tinted stat tiles
    /// (Last fed, Diaper, Awake/Asleep since), and 3 one-tap pill buttons
    /// (+ Feed, + Sleep, + Diaper).
    func phoneHeroKidCard(for kid: FamilyKidProfile, now: Date) -> some View {
        let name = displayName(kid)
        let lastFeed = feedEvents(for: kid).max(by: { $0.start < $1.start })
        let feedValue = lastFeed.map { JackSummary.shortTimeSince(from: $0.start, to: now) } ?? "None yet"
        let diaperValue = skyDiaperValue(kid, now: now)
        let isAsleep = nativeLog.activeSleep(forKidID: kid.id) != nil
        let sleepTitle = isAsleep ? "Asleep since" : "Awake since"
        let sleepValue = skySleepValue(kid)

        let feedFill = colorScheme == .dark ? HubColor.card : Color(hex: 0xFAF3E6)
        let diaperFill = colorScheme == .dark ? HubColor.card : Color(hex: 0xF6EFF5)
        let sleepFill = colorScheme == .dark ? HubColor.card : Color(hex: 0xEDF3F8)
        let btnFill = HubColor.ink.opacity(colorScheme == .dark ? 0.14 : 0.06)

        return VStack(alignment: .leading, spacing: 12) {
            // Header row: avatar + name/age + compact kid switcher
            HStack(alignment: .center, spacing: 12) {
                Button {
                    openKidDetail(kid)
                } label: {
                    HStack(spacing: 12) {
                        Text(String(name.prefix(1)).uppercased())
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(HubColor.terracotta, in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(name)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(HubColor.ink)
                            if let birthday = kid.birthday, let age = HearthAgeStamp.text(birthday: birthday, now: now, calendar: jack.calendar) {
                                Text(age)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(HubColor.muted)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)

                Spacer(minLength: 6)

                if eligibleKids.count > 1 {
                    HStack(spacing: 2) {
                        ForEach(eligibleKids) { item in
                            let selected = item.id == kid.id
                            Button {
                                selectChild(id: item.id)
                            } label: {
                                Text(displayName(item))
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(selected ? HubColor.sage : Color.clear, in: Capsule())
                                    .foregroundStyle(selected ? Color.white : HubColor.ink)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(HubColor.ink.opacity(colorScheme == .dark ? 0.16 : 0.06), in: Capsule())
                    .accessibilityIdentifier("kid-switcher")
                }
            }

            // 3 soft-tinted stat tiles
            Button {
                openKidDetail(kid)
            } label: {
                HStack(spacing: 8) {
                    heroKidStatTile(
                        icon: "waterbottle",
                        iconTint: HubColor.amber,
                        label: "Last fed",
                        value: feedValue,
                        fill: feedFill
                    )
                    heroKidStatTile(
                        icon: "drop",
                        iconTint: HubColor.plum,
                        label: "Diaper",
                        value: diaperValue,
                        fill: diaperFill
                    )
                    heroKidStatTile(
                        icon: isAsleep ? "moon.zzz" : "sun.max",
                        iconTint: HubColor.dustyBlue,
                        label: sleepTitle,
                        value: sleepValue,
                        fill: sleepFill
                    )
                }
            }
            .buttonStyle(.plain)

            // 3 one-tap quick-log pill buttons
            HStack(spacing: 8) {
                Button {
                    selectChild(id: kid.id)
                    showingFeedAmountSheet = true
                } label: {
                    heroQuickButtonLabel("Feed", fill: btnFill)
                }
                .buttonStyle(.plain)
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                    selectChild(id: kid.id)
                    showingFeedSheet = true
                })
                .accessibilityIdentifier("home-log-feed")

                Button {
                    toggleSleep(kid)
                } label: {
                    heroQuickButtonLabel("Sleep", fill: btnFill)
                }
                .buttonStyle(.plain)
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                    selectChild(id: kid.id)
                    showingSleepSheet = true
                })
                .accessibilityIdentifier("home-log-sleep")

                Button {
                    showingDiaperChoice = true
                } label: {
                    heroQuickButtonLabel("Diaper", fill: btnFill)
                }
                .buttonStyle(.plain)
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                    selectChild(id: kid.id)
                    diaperEditorLaunch = DiaperEditorLaunch(startDetailsExpanded: true)
                })
                .confirmationDialog("Log diaper", isPresented: $showingDiaperChoice, titleVisibility: .visible) {
                    Button("Wet") { quickLogDiaper(kid, kind: .pee) }
                    Button("Dirty") { quickLogDiaper(kid, kind: .poo) }
                    Button("Wet & dirty") { quickLogDiaper(kid, kind: .both) }
                    Button("Add details…") {
                        selectChild(id: kid.id)
                        diaperEditorLaunch = DiaperEditorLaunch(startDetailsExpanded: true)
                    }
                    Button("Cancel", role: .cancel) {}
                }
                .accessibilityIdentifier("home-log-diaper")
            }

            if nursingTimer.session != nil {
                NursingProgressChip { showingFeedAmountSheet = true }
            }
            if let pendingUndo {
                QuickLogUndoBar(undo: pendingUndo, onUndo: undo)
            }
        }
        .skyCard(padding: 14)
    }

    private func heroKidStatTile(icon: String, iconTint: Color, label: String, value: String, fill: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(iconTint)
                Text(label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(HubColor.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(HubColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func heroQuickButtonLabel(_ title: String, fill: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "plus")
                .font(.caption.weight(.bold))
            Text(title)
                .font(.subheadline.weight(.semibold))
        }
        .foregroundStyle(HubColor.ink)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    func skyCard(for kid: FamilyKidProfile, now: Date) -> some View {
        let name = displayName(kid)
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 12) {
                    Text(String(name.prefix(1)).uppercased())
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(
                            LinearGradient(colors: [HubColor.amber.opacity(0.75), HubColor.clay], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: Circle()
                        )
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(HubColor.ink)
                        if let birthday = kid.birthday, let age = HearthAgeStamp.text(birthday: birthday, now: now, calendar: jack.calendar) {
                            Text(age)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(HubColor.muted)
                        }
                    }
                    Spacer(minLength: 8)
                    if eligibleKids.count > 1 {
                        childPicker
                            .frame(maxWidth: 170)
                    }
                }

                Button {
                    openKidDetail(kid)
                } label: {
                    skyFedRow(kid, now: now)
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    skyStat(symbol: "drop.fill", tint: HubColor.accentDiaper, value: skyDiaperValue(kid, now: now), label: "Diaper")
                    skyStat(symbol: sleepSystemImage(kid), tint: HubColor.accentSleep, value: skySleepValue(kid), label: skySleepLabel(kid))
                }

                SkyDayStrip(
                    sleeps: skySleepIntervals(kid, now: now),
                    feeds: feedEvents(for: kid).map(\.start),
                    diapers: diaperEvents(for: kid).map(\.start),
                    now: now
                )

                actionRow(kid, now: now)
                if nursingTimer.session != nil {
                    NursingProgressChip { showingFeedAmountSheet = true }
                }
                if let pendingUndo {
                    QuickLogUndoBar(undo: pendingUndo, onUndo: undo)
                }
            }
            .skyCard()
        }
    }

    private func skyFedRow(_ kid: FamilyKidProfile, now: Date) -> some View {
        let last = feedEvents(for: kid).max(by: { $0.start < $1.start })
        let next = usesFirstKidData(for: kid) && entitlements.isUnlocked(.predictions) ? jack.summary?.nextFeed : nil
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: "waterbottle")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(HubColor.accentFeed)
                    Text("Last fed")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(HubColor.muted)
                }
                if let last {
                    Text(JackSummary.timeSince(from: last.start, to: now))
                        .font(.system(size: 34, weight: .semibold))
                        .tracking(-1)
                        .foregroundStyle(HubColor.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                } else {
                    Text("No feed logged yet")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(HubColor.ink)
                }
            }
            Spacer(minLength: 8)
            if let next, let last {
                let interval = next.time.timeIntervalSince(last.start)
                let progress = interval > 0 ? min(1, max(0, now.timeIntervalSince(last.start) / interval)) : 1
                VStack(spacing: 3) {
                    ZStack {
                        Circle().stroke(HubColor.amber.opacity(0.18), lineWidth: 6)
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(HubColor.accentFeed, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Image(systemName: "waterbottle")
                            .font(.body.weight(.medium))
                            .foregroundStyle(HubColor.accentFeed)
                    }
                    .frame(width: 66, height: 66)
                    Text("Next \(next.timeText)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(HubColor.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(feedStatusText(kid, now: now) + (next.map { ", next feed \($0.timeText)" } ?? ""))
    }

    private func skyStat(symbol: String, tint: Color, value: String, label: String) -> some View {
        HStack(spacing: 8) {
            SkyIconWell(systemName: symbol, tint: tint, size: 32)
            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HubColor.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(label)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(HubColor.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(HubColor.ink.opacity(0.035), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func skyDiaperValue(_ kid: FamilyKidProfile, now: Date) -> String {
        guard let last = diaperEvents(for: kid).max(by: { $0.start < $1.start }) else { return "—" }
        return JackSummary.shortTimeSince(from: last.start, to: now)
    }

    private func skySleepValue(_ kid: FamilyKidProfile) -> String {
        if let active = nativeLog.activeSleep(forKidID: kid.id) { return timeLabel(active.start) }
        if let lastEnd = sleepEvents(for: kid).max(by: { $0.end < $1.end })?.end { return timeLabel(lastEnd) }
        return "—"
    }

    private func skySleepLabel(_ kid: FamilyKidProfile) -> String {
        if nativeLog.activeSleep(forKidID: kid.id) != nil { return "Asleep since" }
        if sleepEvents(for: kid).isEmpty { return "Sleep" }
        return "Awake since"
    }

    private func skySleepIntervals(_ kid: FamilyKidProfile, now: Date) -> [ClosedRange<Date>] {
        var out = sleepEvents(for: kid).filter { $0.end > $0.start }.map { $0.start...$0.end }
        if let active = nativeLog.activeSleep(forKidID: kid.id) {
            out.append(active.start...max(active.start, now))
        }
        return out
    }
}

/// The last 24 hours of the child's day: sleep blocks, feed dots and
/// diaper dots on three lanes, with a "now" marker.
struct SkyDayStrip: View {
    var sleeps: [ClosedRange<Date>]
    var feeds: [Date]
    var diapers: [Date]
    var now: Date

    var body: some View {
        let start = now.addingTimeInterval(-24 * 3600)
        VStack(alignment: .leading, spacing: 6) {
            Canvas { ctx, size in
                let w = size.width
                func x(_ d: Date) -> CGFloat {
                    CGFloat(min(max(d.timeIntervalSince(start) / (24 * 3600), 0), 1)) * w
                }
                let track = CGRect(x: 0, y: 4, width: w, height: 22)
                ctx.fill(Path(roundedRect: track, cornerRadius: 7), with: .color(HubColor.ink.opacity(0.06)))
                for s in sleeps where s.upperBound > start && s.lowerBound < now {
                    let x1 = x(max(s.lowerBound, start))
                    let x2 = x(min(s.upperBound, now))
                    guard x2 - x1 > 1 else { continue }
                    let r = CGRect(x: x1, y: 4, width: max(x2 - x1, 4), height: 22)
                    ctx.fill(Path(roundedRect: r, cornerRadius: 6), with: .color(HubColor.accentSleep.opacity(0.85)))
                }
                for f in feeds where f >= start && f <= now {
                    let cx = x(f)
                    var p = Path()
                    p.move(to: CGPoint(x: cx - 5, y: 33))
                    p.addLine(to: CGPoint(x: cx + 5, y: 33))
                    p.addLine(to: CGPoint(x: cx, y: 41))
                    p.closeSubpath()
                    ctx.fill(p, with: .color(HubColor.accentFeed))
                }
                for d in diapers where d >= start && d <= now {
                    let cx = x(d)
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - 3.5, y: 46, width: 7, height: 7)), with: .color(HubColor.accentDiaper))
                }
                var nowLine = Path()
                nowLine.move(to: CGPoint(x: w - 1, y: 0))
                nowLine.addLine(to: CGPoint(x: w - 1, y: 56))
                ctx.stroke(nowLine, with: .color(HubColor.ink.opacity(0.6)), style: StrokeStyle(lineWidth: 1.5, dash: [2, 3]))
            }
            .frame(height: 58)
            // Each label is centered on its 6-hour tick (first/last hug the
            // strip edges), matching the marks drawn above.
            GeometryReader { geo in
                let w = geo.size.width
                ForEach(0..<5, id: \.self) { i in
                    let d = start.addingTimeInterval(Double(i) * 6 * 3600)
                    let label = Text(i == 4 ? "Now" : d.formatted(.dateTime.hour()))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(HubColor.muted)
                        .fixedSize()
                    if i == 0 {
                        label.frame(width: w, alignment: .leading)
                    } else if i == 4 {
                        label.frame(width: w, alignment: .trailing)
                    } else {
                        label.position(x: w * CGFloat(i) / 4, y: geo.size.height / 2)
                    }
                }
            }
            .frame(height: 20)
            HStack(spacing: 14) {
                legend(color: HubColor.accentSleep, text: "Sleep", triangle: false)
                legend(color: HubColor.accentFeed, text: "Feed", triangle: true)
                legend(color: HubColor.accentDiaper, text: "Diaper", triangle: false)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Last 24 hours: \(sleeps.count) sleeps, \(feeds.filter { $0 >= start }.count) feeds, \(diapers.filter { $0 >= start }.count) diapers")
    }

    private func legend(color: Color, text: String, triangle: Bool) -> some View {
        HStack(spacing: 5) {
            if triangle {
                SkyTriangle().fill(color).frame(width: 10, height: 8)
            } else {
                Circle().fill(color).frame(width: 8, height: 8)
            }
            Text(text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(HubColor.muted)
        }
    }
}

struct SkyTriangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
