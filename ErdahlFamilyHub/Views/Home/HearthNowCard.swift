import SwiftUI

/// "<Name>" card on Home: a quick-glance, quick-log snapshot of whichever
/// child is young enough to still be tracked day to day (has a feed/diaper/
/// sleep log, or is under ~3), with one-tap Feed/Diaper/Sleep logging into
/// the same native log `FeedLogSection`/`DiaperLogSection`/`SleepLogSection`
/// write to. Hidden entirely when no kid qualifies.
struct HearthNowCard: View {
    @Environment(JackStore.self) private var jack
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(HubNavigation.self) private var navigation
    @Environment(NursingTimerStore.self) private var nursingTimer
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var showingFeedSheet = false
    @State private var showingFeedAmountSheet = false
    @State private var diaperEditorLaunch: DiaperEditorLaunch?
    @State private var showingSleepSheet = false
    @State private var showingDiaperChoice = false
    @State private var pendingUndo: QuickLogUndo?
    @ScaledMetric(relativeTo: .title) private var feedRingSize: CGFloat = 136

    /// Next feed / nap estimates for the first kid (only passed when
    /// predictions are unlocked); drawn beside the feed ring.
    private let firstKidNextFeed: JackNextFeedEstimate?
    private let firstKidNextNap: JackNextNapEstimate?

    init(firstKidNextFeed: JackNextFeedEstimate? = nil, firstKidNextNap: JackNextNapEstimate? = nil) {
        self.firstKidNextFeed = firstKidNextFeed
        self.firstKidNextNap = firstKidNextNap
    }

    var body: some View {
        if let kid = displayedKid {
            card(for: kid)
        }
    }

    private func card(for kid: FamilyKidProfile) -> some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            // With more than one kid the switcher chips already name them,
            // so the title says "Kids" rather than repeating the selected name.
            HubSectionCard(icon: "heart.fill", title: eligibleKids.count > 1 ? "Kids" : displayName(kid), tint: HubColor.sage) {
                kidDetailButton(kid, now: context.date)
            } content: {
                VStack(alignment: .leading, spacing: HubSpace.l) {
                    if eligibleKids.count > 1 {
                        childPicker
                    }
                    feedClock(kid, now: context.date)
                    HomeBabyDayStrip(
                        feeds: feedEvents(for: kid).map(\.start),
                        diapers: diaperEvents(for: kid).map(\.start),
                        sleeps: daySleeps(kid, now: context.date),
                        now: context.date,
                        calendar: jack.calendar
                    )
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
        .sheet(isPresented: $showingFeedSheet) { FeedLogEditorSheet().environment(\.hubSectionStyle, .card) }
        .sheet(isPresented: $showingFeedAmountSheet) {
            QuickFeedAmountSheet(
                kid: kid,
                lastFeed: feedEvents(for: kid).max(by: { $0.start < $1.start }),
                preferBreastTab: nursingTimer.session != nil
            ) { kidID, startedAt, fields in
                quickLogFeedAmount(kidID: kidID, startedAt: startedAt, fields: fields)
            }
            .environment(\.hubSectionStyle, .card)
        }
        .sheet(item: $diaperEditorLaunch) { launch in
            DiaperLogEditorSheet(
                existing: launch.existing,
                initialKind: launch.initialKind,
                startDetailsExpanded: launch.startDetailsExpanded
            )
            .environment(\.hubSectionStyle, .card)
        }
        .sheet(isPresented: $showingSleepSheet) { SleepLogEditorSheet().environment(\.hubSectionStyle, .card) }
        .hubAnimation(Motion.standard, value: pendingUndo != nil, fadeWhenReduced: true)
    }

    private func displayName(_ kid: FamilyKidProfile) -> String {
        kid.name.nilIfBlank ?? "Child"
    }

    // MARK: - Status summary

    /// Age plus a chevron beside the card title; opens the kid's detail.
    /// (Dec 5 refinement: the separate fed/diaper/sleep lines that used to
    /// sit here repeated exactly what the three columns below show, so the
    /// columns now carry it once — including "since <time>" for sleep.)
    private func kidDetailButton(_ kid: FamilyKidProfile, now: Date) -> some View {
        Button {
            openKidDetail(kid)
        } label: {
            HStack(spacing: 4) {
                if let birthday = kid.birthday, let age = HearthAgeStamp.text(birthday: birthday, now: now, calendar: jack.calendar) {
                    Text(age)
                        .font(.subheadline)
                        .foregroundStyle(HubColor.textSecondary)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HubColor.textTertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(displayName(kid)) details")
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

    /// "since 11:58 PM" under the sleep column; nil before any sleep is logged.
    private func sleepSinceText(_ kid: FamilyKidProfile) -> String? {
        if let active = nativeLog.activeSleep(forKidID: kid.id) {
            return "since \(timeLabel(active.start))"
        }
        if let lastEnd = sleepEvents(for: kid).max(by: { $0.end < $1.end })?.end {
            return "since \(timeLabel(lastEnd))"
        }
        return nil
    }

    private func sleepSystemImage(_ kid: FamilyKidProfile) -> String {
        nativeLog.activeSleep(forKidID: kid.id) != nil ? "moon.zzz.fill" : "sun.max.fill"
    }

    private func timeLabel(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// Logged sleeps plus the one in progress (running to now).
    private func daySleeps(_ kid: FamilyKidProfile, now: Date) -> [HomeTimeSpan] {
        var spans = sleepEvents(for: kid).map { HomeTimeSpan(start: $0.start, end: $0.end) }
        if let active = nativeLog.activeSleep(forKidID: kid.id) {
            spans.append(HomeTimeSpan(start: active.start, end: now))
        }
        return spans
    }

    // MARK: - Feed clock (round 5)

    /// Oura-style ring: time since the last feed filling toward the next
    /// feed estimate, with the estimates (or the last feed time) beside it.
    /// Tapping opens the kid's detail.
    @ViewBuilder
    private func feedClock(_ kid: FamilyKidProfile, now: Date) -> some View {
        let last = feedEvents(for: kid).max(by: { $0.start < $1.start })?.start
        let isFirst = familyProfile.isFirstKid(kid.id)
        let nextFeed = isFirst ? firstKidNextFeed : nil
        let nextNap = isFirst ? firstKidNextNap : nil
        Button {
            openKidDetail(kid)
        } label: {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: HubSpace.l) {
                        HomeFeedRing(lastFeed: last, nextFeed: nextFeed?.time, now: now, diameter: min(feedRingSize, 200))
                        clockFacts(last: last, nextFeed: nextFeed, nextNap: nextNap)
                    }
                } else {
                    HStack(alignment: .center, spacing: HubSpace.l) {
                        HomeFeedRing(lastFeed: last, nextFeed: nextFeed?.time, now: now, diameter: min(feedRingSize, 172))
                        clockFacts(last: last, nextFeed: nextFeed, nextNap: nextNap)
                        Spacer(minLength: 0)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func clockFacts(last: Date?, nextFeed: JackNextFeedEstimate?, nextNap: JackNextNapEstimate?) -> some View {
        VStack(alignment: .leading, spacing: HubSpace.m) {
            if let nextFeed {
                clockFact(label: "Next feed", value: "~\(nextFeed.timeText)", detail: nextFeed.countdownText)
            } else if let last {
                clockFact(label: "Last feed", value: timeLabel(last), detail: nil)
            }
            if let nextNap {
                clockFact(label: "Next nap", value: nextNap.rangeText, detail: nil)
            }
        }
    }

    private func clockFact(label: String, value: String, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .tracking(1)
                .foregroundStyle(HubColor.textSecondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(HubColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(HubColor.homeAccent)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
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
    /// Three borderless columns split by hairlines (rows at accessibility
    /// sizes) — the card is the only surface; tap logs, long press opens the
    /// full editor, exactly as before.
    @ViewBuilder
    private func actionRow(_ kid: FamilyKidProfile, now: Date) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                feedTile(kid, now: now)
                Divider()
                sleepTile(kid)
                Divider()
                diaperTile(kid, now: now)
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                feedTile(kid, now: now)
                Divider()
                sleepTile(kid)
                Divider()
                diaperTile(kid, now: now)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func feedTile(_ kid: FamilyKidProfile, now: Date) -> some View {
        SageTile(systemImage: "fork.knife", title: "Feed", tint: HubColor.amber, style: .stat, action: {
            showingFeedAmountSheet = true
        }) {
            if let last = feedEvents(for: kid).max(by: { $0.start < $1.start }) {
                Text(JackSummary.shortTimeSince(from: last.start, to: now))
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("No feed yet")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HubColor.muted)
            }
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                selectChild(id: kid.id)
                showingFeedSheet = true
            }
        )
        .accessibilityHint("Long press for more feed options")
        .accessibilityIdentifier("home-log-feed")
    }

    private func sleepTile(_ kid: FamilyKidProfile) -> some View {
        let isAsleep = nativeLog.activeSleep(forKidID: kid.id) != nil
        return SageTile(
            systemImage: isAsleep ? "moon.zzz.fill" : "sun.max.fill",
            title: "Sleep",
            tint: HubColor.sage,
            style: .stat,
            action: { toggleSleep(kid) }
        ) {
            VStack(alignment: .leading, spacing: 2) {
                Text(isAsleep ? "Asleep" : "Awake")
                    .font(.title3.weight(.semibold))
                if let since = sleepSinceText(kid) {
                    Text(since)
                        .font(.footnote)
                        .foregroundStyle(HubColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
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
            subtitle: diaperSubtitle(kid, now: now),
            detail: nil,
            style: .stat,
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

    private func diaperSubtitle(_ kid: FamilyKidProfile, now: Date) -> String {
        guard let last = diaperEvents(for: kid).max(by: { $0.start < $1.start }) else {
            return "No diaper yet"
        }
        return JackSummary.shortTimeSince(from: last.start, to: now)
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
