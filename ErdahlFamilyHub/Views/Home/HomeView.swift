import SwiftUI
import UIKit

struct HomeView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(JackStore.self) private var jack
    @Environment(HubSettings.self) private var settings
    @Environment(HubNavigation.self) private var navigation
    @Environment(TaskNotificationScheduler.self) private var notifications
    @Environment(WeatherStore.self) private var weather
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(OnDutyShiftStore.self) private var onDutyShift
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var quickAddText = ""
    @State private var quickAddKind: QuickAddKind = .grocery
    @State private var quickAddConfirmation: String?
    @FocusState private var quickAddFocused: Bool
    @State private var selectedWeekDay = Calendar.current.startOfDay(for: Date())
    @State private var showingHandoff = false
    @State private var showingOnDutyShift = false
    @State private var showingSettings = false
    @State private var showPredictionsPaywall = false
    /// Last-known Home snapshot, loaded instantly on open so the glanceable
    /// cards don't sit empty while Reminders/Calendar/Kids tracking reload.
    /// Cleared field by field as each live store finishes loading.
    @State private var cache: HomeSnapshot?
    /// Mental load and the week outlook aren't needed for first paint, so
    /// they're held back briefly to keep the initial render fast.
    @State private var showDeferredSections = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    // Greeting + weather over hills/sun: one glanceable unit
                    // at the top, now in the same Sage system as every other
                    // tab — this was the one screen the redesign skipped
                    // before, which is why TestFlight 7801 still read as
                    // "lots of red" even on tabs that already had hills.
                    VStack(alignment: .leading, spacing: 12) {
                        header
                        weatherStatusCard
                    }
                    .coachAnchor("home.weather")

                    // Baby status: HearthNowCard's own last-fed/diaper/sleep
                    // readout plus the separate next-feed estimate.
                    VStack(alignment: .leading, spacing: 12) {
                        onDutyBanner
                        HearthNowCard()
                            .coachAnchor("home.hero")
                        if showsFirstKidNextFeed {
                            if entitlements.isUnlocked(.predictions) {
                                if let nextFeed = jack.summary?.nextFeed {
                                    nextFeedCard(text: nextFeed.displayText)
                                } else if jack.summary == nil, let text = cache?.babyNextFeedText {
                                    nextFeedCard(text: text)
                                }
                                if let nextNap = jack.summary?.nextNap {
                                    nextNapCard(text: nextNap.displayText)
                                } else if jack.summary == nil, let text = cache?.babyNextNapText {
                                    nextNapCard(text: text)
                                }
                            } else {
                                if jack.summary?.nextFeed != nil {
                                    nextFeedLockedCard
                                }
                                if jack.summary?.nextNap != nil {
                                    nextNapLockedCard
                                }
                            }
                        }
                    }

                    // Most urgent/actionable item, then the full day.
                    upNextCard

                    if showsTodayTimeline {
                        todayTimelineSection
                    }

                    if reminders.access == .granted && reminders.hasLoaded {
                        groceriesSummaryCard
                    }

                    if reminders.access == .granted && reminders.hasLoaded {
                        quickAddCard
                    }

                    // Looking ahead: tonight's split, then the week.
                    VStack(alignment: .leading, spacing: 12) {
                        TonightPlanCard()
                        if showDeferredSections, !weekEvents.isEmpty || !weekTasksDue.isEmpty {
                            weekOutlookCard
                        }
                    }

                    sundayDigestCard

                    // Household meta/reflective stats, lowest urgency.
                    VStack(alignment: .leading, spacing: 12) {
                        if !statTiles.isEmpty {
                            statRow
                        }
                        if showDeferredSections {
                            MentalLoadBalanceCard()
                        }
                    }

                    // One-time setup nudge; stays out of the way once dismissed.
                    if settings.householdPerson == nil {
                        identityCard
                    }
                }
                .padding(16)
                .hubReadableWidth()
            }
            // The floating `SageTabBar`'s own `safeAreaInset` (applied in
            // `RootTabView`'s `SageTabBarInset`, outside this view's own
            // `NavigationStack`) doesn't reliably reach this `ScrollView`'s
            // viewport — on iPhone SE and at larger Dynamic Type sizes the
            // last card/row still rendered underneath the bar on first
            // paint, not just after scrolling to the end. Reserving the
            // clearance directly on the `ScrollView` itself guarantees it
            // regardless of whether the ancestor inset propagates, and
            // replaces the old trailing `SageBottomSpacer` row (which only
            // helped once you'd scrolled all the way down) rather than
            // stacking on top of it.
            .sageTabBarClearance()
            .background(HubBackground())
            .sageBrandToolbar(title: "Home")
            .toolbar {
                // Overflow only here. The Settings gear comes from
                // `.hubSettings(isPresented:)` below so it is the
                // rightmost item in its own glass group on every tab
                // (TestFlight 27101). Keep this menu to one visible
                // trailing control — a 3rd+ item still gets collapsed
                // by the system into a plain "…" that renders blank
                // for custom `SageToolbarIcon` labels (TestFlight 8301
                // item 6).
                ToolbarItem(id: "home.more", placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showingOnDutyShift = true
                        } label: {
                            Label("On-duty shift", systemImage: "moon.stars.fill")
                        }
                        Button {
                            showingHandoff = true
                        } label: {
                            Label("Hand off", systemImage: "arrow.left.arrow.right.circle")
                        }
                    } label: {
                        SageToolbarIcon(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More")
                }
            }
            .sheet(isPresented: $showingHandoff) {
                HandoffView()
            }
            .sheet(isPresented: $showingOnDutyShift) {
                OnDutyShiftSheet()
            }
            .sheet(isPresented: $showPredictionsPaywall) {
                PaywallView()
            }
            .hubSettings(isPresented: $showingSettings)
            .onChange(of: navigation.pendingOpenScreen) { _, _ in
                consumePendingOpenScreen()
            }
            .onAppear {
                consumePendingOpenScreen()
            }
            .refreshable {
                async let remindersRefresh: Void = reminders.refresh()
                async let jackRefresh: Void = jack.refreshIfSignedIn()
                schedule.reloadAnchor()
                weather.start()
                _ = await (remindersRefresh, jackRefresh)
                persistSnapshot()
            }
        }
        .task {
            cache = HomeSnapshotCache.load()
            // Each section loads independently and renders as soon as its
            // own store finishes — none of them wait on the slowest. The
            // deferred-section reveal runs on its own short timer rather
            // than waiting on Reminders/Calendar, so it tracks first paint
            // instead of the data load.
            async let remindersPrep: Void = reminders.prepare()
            async let schedulePrep: Void = schedule.prepare()
            async let deferredReveal: Void = revealDeferredSections()
            weather.start()
            _ = await (remindersPrep, schedulePrep, deferredReveal)
            persistSnapshot()
        }
    }

    // MARK: - Snapshot cache

    /// Briefly yields so the first paint (weather, baby status, up next,
    /// today) lands before the lower-priority mental-load and week-outlook
    /// cards do their own work.
    private func revealDeferredSections() async {
        guard !showDeferredSections else { return }
        try? await Task.sleep(for: .milliseconds(50))
        showDeferredSections = true
    }

    /// Saves a fresh snapshot once Reminders and Calendar have both loaded
    /// for real, so the next cold launch has something current to show
    /// immediately instead of the previous session's data.
    private func persistSnapshot() {
        guard reminders.hasLoaded, schedule.hasLoaded else { return }
        let snapshot = HomeSnapshot(
            updatedAt: Date(),
            nextEvent: nextEvent.map {
                HomeSnapshot.Event(title: $0.displayTitle, start: $0.start, end: $0.end, isAllDay: $0.isAllDay)
            },
            mostUrgentTask: mostUrgentTask.map {
                HomeSnapshot.Task(title: $0.displayTitle, isOverdue: $0.isOverdue, dueDescription: $0.dueDescription)
            },
            overdueCount: reminders.overdueCount,
            dueTodayCount: dueTodayCount,
            groceryCount: openGroceries.count,
            babyNextFeedText: (showsFirstKidNextFeed && entitlements.isUnlocked(.predictions)) ? jack.summary?.nextFeed?.displayText : nil,
            babyNextNapText: (showsFirstKidNextFeed && entitlements.isUnlocked(.predictions)) ? jack.summary?.nextNap?.displayText : nil
        )
        cache = snapshot
        HomeSnapshotCache.save(snapshot)
    }

    // MARK: - Header

    /// Hills + sun behind the greeting, matching every other tab's header.
    /// The sun used to sit inline between the greeting and the weather
    /// readout, which put three flexible things in one `HStack` — on a
    /// narrow phone or in front of a long greeting, the weather column lost
    /// the width fight and wrapped mid-number ("5" / "0°"). The sun now
    /// lives in `SageHillsHeader`'s own top-trailing spot (same as every
    /// other tab), leaving the top row a clean two-up split: greeting
    /// (flexible) and weather (fixed to its own content width, never
    /// compressed).
    private var header: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(greeting)
                        .font(.largeTitle.weight(.bold))
                        .fontDesign(.serif)
                        .foregroundStyle(HubColor.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    Text(Date.now, format: .dateTime.weekday(.wide).month(.wide).day())
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HubColor.muted)
                }
                .layoutPriority(1)
                Spacer(minLength: 8)
                if let snapshot = weather.snapshot {
                    weatherSummary(snapshot)
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 4)
            // The horizon band below the greeting, tucked slightly under
            // the text block's bottom edge so it reads as one sky.
            SageHillsHeader(height: 84)
                .padding(.top, -8)
        }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let base: String
        switch hour {
        case 0..<12: base = "Good morning"
        case 12..<17: base = "Good afternoon"
        default: base = "Good evening"
        }
        guard let person = settings.householdPerson else { return base }
        let name = person.name(in: familyProfile.profile?.adults ?? [])
        guard name != "Someone" else { return base }
        return "\(base), \(name)"
    }

    /// Ticks on its own so the banner disappears within half a minute of
    /// the shift's `end`, rather than only on the next unrelated re-render.
    @ViewBuilder
    private var onDutyBanner: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            if let shift = onDutyShift.activeShift(at: context.date) {
                OnDutyShiftBanner(shift: shift) { showingOnDutyShift = true }
            }
        }
    }

    private var identityCard: some View {
        HubSectionCard(icon: "person.fill.questionmark", title: "Welcome", tint: .accentColor) {
            HouseholdIdentityPrompt(adults: familyProfile.profile?.adults ?? [], message: "Who uses this phone?") { person in
                Task {
                    await notifications.choosePerson(person, settings: settings, reminders: reminders)
                }
            }
        }
    }

    // MARK: - Weather

    /// Compact temp/high-low readout shown next to the greeting once a
    /// snapshot has loaded, with the Apple Weather attribution WeatherKit's
    /// terms require. Every line is pinned to one line and `fixedSize` to
    /// its own ideal width — sharing the header `HStack` with the greeting
    /// used to let the greeting's `Spacer` squeeze this column below its
    /// content width, wrapping "50°" into "5" / "0°" and overlapping the
    /// H/L line. `minimumScaleFactor` is the fallback for a narrow phone at
    /// a large Dynamic Type size instead of ever wrapping again.
    private func weatherSummary(_ snapshot: WeatherStore.Snapshot) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(spacing: 6) {
                // Multicolor keeps the sun/cloud colors; the explicit ink
                // style fills the symbol's non-colored layers (moon, stars,
                // cloud outlines) so they stay visible on the dark canvas
                // instead of defaulting to a dim inherited tint.
                Image(systemName: snapshot.symbolName)
                    .font(.title3)
                    .symbolRenderingMode(.multicolor)
                    .foregroundStyle(HubColor.ink)
                Text(snapshot.temperature)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(HubColor.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            HStack(spacing: 6) {
                Text("H:\(snapshot.high)")
                Text("L:\(snapshot.low)")
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(HubColor.muted)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Link("Weather", destination: weatherAttributionURL)
                .font(.caption2)
                .foregroundStyle(HubColor.muted)
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// Compact Hearth-styled status card, shown above `HearthNowCard` only
    /// while weather is loading or has no usable snapshot, so the Home
    /// screen never just silently drops the weather feature.
    @ViewBuilder
    private var weatherStatusCard: some View {
        if weather.snapshot == nil {
            HubSectionCard(icon: "cloud.sun.fill", title: "Weather", tint: HubColor.dustyBlue) {
                weatherStatusContent
            }
        }
    }

    @ViewBuilder
    private var weatherStatusContent: some View {
        if weather.isLoading {
            HStack(spacing: 10) {
                ProgressView()
                Text("Checking weather…")
                    .font(.subheadline)
                    .foregroundStyle(HubColor.textSecondary)
            }
        } else if weather.failure == .locationDenied {
            VStack(alignment: .leading, spacing: 10) {
                Text("Turn on Location for BrightDoor to see weather")
                    .font(.subheadline)
                    .foregroundStyle(HubColor.textSecondary)
                Button("Open Settings", action: openLocationSettings)
                    .font(.subheadline.weight(.semibold))
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("Weather unavailable right now")
                    .font(.subheadline)
                    .foregroundStyle(HubColor.textSecondary)
                Button("Retry") { weather.retry() }
                    .font(.subheadline.weight(.semibold))
            }
        }
    }

    private func openLocationSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private var weatherAttributionURL: URL {
        URL(string: "https://weatherkit.apple.com/legal-attribution.html")!
    }

    // MARK: - Quick add

    fileprivate enum QuickAddKind: String {
        case grocery
        case todo
    }

    private var quickAddCard: some View {
        HubSectionCard(icon: "plus.circle.fill", title: "Quick Add", tint: HubColor.sectionHome) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Picker("Add to", selection: $quickAddKind) {
                        Text("Grocery").tag(QuickAddKind.grocery)
                        Text("To-do").tag(QuickAddKind.todo)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 200)
                    Spacer()
                    if let quickAddConfirmation {
                        Label(quickAddConfirmation, systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(HubColor.sage)
                            .transition(.opacity)
                    }
                }
                HStack(spacing: 12) {
                    TextField(quickAddPrompt, text: $quickAddText)
                        .textFieldStyle(.plain)
                        .focused($quickAddFocused)
                        .submitLabel(.done)
                        .onSubmit(submitQuickAdd)
                    Button(action: submitQuickAdd) {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .symbolRenderingMode(.hierarchical)
                    }
                    .disabled(quickAddText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Add item")
                }
            }
            .hubAnimation(Motion.standard, value: quickAddConfirmation, fadeWhenReduced: true)
        }
    }

    private var quickAddPrompt: String {
        quickAddKind == .grocery ? "Add a grocery item" : "Add a to-do"
    }

    private var quickAddTodoBucket: ReminderBucket {
        reminders.resolvedHouse?.allowsModifications == true ? .house : .tasks
    }

    private func submitQuickAdd() {
        let title = quickAddText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let kind = quickAddKind
        quickAddText = ""
        Haptics.tap()
        Task {
            do {
                switch kind {
                case .grocery:
                    try await reminders.addGrocery(title: title)
                case .todo:
                    var draft = TodoDraft.create(bucket: quickAddTodoBucket)
                    draft.title = title
                    try await reminders.saveTodo(draft)
                }
                showQuickAddConfirmation(for: kind)
            } catch {
                quickAddText = title
                reminders.report(error)
            }
        }
    }

    private func showQuickAddConfirmation(for kind: QuickAddKind) {
        let message = kind == .grocery ? "Added to Groceries" : "Added to To-Dos"
        quickAddConfirmation = message
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if quickAddConfirmation == message {
                quickAddConfirmation = nil
            }
        }
    }

    // MARK: - Up next

    @ViewBuilder
    private var upNextCard: some View {
        if let item = upNextItem {
            UpNextHeroCard(item: item) {
                switch item {
                case .event:
                    navigation.tab = .schedule
                case .task:
                    navigation.tab = .todos
                }
            }
        }
    }

    /// Display-ready rather than the raw `CalendarEventItem`/`ReminderItem`,
    /// so a cached snapshot from before those stores finished loading can
    /// stand in using the exact same card.
    fileprivate enum UpNextItem {
        case event(title: String, subtitle: String)
        case task(title: String, subtitle: String, isOverdue: Bool)
    }

    private var upNextItem: UpNextItem? {
        if let event = nextEvent {
            return .event(title: event.displayTitle, subtitle: event.isAllDay ? "All day" : shortTime(event))
        }
        if let task = mostUrgentTask {
            return .task(title: task.displayTitle, subtitle: task.dueDescription ?? "No due date", isOverdue: task.isOverdue)
        }
        // Stores haven't loaded for real yet — fall back to the last snapshot.
        guard !schedule.hasLoaded || !reminders.hasLoaded, let cache else { return nil }
        if let cachedEvent = cache.nextEvent {
            return .event(
                title: cachedEvent.title,
                subtitle: cachedEvent.isAllDay ? "All day" : cachedEvent.start.formatted(date: .omitted, time: .shortened)
            )
        }
        if let cachedTask = cache.mostUrgentTask {
            return .task(title: cachedTask.title, subtitle: cachedTask.dueDescription ?? "No due date", isOverdue: cachedTask.isOverdue)
        }
        return nil
    }

    private var nextEvent: CalendarEventItem? {
        guard schedule.access == .granted, schedule.hasLoaded else { return nil }
        let now = Date()
        let calendar = Calendar.current
        return schedule.comingUp.first { event in
            event.isAllDay ? calendar.isDateInToday(event.start) : event.end >= now
        }
    }

    private var mostUrgentTask: ReminderItem? {
        guard reminders.access == .granted, reminders.hasLoaded else { return nil }
        let candidates = reminders.todos.filter { !$0.isCompleted && ($0.isOverdue || isDueToday($0)) }
        return candidates.sortedForTodos().first
    }

    private func isDueToday(_ item: ReminderItem) -> Bool {
        guard let due = item.dueDate else { return false }
        return Calendar.current.isDateInToday(due)
    }

    // MARK: - Stat tiles

    private struct StatTileModel: Identifiable {
        var id: String
        var systemImage: String
        var tint: Color
        var value: String
        var label: String
        /// True while this count still reflects the previous session's
        /// cached snapshot rather than a real load — `StatTileView` shows
        /// it redacted so a stale number never reads as the current one.
        var isPlaceholder: Bool = false
    }

    private var statTiles: [StatTileModel] {
        guard reminders.access == .granted else { return [] }
        // Access itself is known synchronously (no network/EventKit fetch
        // involved), so while the real counts are still loading, the row
        // still reserves its place using the last cached numbers — just
        // redacted (see `isPlaceholder`) rather than shown as final, so a
        // stale count never flashes as if it were live.
        let isPlaceholder = !reminders.hasLoaded
        let overdue = reminders.hasLoaded ? reminders.overdueCount : (cache?.overdueCount ?? reminders.overdueCount)
        let dueToday = reminders.hasLoaded ? dueTodayCount : (cache?.dueTodayCount ?? dueTodayCount)
        let groceries = reminders.hasLoaded ? openGroceries.count : (cache?.groceryCount ?? openGroceries.count)
        var tiles: [StatTileModel] = []
        tiles.append(
            StatTileModel(
                id: "overdue",
                systemImage: "exclamationmark.triangle.fill",
                // Amber, not red — overdue means "needs attention," not a
                // destructive/alarm state, per the app-wide color rule.
                tint: overdue == 0 ? Color.secondary : HubColor.amber,
                value: "\(overdue)",
                label: "Overdue",
                isPlaceholder: isPlaceholder
            )
        )
        tiles.append(
            StatTileModel(
                id: "dueToday",
                systemImage: "calendar.badge.clock",
                tint: HubColor.sectionTodos,
                value: "\(dueToday)",
                label: "Due today",
                isPlaceholder: isPlaceholder
            )
        )
        tiles.append(
            StatTileModel(
                id: "groceries",
                systemImage: "cart.fill",
                tint: HubColor.sectionGroceries,
                value: "\(groceries)",
                label: "Groceries",
                isPlaceholder: isPlaceholder
            )
        )
        // No "last fed" tile here — `HearthNowCard`, right above this group,
        // already shows that prominently; repeating it would be a true
        // duplicate rather than a different cut of the same data.
        return tiles
    }

    private var openTodos: [ReminderItem] {
        reminders.todos.filter { !$0.isCompleted }
    }

    private var openGroceries: [ReminderItem] {
        reminders.groceryItems.filter { !$0.isCompleted }
    }

    private var dueTodayCount: Int {
        openTodos.filter(isDueToday).count
    }

    private var statRow: some View {
        HubSectionCard(icon: "chart.bar.fill", title: "At a Glance", tint: HubColor.sectionFamily) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(statTiles) { tile in
                        StatTileView(tile: tile) { tab in
                            navigation.tab = tab
                        }
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    private struct StatTileView: View {
        var tile: StatTileModel
        var onSelect: (HubTab) -> Void

        private var destinationTab: HubTab {
            tile.id == "groceries" ? .groceries : .todos
        }

        var body: some View {
            Button {
                onSelect(destinationTab)
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: tile.systemImage)
                        .font(.title3.weight(.semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(tile.tint)
                    Text(tile.value)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .redacted(reason: tile.isPlaceholder ? .placeholder : [])
                    Text(tile.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .frame(width: 108, alignment: .leading)
                .hearthCard()
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [tile.tint.opacity(0.14), .clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(HomePressableStyle())
        }
    }

    private func nextFeedCard(text: String) -> some View {
        Button {
            navigation.tab = .kids
        } label: {
            HubSectionCard(icon: "fork.knife", title: familyProfile.kidName, tint: HubColor.jordyn) {
                HStack(spacing: 12) {
                    Text(text)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HubColor.textTertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    /// Compact, one-line locked teaser shown in place of `nextFeedCard` when
    /// `.predictions` isn't unlocked — same `HubSectionCard` shell as the
    /// unlocked version, just with a lock instead of the estimate.
    private var nextFeedLockedCard: some View {
        Button {
            showPredictionsPaywall = true
        } label: {
            HubSectionCard(icon: "fork.knife", title: familyProfile.kidName, tint: HubColor.jordyn) {
                HStack(spacing: 12) {
                    Text("Next feed prediction — BrightDoor Premium")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "lock.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HubColor.textTertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    /// `nextFeedCard`'s sibling for the predicted next nap window — same
    /// shell, a moon icon instead of a fork, and taps through to Kids too.
    private func nextNapCard(text: String) -> some View {
        Button {
            navigation.tab = .kids
        } label: {
            HubSectionCard(icon: "moon.zzz.fill", title: familyProfile.kidName, tint: HubColor.jordyn) {
                HStack(spacing: 12) {
                    Text(text)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HubColor.textTertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    /// `nextFeedLockedCard`'s sibling for the nap prediction.
    private var nextNapLockedCard: some View {
        Button {
            showPredictionsPaywall = true
        } label: {
            HubSectionCard(icon: "moon.zzz.fill", title: familyProfile.kidName, tint: HubColor.jordyn) {
                HStack(spacing: 12) {
                    Text("Next nap prediction — BrightDoor Premium")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "lock.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HubColor.textTertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Today timeline

    private func toggleTask(_ item: ReminderItem) {
        Haptics.tap()
        Task {
            do { try await reminders.setCompleted(true, id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private var todayEvents: [CalendarEventItem] {
        guard schedule.access == .granted, schedule.hasLoaded else { return [] }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return schedule.comingUp
            .filter { $0.occurs(on: today, calendar: calendar) }
            .sorted { lhs, rhs in
                if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay && !rhs.isAllDay }
                if lhs.start != rhs.start { return lhs.start < rhs.start }
                return lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle) == .orderedAscending
            }
    }

    private var babyTodayEntries: [JackTimelineEntry] {
        guard showsFirstKidNextFeed else { return [] }
        return (jack.summary?.recent ?? []).filter { Calendar.current.isDateInToday($0.start) }
    }

    /// `jack` only ever tracks the family's first kid (`familyProfile.firstKidID`),
    /// so `jack.summary`'s next-feed estimate and recent timeline only apply
    /// while that kid is the one selected on the Kids tab — otherwise
    /// they'd show the first kid's prediction under a different kid's name.
    private var showsFirstKidNextFeed: Bool {
        familyProfile.isFirstKid(familyProfile.selectedKidID)
    }

    private var tasksDueToday: [ReminderItem] {
        openTodos.filter { $0.isOverdue || isDueToday($0) }
    }

    private func completedToday(_ items: [ReminderItem]) -> [ReminderItem] {
        items.filter { $0.isCompleted && $0.completionDate.map(Calendar.current.isDateInToday) == true }
    }

    private var showsTodayTimeline: Bool {
        (reminders.access == .granted && reminders.hasLoaded)
            || (schedule.access == .granted && schedule.hasLoaded)
            || !babyTodayEntries.isEmpty
    }

    private var todayTimelineItems: [TodayTimelineItem] {
        var items: [TodayTimelineItem] = []
        items += babyTodayEntries.map { .babyEvent($0) }
        items += todayEvents.map { .event($0) }
        items += tasksDueToday.map { .task($0) }
        items += completedToday(reminders.todos).map { .task($0) }
        return items
    }

    private var todayTimelineSection: some View {
        TodayTimelineSection(
            items: todayTimelineItems,
            now: Date(),
            onToggleReminder: toggleTask,
            onSelectEvent: { navigation.tab = .schedule },
            onSelectBaby: { navigation.tab = .kids },
            onSelectTask: { navigation.tab = .todos }
        )
    }

    /// Compact count + item-name preview; tap opens the Groceries tab.
    /// Shown even when the list is empty so "All stocked up" is visible.
    private var groceriesSummaryCard: some View {
        let summary = HomeGrocerySummary.make(from: openGroceries)
        return Button {
            navigation.tab = .groceries
        } label: {
            HubSectionCard(icon: "cart.fill", title: "Groceries", tint: HubColor.sectionGroceries) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(summary.countLabel)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .hubNumericText()
                            .hubAnimation(Motion.standard, value: summary.neededCount)
                        if let preview = summary.previewText {
                            Text(preview)
                                .font(.subheadline)
                                .foregroundStyle(HubColor.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HubColor.textTertiary)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(summary.accessibilityLabel)
        .accessibilityHint("Opens Groceries")
        .accessibilityAddTraits(.isButton)
    }

    private func shortTime(_ event: CalendarEventItem) -> String {
        if event.isAllDay { return "All day" }
        return event.start.formatted(date: .omitted, time: .shortened)
    }

    // MARK: - This week outlook

    /// Events through the next six days. `CalendarStore` already loads this horizon.
    private var weekEvents: [CalendarEventItem] {
        guard schedule.access == .granted, schedule.hasLoaded else { return [] }
        return schedule.comingUp
    }

    private var weekEnd: Date {
        let today = Calendar.current.startOfDay(for: Date())
        return Calendar.current.date(byAdding: .day, value: 7, to: today) ?? today
    }

    private var weekTasksDue: [ReminderItem] {
        guard reminders.access == .granted, reminders.hasLoaded else { return [] }
        let today = Calendar.current.startOfDay(for: Date())
        let end = weekEnd
        return openTodos.filter { item in
            guard let due = item.dueDate else { return false }
            return due >= today && due < end
        }
    }

    /// The 7 days shown in the strip, starting today.
    private var weekDays: [Date] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    private func events(on day: Date) -> [CalendarEventItem] {
        let calendar = Calendar.current
        return weekEvents
            .filter { $0.occurs(on: day, calendar: calendar) }
            .sorted { lhs, rhs in
                if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay && !rhs.isAllDay }
                if lhs.start != rhs.start { return lhs.start < rhs.start }
                return lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle) == .orderedAscending
            }
    }

    private func tasks(on day: Date) -> [ReminderItem] {
        let calendar = Calendar.current
        return weekTasksDue.filter { item in
            guard let due = item.dueDate else { return false }
            return calendar.isDate(due, inSameDayAs: day)
        }
    }

    private var weekOutlookCard: some View {
        HubSectionCard(icon: "calendar.badge.clock", title: "This week", tint: HubColor.sectionSchedule) {
            Button {
                navigation.tab = .schedule
            } label: {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(HubColor.textTertiary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("See full schedule")
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    ForEach(weekDays, id: \.self) { day in
                        WeekDayChip(
                            day: day,
                            isToday: Calendar.current.isDateInToday(day),
                            isSelected: Calendar.current.isDate(day, inSameDayAs: selectedWeekDay),
                            eventCount: events(on: day).count,
                            taskCount: tasks(on: day).count
                        ) {
                            hubWithAnimation(Motion.snappy, reduceMotion: reduceMotion) { selectedWeekDay = day }
                        }
                    }
                }
                Divider()
                selectedWeekDayDetail
            }
        }
    }

    @ViewBuilder
    private var selectedWeekDayDetail: some View {
        let dayEvents = events(on: selectedWeekDay)
        let dayTasks = tasks(on: selectedWeekDay)
        if dayEvents.isEmpty && dayTasks.isEmpty {
            Text(Calendar.current.isDateInToday(selectedWeekDay) ? "Nothing today 🎉" : "Nothing that day")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(dayEvents) { event in
                    HStack(spacing: 10) {
                        Text(shortTime(event))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 64, alignment: .leading)
                        Text(event.displayTitle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                ForEach(dayTasks) { item in
                    HStack(spacing: 10) {
                        Image(systemName: "checklist")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HubColor.sectionTodos)
                            .frame(width: 20, alignment: .leading)
                        Text(item.displayTitle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    // MARK: - Sunday digest

    /// A quiet row every day, promoted to a slightly bigger callout on
    /// Sunday itself (when the notification also fires) so it's easy to
    /// find right when it's most relevant, without taking over Home the
    /// rest of the week.
    private var sundayDigestCard: some View {
        Button {
            navigation.showWeeklyReview = true
        } label: {
            HubSectionCard(icon: "sparkles.rectangle.stack.fill", title: "Sunday digest", tint: HubColor.sectionFamily) {
                HStack(spacing: 12) {
                    Text(isSunday ? "This week, wrapped — ready to read" : "See last week's recap and what's next")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HubColor.textTertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var isSunday: Bool {
        Calendar.current.component(.weekday, from: Date()) == 1
    }

    private func consumePendingOpenScreen() {
        guard navigation.pendingOpenScreen == .settings else { return }
        showingSettings = true
        navigation.pendingOpenScreen = nil
    }
}

private struct WeekDayChip: View {
    var day: Date
    var isToday: Bool
    var isSelected: Bool
    var eventCount: Int
    var taskCount: Int
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(day, format: .dateTime.weekday(.narrow))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(isSelected ? .white : .secondary)
                Text(day, format: .dateTime.day())
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(isSelected ? .white : (isToday ? Color.accentColor : .primary))
                HStack(spacing: 3) {
                    if eventCount > 0 {
                        Circle()
                            .fill(isSelected ? Color.white : HubColor.sectionSchedule)
                            .frame(width: 5, height: 5)
                    }
                    if taskCount > 0 {
                        Circle()
                            .fill(isSelected ? Color.white : HubColor.sectionTodos)
                            .frame(width: 5, height: 5)
                    }
                }
                .frame(height: 6)
            }
            .frame(width: 38, height: 54)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected ? Color.accentColor : (isToday ? Color.accentColor.opacity(0.14) : Color.clear))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        var parts = [day.formatted(.dateTime.weekday(.wide).day())]
        if eventCount > 0 { parts.append("\(eventCount) event\(eventCount == 1 ? "" : "s")") }
        if taskCount > 0 { parts.append("\(taskCount) task\(taskCount == 1 ? "" : "s") due") }
        return parts.joined(separator: ", ")
    }
}

/// Home's one hero (per the tab hierarchy rule): the next event or most
/// urgent task, in the same sage gradient every other tab's hero card
/// uses — was a terracotta-to-red gradient (red for an event, an even
/// redder red for an overdue task), the single biggest "lots of red"
/// complaint in the 7801 feedback. An overdue task still reads as
/// needing attention via its amber kicker text, not by turning the whole
/// card red/terracotta.
private struct UpNextHeroCard: View {
    @Environment(\.colorScheme) private var colorScheme

    var item: HomeView.UpNextItem
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: systemImage)
                        .font(.subheadline.weight(.bold))
                        .symbolRenderingMode(.hierarchical)
                    Text(kicker)
                        .font(.caption.weight(.bold))
                        .textCase(.uppercase)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .opacity(0.7)
                }
                .foregroundStyle(kickerColor)
                // Sans-serif: this is the event/task's own title, not the
                // wordmark, a greeting, or a kid's name — the only things
                // the type rule allows serif for.
                Text(title)
                    .font(.title2.weight(.bold))
                    .lineLimit(2)
                Text(subtitle)
                    .font(.subheadline.weight(.semibold))
                    .opacity(0.9)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .background(
                LinearGradient(
                    colors: [HubColor.sageHeroStart, HubColor.sageHeroEnd],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 28, style: .continuous)
            )
            .shadow(color: HubColor.sage.opacity(colorScheme == .dark ? 0.5 : 0.3), radius: 16, y: 8)
        }
        .buttonStyle(.plain)
    }

    private var kicker: String {
        switch item {
        case .event: return "Up next"
        case .task(_, _, let isOverdue): return isOverdue ? "Overdue" : "Due soon"
        }
    }

    /// Amber instead of white only for an overdue task — the one place
    /// this card needs to signal "needs attention" per the color rule,
    /// without a red/terracotta background block.
    private var kickerColor: Color {
        if case .task(_, _, true) = item { return HubColor.amber }
        return .white
    }

    private var systemImage: String {
        switch item {
        case .event: return "calendar"
        case .task: return "checklist"
        }
    }

    private var title: String {
        switch item {
        case .event(let title, _): return title
        case .task(let title, _, _): return title
        }
    }

    private var subtitle: String {
        switch item {
        case .event(_, let subtitle): return subtitle
        case .task(_, let subtitle, _): return subtitle
        }
    }
}

/// Dims a tappable card slightly while pressed — the small stat tiles have
/// no room for a chevron, so this is their tap affordance instead.
private struct HomePressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

#Preview("Home") {
    HomeView()
        .hubPreview()
}
