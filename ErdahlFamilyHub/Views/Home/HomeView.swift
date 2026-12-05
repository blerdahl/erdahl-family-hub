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
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The greeting name's size: editorial-large at default text size,
    /// scaling with Dynamic Type like `.largeTitle`.
    @ScaledMetric(relativeTo: .largeTitle) private var greetingNameSize: CGFloat = 48
    /// Width offered to the header, so we only stack weather in a very
    /// narrow column (around 320pt) rather than on every compact iPhone.
    @State private var headerAvailableWidth: CGFloat = .infinity
    @State private var viewportHeight: CGFloat = 800
    @State private var heroUnderToolbar = true
    @ScaledMetric(relativeTo: .largeTitle) private var focalSize: CGFloat = 96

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
                VStack(alignment: .leading, spacing: 0) {
                // Round 5 (immersive): a full-bleed time-of-day sky with one
                // large focal number, then a calm canvas below.
                hero
                // Round 7: every section is its own frosted module over the
                // sky, with even 12pt gutters (Apple Weather).
                VStack(alignment: .leading, spacing: 12) {
                    weatherStatusCard
                        .coachAnchor("home.weather")

                    if !statTiles.isEmpty {
                        HubSectionCard(icon: "circle.circle", title: "At a glance", tint: HubColor.sectionHome) {
                            todayRings
                        }
                    }

                    // Baby status: HearthNowCard's own last-fed/diaper/sleep
                    // readout plus the separate next-feed estimate.
                    // `onDutyBanner` carries its own bottom padding only
                    // when a shift is actually showing, so the outer
                    // `VStack`'s own spacing stays 0 and this group never
                    // reserves a 12pt gap for a banner that isn't there.
                    VStack(alignment: .leading, spacing: 0) {
                        onDutyBanner
                        VStack(alignment: .leading, spacing: 12) {
                            HearthNowCard(
                                firstKidNextFeed: predictionsShown ? jack.summary?.nextFeed : nil,
                                firstKidNextNap: predictionsShown ? jack.summary?.nextNap : nil
                            )
                                .coachAnchor("home.hero")
                            if showsFirstKidNextFeed {
                                if entitlements.isUnlocked(.predictions) {
                                    // Live estimates draw inside the kid's feed
                                    // ring; only the cached text (before the
                                    // store loads) still shows as a line.
                                    if jack.summary == nil, let text = cache?.babyNextFeedText {
                                        nextFeedCard(text: text)
                                    }
                                    if jack.summary == nil, let text = cache?.babyNextNapText {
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
                    }

                    // Round 6: the day as a ribbon, the next thing large, and
                    // to-dos as a segmented bar with at most two rows.
                    if showsTodayTimeline || upNextItem != nil {
                        todaySection
                    }

                    if reminders.access == .granted, reminders.hasLoaded {
                        listsSection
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

                    if settings.sundayResetEnabled,
                       SundayReset.shouldOfferOnHome(now: Date(), lastCompleted: settings.sundayResetLastCompleted, calendar: .current) {
                        Button {
                            navigation.showSundayReset = true
                        } label: {
                            Label("Start Sunday reset", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(.sageSecondary)
                    }

                    if showDeferredSections {
                        MentalLoadBalanceCard()
                        WeeklyWinsCard()
                    }

                    // One-time setup nudge; stays out of the way once dismissed.
                    // Hidden when no adults exist yet (onboarding skipped with
                    // no name), since there'd be nothing to pick.
                    if settings.householdPerson == nil, !(familyProfile.profile?.adults ?? []).isEmpty {
                        identityCard
                    }
                }
                .environment(\.hubSectionStyle, .glass)
                .padding(.horizontal, HubSpace.m)
                .padding(.top, HubSpace.s)
                .padding(.bottom, HubSpace.xl)
                .hubReadableWidth()
                }
                .fontDesign(.default)
                // Content over the sky is light in both appearances; sheets
                // restore the real one (`hubSheetReset`).
                .environment(\.colorScheme, .dark)
                .environment(\.hubOuterColorScheme, colorScheme)
                // Buttons/pickers in the modules take the warm gold, not
                // the system blue.
                .tint(HomeHue.solid(HomeHue.gold))
            }
            .homeSoftTopEdge()
            .coordinateSpace(name: "homeScroll")
            .background {
                GeometryReader { geo in
                    Color.clear
                        .onAppear { viewportHeight = geo.size.height }
                        .onChange(of: geo.size.height) { _, height in viewportHeight = height }
                }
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
            .background {
                // Round 7: the sky stays put behind the whole page and
                // deepens toward the bottom, like Apple Weather.
                HomeSky(period: greeting.period)
                    .ignoresSafeArea()
            }
            .sageBrandToolbar(title: "Home")
            // White wordmark: the sky is always behind the toolbar now.
            .environment(\.sageBrandMarkOnSky, true)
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
                snapSelectedWeekDayIfPast()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    snapSelectedWeekDayIfPast()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                snapSelectedWeekDayIfPast()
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

    /// Round 5 hero (Apple Weather–style): full-bleed time-of-day sky,
    /// a small tracked date, the greeting, then ONE large light-weight
    /// focal number — the temperature, or today's count when there's no
    /// weather — with the condition, high/low and the WeatherKit "Weather"
    /// attribution beneath. Takes roughly the top 45% of the screen. At
    /// accessibility sizes or in a ≤320pt column the mic moves beside the
    /// weather lines (`HomeGreetingLayout.stacksWeather`).
    private var hero: some View {
        let stacks = HomeGreetingLayout.stacksWeather(
            accessibilitySize: dynamicTypeSize.isAccessibilitySize,
            availableWidth: Double(headerAvailableWidth)
        )
        return VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: HubSpace.l)
            headerDate
                .padding(.bottom, HubSpace.s)
            greetingBlock
            HStack(alignment: .center, spacing: HubSpace.m) {
                focalStatement
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(1)
                if !stacks {
                    talkToAskButton
                }
            }
            .padding(.top, HubSpace.xs)
            if stacks {
                HStack(alignment: .top, spacing: HubSpace.m) {
                    headerSubline
                    talkToAskButton
                }
            } else {
                headerSubline
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, HubSpace.pageMargin)
        .padding(.bottom, HubSpace.xl)
        .frame(minHeight: max(viewportHeight * 0.42, 300), alignment: .bottom)
        .hubReadableWidth()
        .frame(maxWidth: .infinity)
        // Text over the sky is always light, in light and dark mode.
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .background {
            GeometryReader { geo in
                Color.clear.preference(key: HomeHeaderWidthKey.self, value: geo.size.width - HubSpace.pageMargin * 2)
            }
        }
        .onPreferenceChange(HomeHeaderWidthKey.self) { headerAvailableWidth = $0 }

    }

    /// The one big statement: "68°" in thin type, or today's count.
    @ViewBuilder
    private var focalStatement: some View {
        if let snapshot = weather.snapshot {
            Text(snapshot.temperature)
                .font(.system(size: focalSize, weight: .thin))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityLabel("\(snapshot.temperature)")
        } else if reminders.access == .granted, reminders.hasLoaded {
            HStack(alignment: .lastTextBaseline, spacing: HubSpace.s) {
                Text("\(tasksDueToday.count)")
                    .font(.system(size: focalSize, weight: .thin))
                    .monospacedDigit()
                    .lineLimit(1)
                Text(tasksDueToday.count == 1 ? "thing today" : "things today")
                    .font(.title3.weight(.light))
                    .foregroundStyle(.white.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// Salutation and first name on one line ("Good afternoon, Sam"),
    /// wrapping at large sizes rather than truncating; the name never
    /// shrinks below 70% (`HomeGreetingLayout`).
    private var greetingBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let name = greeting.firstName {
                Text(greeting.salutation)
                    .font(.title3.weight(.regular))
                    .foregroundStyle(.white.opacity(0.82))
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                Text(name)
                    .font(.title.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(HomeGreetingLayout.nameLineLimit)
                    .minimumScaleFactor(CGFloat(HomeGreetingLayout.nameMinimumScaleFactor))
                    .truncationMode(.tail)
            } else {
                Text(greeting.salutation)
                    .font(.title.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(greeting.spoken)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("home-greeting")
    }

    /// "Sunny  H:74° L:55°  Weather" on one line when it fits; otherwise
    /// the condition over high/low; otherwise each piece on its own line.
    /// Never truncates.
    @ViewBuilder
    private var headerSubline: some View {
        if let snapshot = weather.snapshot {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: HubSpace.s) {
                    weatherReading(snapshot)
                    weatherAttributionLink
                }
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

                VStack(alignment: .leading, spacing: HubSpace.xs) {
                    weatherReading(snapshot)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    weatherAttributionLink
                }

                weatherStacked(snapshot)
            }
            .font(.headline.weight(.regular))
            .shadow(color: Color.black.opacity(0.25), radius: 4, x: 0, y: 1)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Color.clear.frame(height: 1)
        }
    }

    private var headerDate: some View {
        Text(Date.now, format: .dateTime.weekday(.wide).month(.wide).day())
            .font(.footnote.weight(.semibold))
            .textCase(.uppercase)
            .tracking(1.4)
            .foregroundStyle(.white.opacity(0.7))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var predictionsShown: Bool {
        showsFirstKidNextFeed && entitlements.isUnlocked(.predictions)
    }

    /// Opens Ask already listening — a spoken front end to everything Ask
    /// can do. A soft sage wash, so it reads as part of the header, not an alert.
    private var talkToAskButton: some View {
        Button {
            Haptics.start()
            navigation.requestAskListening = true
        } label: {
            Image(systemName: "mic")
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(.ultraThinMaterial, in: Circle())
                .overlay {
                    Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.5)
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Talk to Ask")
        .accessibilityHint("Opens Ask and starts listening")
        .accessibilityIdentifier("home-mic")
    }

    private var greeting: HomeGreeting {
        HomeGreeting.make(displayName: greetingDisplayName)
    }

    private var greetingDisplayName: String? {
        #if DEBUG
        if let seeded = UITestHooks.greetingNameOverride {
            return seeded
        }
        #endif
        guard let person = settings.householdPerson else { return nil }
        return person.name(in: familyProfile.profile?.adults ?? [])
    }

    /// Ticks on its own so the banner disappears within half a minute of
    /// the shift's `end`, rather than only on the next unrelated re-render.
    /// The bottom padding lives here (not on the parent `VStack`'s spacing)
    /// so this view takes up zero space — no reserved gap before
    /// `HearthNowCard` — while there's no active shift to show.
    @ViewBuilder
    private var onDutyBanner: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            if let shift = onDutyShift.activeShift(at: context.date) {
                OnDutyShiftBanner(shift: shift) { showingOnDutyShift = true }
                    .padding(.bottom, 12)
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

    /// Weather for the header's date line: symbol, temperature, high/low,
    /// then the visible "Weather" link WeatherKit's attribution terms require.
    private func weatherInline(_ snapshot: WeatherStore.Snapshot) -> some View {
        HStack(spacing: 4) {
            weatherReading(snapshot)
            weatherAttributionLink
                .padding(.leading, 4)
        }
    }

    /// Accessibility-size fallback: each piece on its own line.
    private func weatherStacked(_ snapshot: WeatherStore.Snapshot) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                weatherSymbol(snapshot)
                if let condition = HomeWeatherWords.condition(for: snapshot.symbolName) {
                    Text(condition)
                        .foregroundStyle(.white)
                }
            }
            Text("H:\(snapshot.high)  L:\(snapshot.low)")
                .foregroundStyle(.white.opacity(0.75))
            weatherAttributionLink
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Condition and high/low under the big temperature (the temperature
    /// itself is the hero's focal number, so it isn't repeated here).
    private func weatherReading(_ snapshot: WeatherStore.Snapshot) -> some View {
        HStack(spacing: 6) {
            weatherSymbol(snapshot)
            if let condition = HomeWeatherWords.condition(for: snapshot.symbolName) {
                Text(condition)
                    .foregroundStyle(.white)
            }
            Text("H:\(snapshot.high)  L:\(snapshot.low)")
                .foregroundStyle(.white.opacity(0.75))
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    // Multicolor keeps the sun/cloud colors; the explicit ink style fills
    // the symbol's non-colored layers (moon, stars, cloud outlines) so they
    // stay visible on the dark canvas.
    private func weatherSymbol(_ snapshot: WeatherStore.Snapshot) -> some View {
        Image(systemName: snapshot.symbolName)
            .symbolRenderingMode(.multicolor)
            .foregroundStyle(.white)
            .accessibilityHidden(true)
    }

    /// Visible "Weather" link — the attribution WeatherKit's terms require.
    private var weatherAttributionLink: some View {
        // Round 6: near-white with a soft shadow so the attribution stays
        // legible over the bright sand horizon (WeatherKit requires it).
        Link("Weather", destination: weatherAttributionURL)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.white.opacity(0.95))
            .underline()
            .shadow(color: Color.black.opacity(0.45), radius: 3, x: 0, y: 1)
            .frame(minHeight: 28)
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
                // Only put the text back if the field is still empty, so a
                // late failure never overwrites something typed since.
                if quickAddText.isEmpty { quickAddText = title }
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
        var accessibilityLabel: String? = nil
        var destinationTab: HubTab = .todos
        /// True while this count still reflects the previous session's
        /// cached snapshot rather than a real load — `StatTileView` shows
        /// it redacted so a stale number never reads as the current one.
        var isPlaceholder: Bool = false
        /// Ring fill, 0...1 (round 5).
        var progress: Double = 0
        /// Small line under the caption, e.g. "1 done".
        var detail: String? = nil
        /// Ring gradient (round 7).
        var hue: [Color] = HomeHue.gold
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
        let doneToday = reminders.hasLoaded ? completedToday(reminders.todos).count : 0
        let boughtToday = reminders.hasLoaded ? completedToday(reminders.groceryItems).count : 0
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
                isPlaceholder: isPlaceholder,
                progress: overdue > 0 ? 1 : 0,
                detail: overdue > 0 ? "Needs a look" : "All caught up",
                hue: HomeHue.coral
            )
        )
        tiles.append(
            StatTileModel(
                id: "dueToday",
                systemImage: "calendar.badge.clock",
                tint: HubColor.sectionTodos,
                value: "\(dueToday)",
                label: "Due today",
                isPlaceholder: isPlaceholder,
                progress: (doneToday + dueToday) > 0 ? Double(doneToday) / Double(doneToday + dueToday) : 0,
                detail: "\(doneToday) done",
                hue: HomeHue.gold
            )
        )
        tiles.append(
            StatTileModel(
                id: "groceries",
                systemImage: "cart.fill",
                tint: HubColor.sectionGroceries,
                value: "\(groceries)",
                label: "Groceries",
                accessibilityLabel: grocerySummary?.accessibilityLabel,
                destinationTab: .groceries,
                isPlaceholder: isPlaceholder,
                progress: (boughtToday + groceries) > 0 ? Double(boughtToday) / Double(boughtToday + groceries) : 0,
                detail: "\(boughtToday) checked off",
                hue: HomeHue.teal
            )
        )
        // No "last fed" tile here — `HearthNowCard` already shows that
        // prominently; repeating it would be a true duplicate rather than
        // a different cut of the same data.
        return tiles
    }

    private var openTodos: [ReminderItem] {
        reminders.todos.filter { !$0.isCompleted }
    }

    private var openGroceries: [ReminderItem] {
        reminders.groceryItems.filter { !$0.isCompleted }
    }

    /// `nil` until Reminders has loaded for real, so the preview row below
    /// `statRow` never shows stale/empty names during the placeholder pass.
    private var grocerySummary: HomeGrocerySummary.Content? {
        reminders.hasLoaded ? HomeGrocerySummary.make(from: openGroceries) : nil
    }

    private var dueTodayCount: Int {
        openTodos.filter(isDueToday).count
    }

    /// Round 5: the day's three numbers as rings (Oura-style) — a big
    /// light numeral inside each ring, a caption and one small detail
    /// beneath. At accessibility sizes each ring sits beside its caption.
    private var todayRings: some View {
        VStack(alignment: .leading, spacing: HubSpace.l) {
            let tiles = statTiles
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: HubSpace.m) {
                    ForEach(tiles) { tile in
                        RingTileView(tile: tile, isRow: true) { tab in
                            navigation.tab = tab
                        }
                    }
                }
            } else {
                HStack(alignment: .top, spacing: HubSpace.s) {
                    ForEach(tiles) { tile in
                        RingTileView(tile: tile, isRow: false) { tab in
                            navigation.tab = tab
                        }
                    }
                }
            }
        }
    }

    /// Quiet line under the tile row with the next few needed grocery
    /// names — moved out of the Groceries tile itself (TestFlight report:
    /// the preview used to widen that one tile past the other two and push
    /// it off the card's right edge).
    @ViewBuilder
    private var groceryPreviewLine: some View {
        if grocerySummary != nil {
            let names = openGroceries.prefix(2).map(\.displayTitle)
            let more = max(openGroceries.count - names.count, 0)
            Button {
                navigation.tab = .groceries
            } label: {
                HStack(alignment: .center, spacing: HubSpace.s + 2) {
                    Image(systemName: "cart")
                        .font(.body.weight(.medium))
                        .foregroundStyle(HubColor.homeAccent)
                        .accessibilityHidden(true)
                    if names.isEmpty {
                        Text("All stocked up")
                            .font(.subheadline)
                            .foregroundStyle(HubColor.textSecondary)
                    } else {
                        Text(names.joined(separator: "  ·  "))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(HubColor.ink)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        if more > 0 {
                            Text("+\(more)")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(HubColor.textSecondary)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HubColor.textTertiary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(names.isEmpty ? "Groceries: all stocked up" : "Groceries: \(names.joined(separator: ", "))\(more > 0 ? " and \(more) more" : "")")
            .accessibilityHint("Opens Groceries")
        }
    }


    /// One count as a ring with the numeral inside, caption and detail
    /// below (or beside, at accessibility sizes). No icon chip, no card.
    private struct RingTileView: View {
        @ScaledMetric(relativeTo: .title) private var ringSize: CGFloat = 92
        var tile: StatTileModel
        var isRow: Bool
        var onSelect: (HubTab) -> Void

        var body: some View {
            Button {
                onSelect(tile.destinationTab)
            } label: {
                Group {
                    if isRow {
                        HStack(alignment: .center, spacing: HubSpace.m) {
                            ring(diameter: 76)
                            captions
                            Spacer(minLength: 0)
                        }
                    } else {
                        VStack(alignment: .center, spacing: HubSpace.s) {
                            ring(diameter: min(ringSize, 112))
                            captions
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
                .accessibilityLabel(tile.accessibilityLabel ?? "\(tile.value) \(tile.label)")
                .accessibilityHint(tile.destinationTab == .groceries ? "Opens Groceries" : "Opens To-dos")
            }
            .buttonStyle(HomePressableStyle())
        }

        private func ring(diameter: CGFloat) -> some View {
            HomeRing(progress: tile.isPlaceholder ? 0 : tile.progress, diameter: diameter, lineWidth: max(6, diameter * 0.075), hue: tile.hue) {
                if tile.id == "overdue", tile.value == "0", !tile.isPlaceholder {
                    Image(systemName: "checkmark")
                        .font(.system(size: diameter * 0.26, weight: .light))
                        .foregroundStyle(HomeHue.solid(HomeHue.green))
                        .accessibilityHidden(true)
                } else {
                Text(tile.value)
                    .font(.system(size: diameter * 0.36, weight: .light))
                    .foregroundStyle(tile.value == "0" ? HubColor.textTertiary : HubColor.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .monospacedDigit()
                    .hubNumericText()
                    .hubAnimation(Motion.standard, value: tile.value)
                    .redacted(reason: tile.isPlaceholder ? .placeholder : [])
                    .padding(.horizontal, diameter * 0.14)
                }
            }
        }

        private var captions: some View {
            VStack(alignment: isRow ? .leading : .center, spacing: 2) {
                Text(tile.label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HubColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = tile.detail, !tile.isPlaceholder {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(HubColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Next feed / next nap estimate as one quiet line under the kid's
    /// columns (round 4: no card, and no second heading repeating the
    /// kid's name). Taps through to Kids; the locked variants open the
    /// paywall.
    private func predictionRow(text: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: HubSpace.s) {
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(HubColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HubColor.textTertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func nextFeedCard(text: String) -> some View {
        predictionRow(text: text, systemImage: "chevron.right") { navigation.tab = .kids }
    }

    private var nextFeedLockedCard: some View {
        predictionRow(text: "Next feed prediction — BrightDoor Premium", systemImage: "lock.fill") {
            showPredictionsPaywall = true
        }
    }

    private func nextNapCard(text: String) -> some View {
        predictionRow(text: text, systemImage: "chevron.right") { navigation.tab = .kids }
    }

    private var nextNapLockedCard: some View {
        predictionRow(text: "Next nap prediction — BrightDoor Premium", systemImage: "lock.fill") {
            showPredictionsPaywall = true
        }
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

    private var ribbonItems: [HomeScheduleRibbon.Item] {
        let events = todayEvents.filter { !$0.isAllDay }.map {
            HomeScheduleRibbon.Item(id: "event-\($0.id)", span: HomeTimeSpan(start: $0.start, end: max($0.end, $0.start)), isTask: false, color: $0.tint)
        }
        let calendar = Calendar.current
        let tasks = tasksDueToday.compactMap { item -> HomeScheduleRibbon.Item? in
            guard item.dueHasTime, let due = item.dueDate, calendar.isDateInToday(due) else { return nil }
            return HomeScheduleRibbon.Item(id: "task-\(item.id)", span: HomeTimeSpan(start: due, end: due), isTask: true)
        }
        return events + tasks
    }

    private var nextTasks: [ReminderItem] {
        Array(
            tasksDueToday
                .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
                .prefix(2)
        )
    }

    /// Today (round 6): the schedule ribbon, the next thing in large type,
    /// then to-dos as big numerals over a segmented bar with at most two
    /// tappable rows.
    private var todaySection: some View {
        HubSectionCard(icon: "calendar", title: "Today", tint: HubColor.sectionHome) {
            VStack(alignment: .leading, spacing: HubSpace.l) {
                let items = ribbonItems
                if !items.isEmpty {
                    Button {
                        navigation.tab = .schedule
                    } label: {
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            HomeScheduleRibbon(items: items, now: context.date)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens Schedule")
                }
                upNextCard
            }
        }
    }

    /// To-dos and groceries in one module: numerals over a segmented bar,
    /// at most two to-do rows, then the grocery preview.
    private var listsSection: some View {
        HubSectionCard(icon: "checklist", title: "To-dos & groceries", tint: HubColor.sectionTodos) {
            VStack(alignment: .leading, spacing: HubSpace.m) {
                todoProgress
                Rectangle()
                    .fill(Color.white.opacity(0.12))
                    .frame(height: 0.5)
                    .accessibilityHidden(true)
                groceryPreviewLine
            }
        }
    }

    private var todoProgress: some View {
        let done = completedToday(reminders.todos).count
        let total = done + tasksDueToday.count
        return VStack(alignment: .leading, spacing: HubSpace.m) {
            Button {
                navigation.tab = .todos
            } label: {
                VStack(alignment: .leading, spacing: HubSpace.s) {
                    HStack(alignment: .firstTextBaseline, spacing: HubSpace.s) {
                        Image(systemName: "checklist")
                            .font(.body.weight(.medium))
                            .foregroundStyle(HubColor.homeAccent)
                            .accessibilityHidden(true)
                        Text("\(done)")
                            .font(.system(size: 34, weight: .light))
                            .monospacedDigit()
                            .foregroundStyle(HubColor.ink)
                        + Text(" / \(total)")
                            .font(.title3.weight(.light))
                            .foregroundStyle(HubColor.textTertiary)
                        Text("to-dos done")
                            .font(.footnote)
                            .foregroundStyle(HubColor.textSecondary)
                        Spacer(minLength: 0)
                    }
                    if total > 0 {
                        HomeSegmentBar(filled: done, total: total)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(done) of \(total) to-dos done today")
            .accessibilityHint("Opens To-dos")
            ForEach(nextTasks) { item in
                todoRow(item)
            }
        }
    }

    private func todoRow(_ item: ReminderItem) -> some View {
        HStack(alignment: .center, spacing: HubSpace.m) {
            Button {
                toggleTask(item)
            } label: {
                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.isOverdue ? HubColor.homeAccent : HubColor.textTertiary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Complete \(item.displayTitle)")
            Text(item.displayTitle)
                .font(.body)
                .foregroundStyle(HubColor.ink)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if item.dueHasTime, let due = item.dueDate {
                Text(due, format: .dateTime.hour().minute())
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(item.isOverdue ? HubColor.homeAccent : HubColor.textSecondary)
            }
        }
        .padding(.leading, -10)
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

    /// The week strip only starts at today, so a day captured in `@State`
    /// yesterday (or earlier) would leave no chip selected after midnight
    /// or a time-zone change. Snap forward when the scene becomes active
    /// and when the system signals a significant time change.
    private func snapSelectedWeekDayIfPast() {
        let today = Calendar.current.startOfDay(for: Date())
        if selectedWeekDay < today {
            selectedWeekDay = today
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
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .fixedSize(horizontal: true, vertical: false)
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
        navigation.pendingOpenScreen = nil
        // Setting isPresented during the first layout pass can no-op the
        // sheet (same issue as the tour / Kids paywall). Defer one turn.
        DispatchQueue.main.async {
            showingSettings = true
        }
    }
}

private struct WeekDayChip: View {
    @Environment(\.colorScheme) private var colorScheme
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
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(HubColor.textSecondary)
                Text(day, format: .dateTime.day())
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? HomeCanvas.color(colorScheme) : (isToday ? HubColor.homeAccent : HubColor.ink))
                    .frame(width: 30, height: 30)
                    .background {
                        Circle().fill(isSelected ? HubColor.ink : Color.clear)
                    }
                HStack(spacing: 3) {
                    if eventCount > 0 {
                        Circle()
                            .fill(HubColor.homeAccent)
                            .frame(width: 5, height: 5)
                    }
                    if taskCount > 0 {
                        Circle()
                            .fill(HubColor.textTertiary)
                            .frame(width: 5, height: 5)
                    }
                }
                .frame(height: 6)
            }
            .frame(width: 38, height: 60)
            .contentShape(Rectangle())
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
            VStack(alignment: .leading, spacing: HubSpace.xs) {
                HStack(alignment: .firstTextBaseline, spacing: HubSpace.s) {
                    Text(kicker)
                        .font(.footnote.weight(.semibold))
                        .textCase(.uppercase)
                        .tracking(1.2)
                        .foregroundStyle(HubColor.homeAccent)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(HubColor.textTertiary)
                        .accessibilityHidden(true)
                }
                // Round 4: the one "hero" is typographic — a large serif
                // title on the page, no sage gradient panel.
                Text(title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(HubColor.ink)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(HubColor.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, HubSpace.m)
            .contentShape(Rectangle())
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

/// Home's full-bleed backdrop (round 4): the page canvas with a soft
/// time-of-day sky washing down from the top edge (behind the status bar
/// and toolbar) and a low sun glow — warm peach in the morning, sage mist
/// in the afternoon, dusky plum in the evening; deeper versions at night.
/// It stays put while content scrolls over it, like Apple Weather's sky.
struct HomeAtmosphere: View {
    @Environment(\.colorScheme) private var colorScheme
    var period: HomeGreetingPeriod

    var body: some View {
        GeometryReader { geo in
            let skyHeight = min(max(geo.size.height * 0.55, 380), 560)
            ZStack(alignment: .top) {
                HubColor.canvas
                LinearGradient(
                    stops: [
                        .init(color: palette.top, location: 0),
                        .init(color: palette.middle, location: 0.45),
                        .init(color: HubColor.canvas, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: skyHeight)
                RadialGradient(
                    colors: [palette.glow.opacity(colorScheme == .dark ? 0.35 : 0.85), palette.glow.opacity(0)],
                    center: UnitPoint(x: 0.88, y: 0.18),
                    startRadius: 0,
                    endRadius: skyHeight * 0.75
                )
                .frame(height: skyHeight)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private struct Palette {
        var top: Color
        var middle: Color
        var glow: Color
    }

    private var palette: Palette {
        let dark = colorScheme == .dark
        switch period {
        case .morning:
            return dark
                ? Palette(top: Self.hex(0x47332A), middle: Self.hex(0x2C2622), glow: Self.hex(0x8C5E3C))
                : Palette(top: Self.hex(0xF0C39C), middle: Self.hex(0xF6DFC6), glow: Self.hex(0xFFE3AE))
        case .afternoon:
            return dark
                ? Palette(top: Self.hex(0x2F3D33), middle: Self.hex(0x242A25), glow: Self.hex(0x5E7A5F))
                : Palette(top: Self.hex(0xC2D5BD), middle: Self.hex(0xEAE7D9), glow: Self.hex(0xFFE9B8))
        case .evening:
            return dark
                ? Palette(top: Self.hex(0x372A3D), middle: Self.hex(0x26222A), glow: Self.hex(0x6A4560))
                : Palette(top: Self.hex(0xCDB3C2), middle: Self.hex(0xECDDD6), glow: Self.hex(0xF6CBA8))
        }
    }

    private static func hex(_ value: UInt32) -> Color {
        Color(uiColor: HearthPalette.rgb(value))
    }
}

#Preview("Home") {
    HomeView()
        .hubPreview()
}


/// Reports the width offered to the Home header, so stacking can use a
/// point threshold instead of the compact size class (which is every iPhone).
/// The hero's bottom edge in the scroll view's space — while it's still
/// below the toolbar, the toolbar draws light content over the sky.
private struct HomeHeroBottomKey: PreferenceKey {
    static var defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = min(value, nextValue())
    }
}

private struct HomeHeaderWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}


// MARK: - Round 5 (immersive) building blocks for Home
//
// Home opens on a full-bleed time-of-day sky (Apple Weather style) with one
// large, light-weight focal number, then a calm canvas below it where the
// day's numbers are drawn as rings (Oura / Robinhood style) instead of rows
// of text stats. Nothing here adds data — every value comes from what Home
// already showed.

/// Page canvas under the sky: a near-white in light mode and a deep warm
/// black in dark mode (deeper than the app-wide canvas, Oura-like).
enum HomeCanvas {
    static func color(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? HomeSky.hex(0x0E0D0C) : HomeSky.hex(0xF8F6F3)
    }
}

/// One accent for Home: warm gold (the brand's ochre, lifted at night).
enum HomeTint {
    static let accent = HubColor.homeAccent
}

/// Layered, deep sky for the hero. The view is meant to be drawn larger than
/// the hero (it extends up behind the toolbar and status bar) and ends in the
/// page canvas so the hero melts into the content below without an edge.
struct HomeSky: View {
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var period: HomeGreetingPeriod

    @State var drift = false

    var body: some View {
        let palette = Self.palette(period, dark: colorScheme == .dark)
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                // Deep sky at the top, a warm band low behind the hero,
                // then deepening again toward the bottom of the page.
                LinearGradient(
                    stops: [
                        .init(color: palette.top, location: 0),
                        .init(color: palette.middle, location: 0.26),
                        .init(color: palette.horizon, location: 0.44),
                        .init(color: palette.middle, location: 0.66),
                        .init(color: palette.deep, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                // Sun / moon glow, drifting very slowly.
                RadialGradient(
                    colors: [palette.glow.opacity(colorScheme == .dark ? 0.45 : 0.6), palette.glow.opacity(0)],
                    center: UnitPoint(x: drift ? 0.80 : 0.86, y: drift ? 0.14 : 0.11),
                    startRadius: 0,
                    endRadius: max(size.width, 1) * 0.8
                )
                .blendMode(.screen)
                // A soft haze low on the left for depth.
                RadialGradient(
                    colors: [palette.horizon.opacity(0.35), palette.horizon.opacity(0)],
                    center: UnitPoint(x: drift ? 0.12 : 0.05, y: 0.72),
                    startRadius: 0,
                    endRadius: max(size.width, 1) * 0.9
                )
            }
        }
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) {
                drift = true
            }
        }
    }

    struct Palette {
        var top: Color
        var middle: Color
        var horizon: Color
        var deep: Color
        var glow: Color
    }

    static func palette(_ period: HomeGreetingPeriod, dark: Bool) -> Palette {
        switch period {
        case .morning:
            return dark
                ? Palette(top: hex(0x0E1530), middle: hex(0x2A2446), horizon: hex(0x5A3A3E), deep: hex(0x0A0C1C), glow: hex(0xC98A55))
                : Palette(top: hex(0x2E4A86), middle: hex(0x6A5E95), horizon: hex(0xC4836A), deep: hex(0x283466), glow: hex(0xFFD39A))
        case .afternoon:
            return dark
                ? Palette(top: hex(0x0A1E2A), middle: hex(0x143A40), horizon: hex(0x3C4A3A), deep: hex(0x06121A), glow: hex(0xA88A55))
                : Palette(top: hex(0x1F5A7A), middle: hex(0x2F7A84), horizon: hex(0xA98C5E), deep: hex(0x1B4560), glow: hex(0xFFE0A0))
        case .evening:
            return dark
                ? Palette(top: hex(0x0B0A1C), middle: hex(0x261A3C), horizon: hex(0x4A2638), deep: hex(0x07060F), glow: hex(0xA8583C))
                : Palette(top: hex(0x22204A), middle: hex(0x4C3270), horizon: hex(0xA45A62), deep: hex(0x1E1A44), glow: hex(0xFFAE78))
        }
    }

    static func hex(_ value: UInt32) -> Color {
        Color(uiColor: HearthPalette.rgb(value))
    }
}

/// Round 7 per-metric gradients (rings, strips, ribbon): vivid but warm.
enum HomeHue {
    static let gold = [HomeSky.hex(0xF8DC8A), HomeSky.hex(0xE9A23B)]
    static let amber = [HomeSky.hex(0xFFC77A), HomeSky.hex(0xF27B2E)]
    static let teal = [HomeSky.hex(0x8BEADB), HomeSky.hex(0x22A99C)]
    static let indigo = [HomeSky.hex(0xB3BEFF), HomeSky.hex(0x6371E0)]
    static let coral = [HomeSky.hex(0xFFB09A), HomeSky.hex(0xEE5D52)]
    static let green = [HomeSky.hex(0xC0F08E), HomeSky.hex(0x46B87C)]

    static func solid(_ hue: [Color]) -> Color { hue.last ?? .white }
}

/// A plain-words condition for the hero, from the WeatherKit SF Symbol the
/// snapshot already carries ("sun.max.fill" → "Sunny").
enum HomeWeatherWords {
    static func condition(for symbolName: String) -> String? {
        let s = symbolName
        if s.contains("bolt") { return "Thunderstorms" }
        if s.contains("snow") { return "Snow" }
        if s.contains("sleet") { return "Sleet" }
        if s.contains("hail") { return "Hail" }
        if s.contains("drizzle") { return "Drizzle" }
        if s.contains("rain") { return "Rain" }
        if s.contains("fog") { return "Foggy" }
        if s.contains("haze") || s.contains("smoke") { return "Hazy" }
        if s.contains("wind") || s.contains("tornado") { return "Windy" }
        if s.contains("cloud.sun") || s.contains("cloud.moon") { return "Partly cloudy" }
        if s.contains("cloud") { return "Cloudy" }
        if s.hasPrefix("sun") { return "Sunny" }
        if s.hasPrefix("moon") { return "Clear" }
        return nil
    }
}

/// A progress ring: a faint full track and an accent arc with round caps.
/// `progress` is clamped to 0...1; at 0 only the track shows.
struct HomeRing<Center: View>: View {
    @Environment(\.colorScheme) var colorScheme
    var progress: Double
    var diameter: CGFloat
    var lineWidth: CGFloat
    var hue: [Color] = HomeHue.gold
    var showsHead: Bool = false
    @ViewBuilder var center: () -> Center

    var body: some View {
        let p = min(max(progress, 0), 1)
        ZStack {
            Circle()
                .stroke(HubColor.ink.opacity(colorScheme == .dark ? 0.14 : 0.08), lineWidth: lineWidth)
            if p > 0 {
                Circle()
                    .trim(from: 0, to: p)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: hue),
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360 * p)
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                if showsHead {
                    Circle()
                        .fill(HomeHue.solid(hue))
                        .frame(width: lineWidth * 1.9, height: lineWidth * 1.9)
                        .overlay {
                            Circle().stroke(Color.white.opacity(0.9), lineWidth: 1.5)
                        }
                        .offset(y: -diameter / 2)
                        .rotationEffect(.degrees(360 * p))
                }
            }
            center()
        }
        .frame(width: diameter, height: diameter)
        .padding(lineWidth / 2)
        .hubAnimation(Motion.standard, value: p)
    }
}

/// Oura-style feed clock for the selected kid: the ring fills from the last
/// feed toward the estimated next feed (or across three hours when there is
/// no estimate), with the time since the last feed large in the middle.
struct HomeFeedRing: View {
    var lastFeed: Date?
    var nextFeed: Date?
    var now: Date
    var diameter: CGFloat

    var body: some View {
        HomeRing(progress: progress, diameter: diameter, lineWidth: max(8, diameter * 0.07), hue: HomeHue.amber, showsHead: lastFeed != nil) {
            VStack(spacing: 2) {
                Text(elapsedText)
                    .font(.system(size: diameter * 0.2, weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(HubColor.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(lastFeed == nil ? "no feed yet" : "since feed")
                    .font(.caption)
                    .foregroundStyle(HubColor.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, diameter * 0.12)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lastFeed == nil ? "No feed logged yet" : "\(elapsedText) since the last feed")
    }

    private var progress: Double {
        guard let lastFeed else { return 0 }
        let elapsed = now.timeIntervalSince(lastFeed)
        let span: TimeInterval
        if let nextFeed, nextFeed > lastFeed {
            span = nextFeed.timeIntervalSince(lastFeed)
        } else {
            span = 3 * 3600
        }
        return span > 0 ? elapsed / span : 0
    }

    private var elapsedText: String {
        guard let lastFeed else { return "—" }
        let minutes = max(0, Int(now.timeIntervalSince(lastFeed) / 60))
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        let rest = minutes % 60
        if hours >= 24 { return "\(hours / 24)d" }
        return rest == 0 ? "\(hours)h" : "\(hours)h \(rest)m"
    }
}

// MARK: - Round 6 visuals

/// Horizontal ribbon of today's schedule (Robinhood-style chart line):
/// timed events as capsules placed by time (stacked when they overlap),
/// timed to-dos as dots on the baseline, hour marks beneath, and a gold
/// "now" marker. Past items fade; the next item is gold.
struct HomeScheduleRibbon: View {
    struct Item: Identifiable {
        var id: String
        var span: HomeTimeSpan
        var isTask: Bool
        /// Event color by type (its calendar's color); nil uses the default.
        var color: Color? = nil
    }

    @Environment(\.colorScheme) var colorScheme
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    var items: [Item]
    var now: Date
    var calendar: Calendar = .current

    private let laneHeight: CGFloat = 10
    private let laneGap: CGFloat = 5

    var body: some View {
        let events = items.filter { !$0.isTask }
        let tasks = items.filter { $0.isTask }
        let window = HomeDayScale.ribbonWindow(spans: items.map(\.span), now: now, calendar: calendar)
        let lanes = HomeDayScale.lanes(for: events.map(\.span))
        let laneCount = CGFloat(max((lanes.max() ?? 0) + 1, 1))
        let barsHeight = laneCount * laneHeight + (laneCount - 1) * laneGap
        let baselineY = barsHeight + 12
        let chartHeight = baselineY + 8
        let nextID = events.first(where: { $0.span.start > now })?.id
        let marks = HomeDayScale.hourMarks(in: window, every: dynamicTypeSize.isAccessibilitySize ? 6 : 3, calendar: calendar)
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                let width = geo.size.width
                ZStack(alignment: .topLeading) {
                    Rectangle()
                        .fill(track)
                        .frame(width: width, height: 1)
                        .offset(y: baselineY)
                    ForEach(marks, id: \.self) { mark in
                        Rectangle()
                            .fill(track)
                            .frame(width: 1, height: 5)
                            .offset(x: px(mark, window, width), y: baselineY - 2)
                    }
                    ForEach(Array(events.enumerated()), id: \.element.id) { index, item in
                        let x0 = px(item.span.start, window, width)
                        let x1 = px(item.span.end, window, width)
                        Capsule()
                            .fill(color(for: item, nextID: nextID))
                            .frame(width: max(x1 - x0, laneHeight), height: laneHeight)
                            .offset(x: min(x0, width - laneHeight), y: CGFloat(lanes[index]) * (laneHeight + laneGap))
                    }
                    ForEach(tasks) { item in
                        Circle()
                            .fill(HomeHue.solid(HomeHue.gold).opacity(item.span.start < now ? 0.4 : 1))
                            .frame(width: 7, height: 7)
                            .offset(x: px(item.span.start, window, width) - 3.5, y: baselineY - 3.5)
                    }
                    let nowX = px(now, window, width)
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 2, height: chartHeight + 4)
                        .offset(x: nowX - 1, y: -4)
                        .shadow(color: Color.white.opacity(0.6), radius: 3)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 9, height: 9)
                        .offset(x: nowX - 4.5, y: baselineY - 4.5)
                }
            }
            .frame(height: chartHeight)
            GeometryReader { geo in
                let width = geo.size.width
                ZStack(alignment: .topLeading) {
                    ForEach(marks, id: \.self) { mark in
                        Text(mark, format: .dateTime.hour())
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(HubColor.textTertiary)
                            .fixedSize()
                            .position(x: min(max(px(mark, window, width), 18), width - 18), y: 9)
                    }
                }
            }
            .frame(height: dynamicTypeSize.isAccessibilitySize ? 34 : 18)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary(events: events, tasks: tasks))
    }

    private func px(_ date: Date, _ window: HomeTimeSpan, _ width: CGFloat) -> CGFloat {
        width * CGFloat(HomeDayScale.fraction(of: date, in: window))
    }

    private var track: Color {
        HubColor.ink.opacity(colorScheme == .dark ? 0.18 : 0.12)
    }

    /// Events are teal (the next or current one amber); past ones fade.
    private func color(for item: Item, nextID: String?) -> Color {
        if item.span.end <= now { return HomeHue.solid(HomeHue.teal).opacity(0.5) }
        if item.id == nextID || item.span.start <= now { return HomeHue.solid(HomeHue.amber) }
        return HomeHue.solid(HomeHue.teal)
    }

    private func accessibilitySummary(events: [Item], tasks: [Item]) -> String {
        let remaining = events.filter { $0.span.end > now }.count
        var parts = ["Today's schedule: \(events.count) event\(events.count == 1 ? "" : "s"), \(remaining) still to come"]
        if !tasks.isEmpty {
            parts.append("\(tasks.count) timed to-do\(tasks.count == 1 ? "" : "s")")
        }
        return parts.joined(separator: ", ")
    }
}

/// Oura-style strip of the selected kid's day, midnight to midnight:
/// sleep as soft bands, feeds as gold ticks, diapers as dots, the rest of
/// the day after "now" left empty. Big numerals for the counts above it.
struct HomeBabyDayStrip: View {
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    @ScaledMetric(relativeTo: .title) var numeralSize: CGFloat = 28
    var feeds: [Date]
    var diapers: [Date]
    var sleeps: [HomeTimeSpan]
    var now: Date
    var calendar: Calendar = .current

    var body: some View {
        let dayStart = calendar.startOfDay(for: now)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        let window = HomeTimeSpan(start: dayStart, end: dayEnd)
        let todayFeeds = feeds.filter { $0 >= dayStart && $0 <= now }
        let todayDiapers = diapers.filter { $0 >= dayStart && $0 <= now }
        let sleepSoFar = HomeDayScale.coveredSeconds(sleeps, in: HomeTimeSpan(start: dayStart, end: now))
        VStack(alignment: .leading, spacing: HubSpace.m) {
            counts(feeds: todayFeeds.count, diapers: todayDiapers.count, sleep: sleepSoFar)
            VStack(alignment: .leading, spacing: 4) {
                GeometryReader { geo in
                    let width = geo.size.width
                    let nowX = px(now, window, width)
                    let track = HubColor.ink.opacity(colorScheme == .dark ? 0.18 : 0.12)
                    ZStack(alignment: .topLeading) {
                        // Faint six-hour gridlines.
                        ForEach(HomeDayScale.hourMarks(in: window, every: 6, calendar: calendar), id: \.self) { mark in
                            Rectangle()
                                .fill(HubColor.ink.opacity(colorScheme == .dark ? 0.08 : 0.05))
                                .frame(width: 1, height: 46)
                                .offset(x: px(mark, window, width))
                        }
                        // Baseline: solid up to now, dotted for the rest of today.
                        Rectangle()
                            .fill(track)
                            .frame(width: nowX, height: 1)
                            .offset(y: 45)
                        Path { path in
                            path.move(to: CGPoint(x: nowX, y: 45.5))
                            path.addLine(to: CGPoint(x: width, y: 45.5))
                        }
                        .stroke(track, style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                        ForEach(Array(sleeps.enumerated()), id: \.offset) { _, span in
                            let x0 = px(max(span.start, dayStart), window, width)
                            let x1 = px(min(span.end, now), window, width)
                            if x1 > x0 {
                                Capsule()
                                    .fill(LinearGradient(colors: HomeHue.indigo, startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(x1 - x0, 4), height: 10)
                                    .offset(x: x0, y: 2)
                            }
                        }
                        ForEach(Array(todayFeeds.enumerated()), id: \.offset) { _, feed in
                            Capsule()
                                .fill(LinearGradient(colors: HomeHue.amber, startPoint: .top, endPoint: .bottom))
                                .frame(width: 4, height: 20)
                                .offset(x: px(feed, window, width) - 2, y: 15)
                        }
                        ForEach(Array(todayDiapers.enumerated()), id: \.offset) { _, diaper in
                            Circle()
                                .fill(HomeHue.solid(HomeHue.teal))
                                .frame(width: 6, height: 6)
                                .offset(x: px(diaper, window, width) - 3, y: 38)
                        }
                        Rectangle()
                            .fill(Color.white)
                            .frame(width: 1.5, height: 48)
                            .offset(x: nowX - 0.75, y: -2)
                    }
                }
                .frame(height: 46)
                GeometryReader { geo in
                    let width = geo.size.width
                    ZStack(alignment: .topLeading) {
                        ForEach(HomeDayScale.hourMarks(in: window, every: 6, calendar: calendar), id: \.self) { mark in
                            if mark < dayEnd {
                                Text(mark, format: .dateTime.hour())
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .foregroundStyle(HubColor.textTertiary)
                                    .fixedSize()
                                    .position(x: min(max(px(mark, window, width), 18), width - 18), y: 9)
                            }
                        }
                    }
                }
                .frame(height: dynamicTypeSize.isAccessibilitySize ? 34 : 18)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Today so far: \(todayFeeds.count) feed\(todayFeeds.count == 1 ? "" : "s"), \(todayDiapers.count) diaper\(todayDiapers.count == 1 ? "" : "s"), \(HomeDayScale.durationText(sleepSoFar)) of sleep")
        }
    }

    private func px(_ date: Date, _ window: HomeTimeSpan, _ width: CGFloat) -> CGFloat {
        width * CGFloat(HomeDayScale.fraction(of: date, in: window))
    }

    @ViewBuilder
    private func counts(feeds: Int, diapers: Int, sleep: TimeInterval) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: HubSpace.s))
            : AnyLayout(HStackLayout(alignment: .top, spacing: HubSpace.l))
        layout {
            count("\(feeds)", label: feeds == 1 ? "feed" : "feeds") {
                Capsule().fill(HomeHue.solid(HomeHue.amber)).frame(width: 4, height: 12)
            }
            count("\(diapers)", label: diapers == 1 ? "diaper" : "diapers") {
                Circle().fill(HomeHue.solid(HomeHue.teal)).frame(width: 6, height: 6)
            }
            count(HomeDayScale.durationText(sleep), label: "sleep") {
                Capsule().fill(HomeHue.solid(HomeHue.indigo)).frame(width: 14, height: 6)
            }
        }
    }

    private func count<Key: View>(_ value: String, label: String, @ViewBuilder key: () -> Key) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: numeralSize, weight: .light))
                .monospacedDigit()
                .foregroundStyle(HubColor.ink)
            HStack(spacing: 6) {
                key()
                Text(label)
                    .font(.footnote)
                    .foregroundStyle(HubColor.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A segmented progress bar: `filled` gold segments out of `total`
/// (capped at 12 segments, scaled when there are more).
struct HomeSegmentBar: View {
    @Environment(\.colorScheme) var colorScheme
    var filled: Int
    var total: Int

    var body: some View {
        let segments = max(min(total, 12), 1)
        let lit = total > 12 ? Int((Double(filled) / Double(max(total, 1)) * 12).rounded()) : filled
        HStack(spacing: 3) {
            ForEach(0..<segments, id: \.self) { index in
                Capsule()
                    .fill(index < lit ? AnyShapeStyle(LinearGradient(colors: HomeHue.gold, startPoint: .leading, endPoint: .trailing)) : AnyShapeStyle(HubColor.ink.opacity(colorScheme == .dark ? 0.16 : 0.10)))
                    .frame(height: 6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(filled) of \(total) done")
    }
}

extension View {
    /// iOS 26: a soft scroll-edge under the toolbar so the sky shows
    /// through instead of a dark band; earlier systems just hide the bar
    /// background.
    @ViewBuilder
    func homeSoftTopEdge() -> some View {
        if #available(iOS 26, *) {
            self
                .scrollEdgeEffectStyle(.soft, for: .top)
                .toolbarBackground(.hidden, for: .navigationBar)
        } else {
            self.toolbarBackground(.hidden, for: .navigationBar)
        }
    }
}
