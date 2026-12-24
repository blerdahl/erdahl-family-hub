import SwiftUI
import UIKit

struct HomeView: View {
    @ScaledMetric(relativeTo: .largeTitle) private var nameSize: CGFloat = 40
    @ScaledMetric(relativeTo: .largeTitle) private var temperatureSize: CGFloat = 50
    @ScaledMetric(relativeTo: .largeTitle) private var glanceNumberSize: CGFloat = 38
    @ScaledMetric(relativeTo: .title) private var nextFeedSize: CGFloat = 36
    @Environment(ReminderStore.self) var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(JackStore.self) var jack
    @Environment(HubSettings.self) var settings
    @Environment(HubNavigation.self) var navigation
    @Environment(TaskNotificationScheduler.self) private var notifications
    @Environment(WeatherStore.self) var weather
    @Environment(FamilyProfileStore.self) var familyProfile
    @Environment(EntitlementStore.self) var entitlements
    @Environment(OnDutyShiftStore.self) private var onDutyShift
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    /// Full-width iPad layout (see `hubIPadWide`). Always false on iPhone.
    @Environment(\.hubIPadWide) var iPadWide
    /// Width of the iPad Home content, to pick the landscape arrangement.
    @State var iPadSkyWidth: CGFloat = 0
    @State var iPadSkyHeight: CGFloat = 0
    /// Width offered to the header, so we only stack weather in a very
    /// narrow column (around 320pt) rather than on every compact iPhone.
    @State private var headerAvailableWidth: CGFloat = .infinity

    @State private var quickAddText = ""
    @State private var quickAddKind: QuickAddKind = .grocery
    @State private var quickAddConfirmation: String?
    @FocusState private var quickAddFocused: Bool
    @State private var selectedWeekDay = Calendar.current.startOfDay(for: Date())
    @State private var showingHandoff = false
    @State private var showingOnDutyShift = false
    @State private var showingSettings = false
    @State var showPredictionsPaywall = false
    /// Last-known Home snapshot, loaded instantly on open so the glanceable
    /// cards don't sit empty while Reminders/Calendar/Kids tracking reload.
    /// Cleared field by field as each live store finishes loading.
    @State var cache: HomeSnapshot?
    /// Mental load and the week outlook aren't needed for first paint, so
    /// they're held back briefly to keep the initial render fast.
    @State var showDeferredSections = false
    /// True once the Sky hero has scrolled away from behind the nav bar.
    @State private var skyScrolled = false
    /// Continuous Sky Home scroll offset (0 at rest) for the header crossfade.
    @State private var skyOffset: CGFloat = 0

    var body: some View {
        NavigationStack {
            ScrollView {
            if skyEnabled {
                skyContent
                    .environment(\.skyInkOnSky, skyUsesInk)
                    .environment(\.skyDuskGlass, skyUsesDuskGlass)
                    .padding(.bottom, 24)
                    .hubReadableWidth(iPadWide && skyEnabled ? .infinity : 700)
                    .environment(\.homeWowType, true)
                    .environment(\.skyHome, true)
            } else if HomeVariant.current.isAlternative {
                variantContent
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                    .hubReadableWidth()
                    .environment(\.homeWowType, true)
                    .environment(\.homeVariant, HomeVariant.current)
              } else {
                VStack(alignment: .leading, spacing: 20) {
                    // Greeting + weather: one glanceable unit at the top.
                    VStack(alignment: .leading, spacing: 12) {
                        header
                        weatherStatusCard
                    }
                    .coachAnchor("home.weather")

                    if !statTiles.isEmpty {
                        statRow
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
                            HearthNowCard()
                                .coachAnchor("home.hero")
                            if showsFirstKidNextFeed {
                                if entitlements.isUnlocked(.predictions) {
                                    if let nextFeed = jack.summary?.nextFeed {
                                        nextFeedCard(text: nextFeed.displayText, time: nextFeed.timeText, countdown: nextFeed.countdownText)
                                    } else if jack.summary == nil, let text = cache?.babyNextFeedText {
                                        nextFeedCard(text: text)
                                    }
                                    if let nextNap = jack.summary?.nextNap {
                                        nextNapCard(text: nextNap.displayText, range: nextNap.rangeText)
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
                    }

                    // Most urgent/actionable item, then the full day.
                    upNextCard

                    if showsTodayTimeline {
                        todayTimelineSection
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
                .padding(16)
                .hubReadableWidth()
                .environment(\.homeWowType, true)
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
            .background(skyEnabled ? AnyView(HubBackground()) : AnyView(HomeVariantBackground(variant: HomeVariant.current)))
            .background {
                // iPad Home: visible size, to choose portrait or landscape columns.
                GeometryReader { geo in
                    Color.clear
                        .preference(key: HomeSkyWidthKey.self, value: geo.size.width)
                        .preference(key: HomeSkyHeightKey.self, value: geo.size.height)
                }
            }
            .onPreferenceChange(HomeSkyWidthKey.self) { width in
                if width > 0 { iPadSkyWidth = width }
            }
            .onPreferenceChange(HomeSkyHeightKey.self) { height in
                if height > 0 { iPadSkyHeight = height }
            }
            .modifier(SkyScrollTracker(scrolled: $skyScrolled, offset: $skyOffset))
            .environment(\.hubLightToolbar, true)
            .modifier(SkyHomeChrome(
                sky: skyEnabled,
                progress: skyHeaderProgress,
                inkOverSky: skyUsesInk,
                showingSettings: $showingSettings,
                onDutyShift: { showingOnDutyShift = true },
                handoff: { showingHandoff = true }
            ))
            .sheet(isPresented: $showingHandoff) {
                HandoffView()
            }
            .sheet(isPresented: $showingOnDutyShift) {
                OnDutyShiftSheet()
            }
            .sheet(isPresented: $showPredictionsPaywall) {
                PaywallView()
            }
            .modifier(HomeSettingsAttachment(sky: skyEnabled, showingSettings: $showingSettings))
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
        .environment(\.hubLightToolbar, true)
        .environment(\.colorScheme, HomeVariant.current == .b ? .dark : colorScheme)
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

    /// Greeting + weather readout. At standard iPhone widths the weather
    /// and mic sit on the same row as the greeting (top-aligned); the
    /// greeting column takes leftover width and the weather stays
    /// `fixedSize` so it is never squashed mid-number ("5" / "0°"). They
    /// drop under the greeting only at accessibility Dynamic Type sizes
    /// or in a very narrow column (around 320pt), not on every compact
    /// iPhone.
    private var header: some View {
        let stacks = HomeGreetingLayout.stacksWeather(
            accessibilitySize: dynamicTypeSize.isAccessibilitySize,
            availableWidth: Double(headerAvailableWidth)
        )
        return VStack(alignment: .leading, spacing: 2) {
        Group {
            if stacks {
                VStack(alignment: .leading, spacing: 8) {
                    greetingBlock
                    HStack(alignment: .top, spacing: 12) {
                        Spacer(minLength: 0)
                        headerTrailing
                    }
                }
            } else {
                HStack(alignment: .top, spacing: 12) {
                    greetingBlock
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .layoutPriority(1)
                    headerTrailing
                }
            }
        }
        if !dynamicTypeSize.isAccessibilitySize {
            dateLine
        }
        }
        // Measured before the wash's padding is added, so the stacking
        // rule above sees the width the greeting and weather really get.
        .background {
            GeometryReader { geo in
                Color.clear.preference(key: HomeHeaderWidthKey.self, value: geo.size.width)
            }
        }
        .onPreferenceChange(HomeHeaderWidthKey.self) { headerAvailableWidth = $0 }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .background { headerWash }
    }

    /// A soft time-of-day wash behind the greeting and weather: the
    /// period's accent (ochre morning, sage afternoon, plum evening) fading
    /// toward the canvas, with a hairline edge.
    private var headerWash: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return shape
            .fill(
                LinearGradient(
                    colors: [
                        greetingAccent.opacity(colorScheme == .dark ? 0.26 : 0.18),
                        greetingAccent.opacity(colorScheme == .dark ? 0.08 : 0.04)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(shape.strokeBorder(greetingAccent.opacity(colorScheme == .dark ? 0.30 : 0.22), lineWidth: 0.5))
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var headerTrailing: some View {
        if let snapshot = weather.snapshot {
            weatherSummary(snapshot)
        }
        talkToAskButton
    }

    /// Time of day on its own line (serif, semibold title, a HubTheme
    /// accent and a small sunrise/sun/moon mark) and the first name in
    /// large serif ink beneath it. With no name, the salutation itself
    /// stays large and keeps the accent. The name shrinks to 70% before
    /// truncating at the tail. The date is a quiet subline.
    private var greetingBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            VStack(alignment: .leading, spacing: 2) {
                if let name = greeting.firstName {
                    salutationRow(large: false)
                    Text(name)
                        .font(.system(size: nameSize, weight: .bold, design: .serif))
                        .foregroundStyle(HubColor.ink)
                        .lineLimit(HomeGreetingLayout.nameLineLimit)
                        .minimumScaleFactor(CGFloat(HomeGreetingLayout.nameMinimumScaleFactor))
                        .truncationMode(.tail)
                } else {
                    salutationRow(large: true)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(greeting.spoken)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("home-greeting")

            // At accessibility sizes the weather stacks below, so the
            // date stays here; otherwise it spans the full header width
            // under the row (see `header`) so it never wraps.
            if dynamicTypeSize.isAccessibilitySize {
                dateLine
            }
        }
    }

    private var dateLine: some View {
        Text(Date.now, format: .dateTime.weekday(.wide).month(.wide).day())
            .font(.body)
            .foregroundStyle(HubColor.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.top, 2)
    }

    /// Salutation plus a small time-of-day symbol, in the period's accent
    /// (darkened or lightened just enough to read on the canvas).
    private func salutationRow(large: Bool) -> some View {
        // With a name below it, the salutation is a small secondary line;
        // with no name it stays the big hero line.
        let font: Font = large ? .largeTitle.weight(.bold) : .body.weight(.semibold)
        return HStack(alignment: .firstTextBaseline, spacing: large ? 8 : 6) {
            Image(systemName: greeting.period.symbolName)
                .font(large ? .title.weight(.semibold) : .subheadline.weight(.semibold))
                .foregroundStyle(greetingAccent)
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)
            Text(greeting.salutation)
                .font(font)
                .fontDesign(.serif)
                .foregroundStyle(greetingAccent)
                // At accessibility Dynamic Type sizes "Good morning" is wider
                // than the screen and used to be cut to "Good mor…": let it
                // wrap onto a second line there instead.
                // Wrap only at accessibility sizes; at standard sizes shrink
                // first so "Good afternoon" stays on one line like r11b.
                .lineLimit(large || dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .minimumScaleFactor(0.65)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Ochre in the morning, sage in the afternoon, plum in the evening —
    /// all from `HubColor`, bumped with `readableOnLight` so the type
    /// stays legible on the cream or charcoal canvas.
    private var greetingAccent: Color {
        let base: Color
        switch greeting.period.accentName {
        case "ochre": base = HubColor.ochre
        case "plum": base = HubColor.plum
        default: base = HubColor.sage
        }
        return base.readableOnLight(scheme: colorScheme)
    }

    /// Opens Ask already listening — a spoken front end to everything Ask
    /// can do. A soft sage wash, so it reads as part of the header, not an alert.
    private var talkToAskButton: some View {
        Button {
            Haptics.start()
            navigation.requestAskListening = true
        } label: {
            Image(systemName: "mic.fill")
                .font(.headline.weight(.bold))
                .foregroundStyle(HubColor.sage.readableOnLight(scheme: colorScheme))
                .frame(width: 44, height: 44)
                .background(HubColor.sage.opacity(colorScheme == .dark ? 0.28 : 0.18), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Talk to Ask")
        .accessibilityHint("Opens Ask and starts listening")
        .accessibilityIdentifier("home-mic")
    }

    var greeting: HomeGreeting {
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
    var onDutyBanner: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            if let shift = onDutyShift.activeShift(at: context.date) {
                OnDutyShiftBanner(shift: shift) { showingOnDutyShift = true }
                    .padding(.bottom, 12)
            }
        }
    }

    var identityCard: some View {
        HubSectionCard(icon: "person.fill.questionmark", title: "Welcome", tint: .accentColor, titleOutside: true) {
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
            HStack(alignment: .center, spacing: 6) {
                // Multicolor keeps the sun/cloud colors; the explicit ink
                // style fills the symbol's non-colored layers (moon, stars,
                // cloud outlines) so they stay visible on the dark canvas
                // instead of defaulting to a dim inherited tint.
                Image(systemName: snapshot.symbolName)
                    .font(.title2)
                    .symbolRenderingMode(.multicolor)
                    .foregroundStyle(HubColor.ink)
                Text(snapshot.temperature)
                    .font(.system(size: temperatureSize, weight: .medium, design: .rounded))
                    .foregroundStyle(HubColor.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            HStack(spacing: 6) {
                Text("H:\(snapshot.high)")
                Text("L:\(snapshot.low)")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(HubColor.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            // Visible "Weather" link is the attribution WeatherKit's terms
            // require; kept compact so it doesn't add a tall trailing column,
            // and underlined at caption size so it stays legible on the wash.
            Link("Weather", destination: weatherAttributionURL)
                .font(.footnote)
                .underline()
                .foregroundStyle(HubColor.textSecondary)
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// Compact Hearth-styled status card, shown above `HearthNowCard` only
    /// while weather is loading or has no usable snapshot, so the Home
    /// screen never just silently drops the weather feature.
    @ViewBuilder
    var weatherStatusCard: some View {
        if weather.snapshot == nil {
            HubSectionCard(icon: "cloud.sun.fill", title: "Weather", tint: HubColor.dustyBlue, titleOutside: true) {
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
                    .font(.body)
                    .foregroundStyle(HubColor.textSecondary)
            }
        } else if weather.failure == .locationDenied {
            VStack(alignment: .leading, spacing: 10) {
                Text("Turn on Location for BrightDoor to see weather")
                    .font(.body)
                    .foregroundStyle(HubColor.textSecondary)
                Button("Open Settings", action: openLocationSettings)
                    .font(.subheadline.weight(.semibold))
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("Weather unavailable right now")
                    .font(.body)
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

    var weatherAttributionURL: URL {
        URL(string: "https://weatherkit.apple.com/legal-attribution.html")!
    }

    // MARK: - Quick add

    fileprivate enum QuickAddKind: String {
        case grocery
        case todo
    }

    var quickAddCard: some View {
        HubSectionCard(icon: "plus.circle.fill", title: "Quick Add", tint: HubColor.sectionHome, titleOutside: true) {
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
                            .font(.subheadline.weight(.semibold))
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
    enum UpNextItem {
        /// `isAllDay` lets the card give an all-day fallback a quieter look.
        case event(title: String, subtitle: String, isAllDay: Bool)
        case task(title: String, subtitle: String, isOverdue: Bool)
    }

    var upNextItem: UpNextItem? {
        let now = HomeUpNext.qaNow()
        if schedule.access == .granted, schedule.hasLoaded, let choice = upNextChoice(now: now) {
            let events = schedule.comingUp
            switch choice {
            case .timedEvent(let i):
                let e = events[i]
                return .event(title: eventTitle(e.displayTitle), subtitle: HomeUpNext.timedSubtitle(start: e.start, end: e.end, now: now), isAllDay: false)
            case .tomorrowEvent(let i):
                let e = events[i]
                return .event(title: eventTitle(e.displayTitle), subtitle: HomeUpNext.timedSubtitle(start: e.start, end: e.end, now: now, tomorrow: true), isAllDay: false)
            case .allDayEvent(let i):
                return .event(title: eventTitle(events[i].displayTitle), subtitle: HomeUpNext.allDaySubtitle, isAllDay: true)
            case .task:
                break
            }
        }
        if let task = mostUrgentTask {
            return .task(title: task.displayTitle, subtitle: task.dueDescription ?? "No due date", isOverdue: task.isOverdue)
        }
        // Stores haven't loaded for real yet — fall back to the last snapshot.
        guard !schedule.hasLoaded || !reminders.hasLoaded, let cache else { return nil }
        if let cachedEvent = cache.nextEvent,
           !HomeUpNext.isAllDayLike(HomeUpNext.Event(title: cachedEvent.title, start: cachedEvent.start, end: cachedEvent.end, isAllDay: cachedEvent.isAllDay)) {
            return .event(
                title: eventTitle(cachedEvent.title),
                subtitle: HomeUpNext.timedSubtitle(start: cachedEvent.start, end: cachedEvent.end, now: now, tomorrow: !Calendar.current.isDateInToday(cachedEvent.start) && cachedEvent.start > now),
                isAllDay: false
            )
        }
        if let cachedTask = cache.mostUrgentTask {
            return .task(title: cachedTask.title, subtitle: cachedTask.dueDescription ?? "No due date", isOverdue: cachedTask.isOverdue)
        }
        return nil
    }

    private func eventTitle(_ title: String) -> String {
        HomeUpNext.stripLeadingEmoji(title)
    }

    /// Selection (see `HomeUpNext`): timed event today, then the most urgent
    /// to-do, then tomorrow's first timed event. In the evening a to-do that
    /// is only due today comes after tomorrow's event. All-day events are
    /// never picked.
    private func upNextChoice(now: Date) -> HomeUpNext.Choice? {
        let events = schedule.comingUp.map {
            HomeUpNext.Event(title: $0.displayTitle, start: $0.start, end: $0.end, isAllDay: $0.isAllDay)
        }
        return HomeUpNext.choose(
            events: events,
            hasTask: mostUrgentTask != nil,
            now: now,
            taskIsOverdue: mostUrgentTask?.isOverdue ?? false
        )
    }

    /// The event the Up next card shows, for the snapshot cache.
    private var nextEvent: CalendarEventItem? {
        guard schedule.access == .granted, schedule.hasLoaded else { return nil }
        switch upNextChoice(now: HomeUpNext.qaNow()) {
        case .timedEvent(let i), .tomorrowEvent(let i), .allDayEvent(let i):
            return schedule.comingUp[i]
        case .task, .none:
            return nil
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

    struct StatTileModel: Identifiable {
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
    }

    var statTiles: [StatTileModel] {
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
                label: "Groceries & Home",
                accessibilityLabel: grocerySummary?.accessibilityLabel,
                destinationTab: .groceries,
                isPlaceholder: isPlaceholder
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
    var grocerySummary: HomeGrocerySummary.Content? {
        reminders.hasLoaded ? HomeGrocerySummary.make(from: openGroceries) : nil
    }

    var dueTodayCount: Int {
        openTodos.filter(isDueToday).count
    }

    private var statRow: some View {
        HubSectionCard(icon: "chart.bar.fill", title: "At a Glance", tint: HubColor.sectionFamily, titleOutside: true) {
            VStack(alignment: .leading, spacing: 12) {
                // One card, three columns split by hairlines — no
                // cards-inside-a-card.
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(statTiles.enumerated()), id: \.element.id) { index, tile in
                        if index > 0 {
                            Rectangle()
                                .fill(HubColor.ink.opacity(0.10))
                                .frame(width: 0.5)
                                .padding(.vertical, 4)
                                .accessibilityHidden(true)
                        }
                        StatTileView(tile: tile) { tab in
                            navigation.tab = tab
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                if grocerySummary != nil {
                    Divider()
                    groceryPreviewLine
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
        if let grocerySummary {
            let text = grocerySummary.previewText ?? "All stocked up"
            Button {
                navigation.tab = .groceries
            } label: {
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(HubColor.textSecondary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(text)
            .accessibilityHint("Opens Groceries")
        }
    }

    private struct StatTileView: View {
        var tile: StatTileModel
        var onSelect: (HubTab) -> Void
        @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 38

        var body: some View {
            Button {
                onSelect(tile.destinationTab)
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: tile.systemImage)
                        .font(.title3.weight(.semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(tile.tint)
                        .padding(.bottom, 4)
                    Text(tile.value)
                        .font(.system(size: numberSize, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .monospacedDigit()
                        .hubNumericText()
                        .hubAnimation(Motion.standard, value: tile.value)
                        .redacted(reason: tile.isPlaceholder ? .placeholder : [])
                    Text(tile.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 2)
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
                .accessibilityLabel(tile.accessibilityLabel ?? "\(tile.value) \(tile.label)")
                .accessibilityHint(tile.destinationTab == .groceries ? "Opens Groceries" : "Opens To-dos")
            }
            .buttonStyle(HomePressableStyle())
        }
    }

    private func nextFeedCard(text: String, time: String? = nil, countdown: String? = nil) -> some View {
        Button {
            navigation.tab = .kids
        } label: {
            HubSectionCard(icon: "fork.knife", title: "Next feed", tint: HubColor.jordyn, titleOutside: true) {
                HStack(alignment: .center, spacing: 12) {
                    if let time {
                        // Big time figure with a short "Next feed" label
                        // and the countdown under it.
                        VStack(alignment: .leading, spacing: 0) {
                            Text("~\(time)")
                                .font(.system(size: nextFeedSize, weight: .semibold, design: .rounded))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            if let countdown {
                                Text(countdown)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(HubColor.jordyn)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                        }
                    } else {
                        Text(text)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HubColor.textTertiary)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text)
    }

    /// Compact, one-line locked teaser shown in place of `nextFeedCard` when
    /// `.predictions` isn't unlocked — same `HubSectionCard` shell as the
    /// unlocked version, just with a lock instead of the estimate.
    private var nextFeedLockedCard: some View {
        Button {
            showPredictionsPaywall = true
        } label: {
            HubSectionCard(icon: "fork.knife", title: "Next feed", tint: HubColor.jordyn, titleOutside: true) {
                HStack(spacing: 12) {
                    Text("Next feed prediction — BrightDoor Premium")
                        .font(.body.weight(.semibold))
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
    private func nextNapCard(text: String, range: String? = nil) -> some View {
        Button {
            navigation.tab = .kids
        } label: {
            HubSectionCard(icon: "moon.zzz.fill", title: "Next nap", tint: HubColor.jordyn, titleOutside: true) {
                HStack(spacing: 12) {
                    if let range {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("~\(range)")
                                .font(.system(size: nextFeedSize, weight: .semibold, design: .rounded))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                        }
                    } else {
                        Text(text)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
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
            HubSectionCard(icon: "moon.zzz.fill", title: "Next nap", tint: HubColor.jordyn, titleOutside: true) {
                HStack(spacing: 12) {
                    Text("Next nap prediction — BrightDoor Premium")
                        .font(.body.weight(.semibold))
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
    var showsFirstKidNextFeed: Bool {
        familyProfile.isFirstKid(familyProfile.selectedKidID)
    }

    private var tasksDueToday: [ReminderItem] {
        openTodos.filter { $0.isOverdue || isDueToday($0) }
    }

    private func completedToday(_ items: [ReminderItem]) -> [ReminderItem] {
        items.filter { $0.isCompleted && $0.completionDate.map(Calendar.current.isDateInToday) == true }
    }

    var showsTodayTimeline: Bool {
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

    var todayTimelineSection: some View {
        TodayTimelineSection(
            items: todayTimelineItems,
            now: HomeUpNext.qaNow(),
            onToggleReminder: toggleTask,
            onSelectEvent: { navigation.tab = .schedule },
            onSelectBaby: { navigation.tab = .kids },
            onSelectTask: { navigation.tab = .todos }
        )
    }

    func shortTime(_ event: CalendarEventItem) -> String {
        if event.isAllDay { return "All day" }
        return event.start.formatted(date: .omitted, time: .shortened)
    }

    // MARK: - This week outlook

    /// Whether the Tonight card has anything to show. Lives here because
    /// the calendar store is private to this file (the iPad layout in
    /// HomeSkyContent.swift needs it to avoid an empty grid slot).
    var tonightPlanAvailable: Bool {
        !TonightPlanBuilder.make(
            reminders: reminders,
            schedule: schedule,
            adults: familyProfile.profile?.adults ?? []
        ).isEmpty
    }

    /// Events through the next six days. `CalendarStore` already loads this horizon.
    var weekEvents: [CalendarEventItem] {
        guard schedule.access == .granted, schedule.hasLoaded else { return [] }
        return schedule.comingUp
    }

    private var weekEnd: Date {
        let today = Calendar.current.startOfDay(for: Date())
        return Calendar.current.date(byAdding: .day, value: 7, to: today) ?? today
    }

    var weekTasksDue: [ReminderItem] {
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
    var weekDays: [Date] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    func events(on day: Date) -> [CalendarEventItem] {
        let calendar = Calendar.current
        return weekEvents
            .filter { $0.occurs(on: day, calendar: calendar) }
            .sorted { lhs, rhs in
                if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay && !rhs.isAllDay }
                if lhs.start != rhs.start { return lhs.start < rhs.start }
                return lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle) == .orderedAscending
            }
    }

    func tasks(on day: Date) -> [ReminderItem] {
        let calendar = Calendar.current
        return weekTasksDue.filter { item in
            guard let due = item.dueDate else { return false }
            return calendar.isDate(due, inSameDayAs: day)
        }
    }

    @ViewBuilder
    var weekOutlookCard: some View {
      if skyEnabled {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                SkySectionTitle("This week")
                Spacer()
                Button {
                    navigation.tab = .schedule
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(HubColor.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("See full schedule")
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    ForEach(weekDays, id: \.self) { day in
                        SkyWeekDay(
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
            .skyCard()
        }
      } else {
        HubSectionCard(icon: "calendar.badge.clock", title: "This week", tint: HubColor.sectionSchedule, titleOutside: true) {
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
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .fixedSize(horizontal: true, vertical: false)
                        Text(event.displayTitle)
                            .font(.body.weight(.semibold))
                            .lineLimit(2)
                    }
                }
                ForEach(dayTasks) { item in
                    HStack(spacing: 10) {
                        Image(systemName: "checklist")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HubColor.sectionTodos)
                            .frame(width: 20, alignment: .leading)
                        Text(item.displayTitle)
                            .font(.body.weight(.semibold))
                            .lineLimit(2)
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
    var sundayDigestCard: some View {
        Button {
            navigation.showWeeklyReview = true
        } label: {
            HubSectionCard(icon: "sparkles.rectangle.stack.fill", title: "Sunday digest", tint: HubColor.sectionFamily, titleOutside: true) {
                HStack(spacing: 12) {
                    Text(isSunday ? "This week, wrapped — ready to read" : "See last week's recap and what's next")
                        .font(.body.weight(.semibold))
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

extension HomeView {
    /// 0 while the sky is behind the header, 1 once it has scrolled away
    /// (smooth ramp between 60pt and 140pt of scroll).
    var skyHeaderProgress: CGFloat {
        min(max((skyOffset - 60) / 80, 0), 1)
    }
}

/// r20: on Sky Home the system navigation bar (and its toolbar items) is
/// hidden and Home draws its own pinned `SkyHomeHeader` instead. The other
/// Home variants keep the r18/r19 system toolbar unchanged.
private struct SkyHomeChrome: ViewModifier {
    var sky: Bool
    var progress: CGFloat
    var inkOverSky: Bool = false
    @Binding var showingSettings: Bool
    var onDutyShift: () -> Void
    var handoff: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(HubNavigation.self) private var navigation

    /// White over the dark sky in light mode; dark once the cream header is
    /// in place. Dark mode, and any other selected tab, keeps the default.
    private var statusLightContent: Bool? {
        guard colorScheme == .light, navigation.tab == .home else { return nil }
        // r23: on the pale morning/day sky the status bar is dark, like the
        // ink header; on evening/night skies it stays white until scrolled.
        if inkOverSky { return false }
        return progress < 0.5
    }

    func body(content: Content) -> some View {
        if sky {
            content
                .safeAreaInset(edge: .top, spacing: 0) {
                    SkyHomeHeader(
                        progress: progress,
                        showingSettings: $showingSettings,
                        onDutyShift: onDutyShift,
                        handoff: handoff,
                        inkOverSky: inkOverSky
                    )
                    // The header row keeps its size at accessibility text
                    // sizes so the logo, wordmark and buttons stay on one line.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
                .toolbar(.hidden, for: .navigationBar)
                .background(
                    SkyStatusBarStyle(lightContent: statusLightContent)
                        .frame(width: 0, height: 0)
                        .allowsHitTesting(false)
                )
        } else {
            content
                .environment(\.skyToolbarLight, false)
                .sageBrandToolbar(title: "Home")
                .modifier(HomeMoreMenu(onDutyShift: onDutyShift, handoff: handoff))
        }
    }
}

/// Sky Home draws its own gear, so it only attaches the Settings sheet;
/// other variants keep the shared gear toolbar button.
private struct HomeSettingsAttachment: ViewModifier {
    var sky: Bool
    @Binding var showingSettings: Bool
    func body(content: Content) -> some View {
        if sky {
            content.hubSettingsSheet(isPresented: $showingSettings)
        } else {
            content.hubSettings(isPresented: $showingSettings)
        }
    }
}

private struct HomeMoreMenu: ViewModifier {
    var onDutyShift: () -> Void
    var handoff: () -> Void

    private var menu: some View {
        Menu {
            Button(action: onDutyShift) {
                Label("On-duty shift", systemImage: "moon.stars.fill")
            }
            Button(action: handoff) {
                Label("Hand off", systemImage: "arrow.left.arrow.right.circle")
            }
        } label: {
            SageToolbarIcon(systemName: "ellipsis.circle", light: true)
        }
        .accessibilityLabel("More")
    }

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.toolbar {
                ToolbarItem(id: "home.more", placement: .topBarTrailing) { menu }
                    .sharedBackgroundVisibility(.hidden)
            }
        } else {
            content.toolbar {
                ToolbarItem(id: "home.more", placement: .topBarTrailing) { menu }
            }
        }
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
                Text(day, format: .dateTime.weekday(.abbreviated))
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(isSelected ? .white : .secondary)
                Text(day, format: .dateTime.day())
                    .font(.title3.weight(.bold))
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
                        .font(.subheadline.weight(.bold))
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
                    .font(.title2.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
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
        case .event(let title, _, _): return title
        case .task(let title, _, _): return title
        }
    }

    private var subtitle: String {
        switch item {
        case .event(_, let subtitle, _): return subtitle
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


/// Reports the width offered to the Home header, so stacking can use a
/// point threshold instead of the compact size class (which is every iPhone).
private struct HomeHeaderWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

// MARK: - Round 16 alternative layouts (A / B / C)

extension HomeView {
    private var variant: HomeVariant { HomeVariant.current }
    private var vInk: Color { variant == .b ? HVColor.bInk : HVColor.ink }
    private var vSecondary: Color { variant == .b ? HVColor.bSecondary : HVColor.secondary }
    private var vAccent: Color { variant == .b ? HVColor.bAccent : HVColor.accent }

    @ViewBuilder
    var variantContent: some View {
        switch variant {
        case .c:
            variantCContent
        default:
            variantListContent
        }
    }

    /// Sections below the hero, in the classic order, shared by A and B.
    @ViewBuilder
    private var variantSections: some View {
        if !statTiles.isEmpty {
            variantGlance
        }
        VStack(alignment: .leading, spacing: 0) {
            onDutyBanner
            VStack(alignment: .leading, spacing: 22) {
                HearthNowCard()
                variantPredictions
            }
        }
        variantUpNext
        if showsTodayTimeline {
            todayTimelineSection
        }
        if reminders.access == .granted && reminders.hasLoaded {
            quickAddCard
        }
        TonightPlanCard()
        if showDeferredSections, !weekEvents.isEmpty || !weekTasksDue.isEmpty {
            weekOutlookCard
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
        if settings.householdPerson == nil, !(familyProfile.profile?.adults ?? []).isEmpty {
            identityCard
        }
    }

    private var variantListContent: some View {
        VStack(alignment: .leading, spacing: variant == .b ? 16 : 26) {
            variantHero
            weatherStatusCard
            variantSections
        }
    }

    // MARK: Hero

    private var variantHero: some View {
        let stacks = dynamicTypeSize.isAccessibilitySize
        return VStack(alignment: .leading, spacing: variant == .b ? 18 : 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(Date.now, format: .dateTime.weekday(.wide).month(.wide).day())
                    .font(.body.weight(.medium))
                    .foregroundStyle(vSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                talkToAskButton
            }
            let layout = stacks
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Text(greeting.salutation + (greeting.firstName == nil ? "" : ","))
                        .font(.title3.weight(.medium))
                        .foregroundStyle(vSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let name = greeting.firstName {
                        Text(name)
                            .font(.system(size: variant == .b ? 46 : 44, weight: variant == .b ? .light : .semibold))
                            .tracking(-1)
                            .foregroundStyle(vInk)
                            .lineLimit(HomeGreetingLayout.nameLineLimit)
                            .minimumScaleFactor(CGFloat(HomeGreetingLayout.nameMinimumScaleFactor))
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(greeting.spoken)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("home-greeting")
                .frame(maxWidth: .infinity, alignment: .leading)
                if let snapshot = weather.snapshot {
                    variantWeather(snapshot, alignment: stacks ? .leading : .trailing)
                }
            }
            variantStateLine
        }
        .padding(.top, 4)
        .padding(.bottom, variant == .a ? 4 : 8)
    }

    private func variantWeather(_ snapshot: WeatherStore.Snapshot, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: snapshot.symbolName)
                    .font(.title2.weight(.regular))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(vInk)
                Text(snapshot.temperature)
                    .font(.system(size: variant == .b ? 60 : 54, weight: variant == .b ? .thin : .regular))
                    .tracking(-1.5)
                    .foregroundStyle(vInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Text("H \(snapshot.high)   L \(snapshot.low)")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(vSecondary)
                .lineLimit(1)
            Link("Weather", destination: weatherAttributionURL)
                .font(.footnote)
                .underline()
                .foregroundStyle(vSecondary)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// One line that sums up the day: counts and the next feed.
    private var variantStateParts: [String] {
        var parts: [String] = []
        if reminders.access == .granted {
            let overdue = reminders.hasLoaded ? reminders.overdueCount : (cache?.overdueCount ?? 0)
            let due = reminders.hasLoaded ? dueTodayCount : (cache?.dueTodayCount ?? 0)
            if overdue > 0 { parts.append("\(overdue) overdue") }
            parts.append("\(due) due today")
        }
        if showsFirstKidNextFeed, entitlements.isUnlocked(.predictions) {
            if let next = jack.summary?.nextFeed {
                parts.append("next feed \(next.timeText)")
            }
        }
        if let item = upNextItem {
            switch item {
            case .event(let title, let subtitle, _): parts.append("\(title) \(subtitle.lowercased() == "all day" ? "" : subtitle)".trimmingCharacters(in: .whitespaces))
            case .task: break
            }
        }
        return parts
    }

    @ViewBuilder
    private var variantStateLine: some View {
        let parts = variantStateParts
        if !parts.isEmpty {
            Text(parts.joined(separator: "  ·  "))
                .font(.system(.title3, weight: .medium))
                .foregroundStyle(vInk)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
    }

    // MARK: At a glance

    private var variantGlance: some View {
        HomeVariantSection(title: "At a Glance") {
            VStack(alignment: .leading, spacing: 14) {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(statTiles) { tile in
                            variantGlanceCell(tile, horizontal: true)
                        }
                    }
                } else {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(Array(statTiles.enumerated()), id: \.element.id) { index, tile in
                            if index > 0 && variant != .c {
                                Rectangle().fill(HVColor.hairline).frame(width: 0.5).padding(.vertical, 6)
                            }
                            variantGlanceCell(tile, horizontal: false)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                if let grocerySummary {
                    let text = grocerySummary.previewText ?? "All stocked up"
                    Button {
                        navigation.tab = .groceries
                    } label: {
                        Text(text)
                            .font(.subheadline)
                            .foregroundStyle(vSecondary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func variantGlanceCell(_ tile: StatTileModel, horizontal: Bool) -> some View {
        Button {
            navigation.tab = tile.destinationTab
        } label: {
            let layout = horizontal
                ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 14))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            layout {
                Text(tile.value)
                    .font(.system(size: variant == .b ? 46 : 40, weight: variant == .b ? .thin : (variant == .c ? .semibold : .regular)))
                    .monospacedDigit()
                    .tracking(-1)
                    .foregroundStyle(vInk)
                    .redacted(reason: tile.isPlaceholder ? .placeholder : [])
                Text(tile.label)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(vSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, horizontal ? 0 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tile.accessibilityLabel ?? "\(tile.value) \(tile.label)")
    }

    // MARK: Predictions

    @ViewBuilder
    private var variantPredictions: some View {
        if showsFirstKidNextFeed {
            if entitlements.isUnlocked(.predictions) {
                if let nextFeed = jack.summary?.nextFeed {
                    variantPrediction(title: "Next feed", figure: "~\(nextFeed.timeText)", detail: nextFeed.countdownText, fallback: nextFeed.displayText, locked: false)
                } else if jack.summary == nil, let text = cache?.babyNextFeedText {
                    variantPrediction(title: "Next feed", figure: nil, detail: nil, fallback: text, locked: false)
                }
                if let nextNap = jack.summary?.nextNap {
                    variantPrediction(title: "Next nap", figure: "~\(nextNap.rangeText)", detail: nil, fallback: nextNap.displayText, locked: false)
                } else if jack.summary == nil, let text = cache?.babyNextNapText {
                    variantPrediction(title: "Next nap", figure: nil, detail: nil, fallback: text, locked: false)
                }
            } else {
                if jack.summary?.nextFeed != nil {
                    variantPrediction(title: "Next feed", figure: nil, detail: nil, fallback: "BrightDoor Premium", locked: true)
                }
                if jack.summary?.nextNap != nil {
                    variantPrediction(title: "Next nap", figure: nil, detail: nil, fallback: "BrightDoor Premium", locked: true)
                }
            }
        }
    }

    private func variantPrediction(title: String, figure: String?, detail: String?, fallback: String, locked: Bool) -> some View {
        Button {
            if locked { showPredictionsPaywall = true } else { navigation.tab = .kids }
        } label: {
            HomeVariantSection(title: title) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    if let figure {
                        Text(figure)
                            .font(.system(size: 36, weight: variant == .b ? .light : .semibold))
                            .tracking(-0.8)
                            .foregroundStyle(vInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        if let detail {
                            Text(detail)
                                .font(.body.weight(.medium))
                                .foregroundStyle(vAccent)
                                .lineLimit(1)
                        }
                    } else {
                        if locked {
                            Image(systemName: "lock")
                                .font(.body)
                                .foregroundStyle(vSecondary)
                        }
                        Text(fallback)
                            .font(.title3.weight(.medium))
                            .foregroundStyle(vInk)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(vSecondary)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(locked ? "\(title) prediction, BrightDoor Premium" : fallback)
    }

    // MARK: Up next

    @ViewBuilder
    private var variantUpNext: some View {
        if let item = upNextItem {
            let (title, subtitle, kicker): (String, String, String) = {
                switch item {
                case .event(let t, let s, _): return (t, s, "Up next")
                case .task(let t, let s, let overdue): return (t, s, overdue ? "Overdue" : "Due soon")
                }
            }()
            Button {
                switch item {
                case .event: navigation.tab = .schedule
                case .task: navigation.tab = .todos
                }
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(kicker)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(variant == .b ? HVColor.bAccent : HVColor.accent)
                        Spacer()
                        Image(systemName: "arrow.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(vSecondary)
                    }
                    Text(title)
                        .font(.system(.title, weight: .semibold))
                        .tracking(-0.5)
                        .foregroundStyle(vInk)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                    Text(subtitle)
                        .font(.body.weight(.medium))
                        .foregroundStyle(vSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(variant == .a ? 0 : 18)
                .padding(.top, variant == .a ? 6 : 0)
                .background {
                    if variant == .a {
                        VStack { Rectangle().fill(HVColor.hairline).frame(height: 0.5); Spacer() }
                    } else if variant == .b {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.white.opacity(0.07))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
                    } else {
                        RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HVColor.cTile)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: C — tiles grid

    private var variantCContent: some View {
        let ax = dynamicTypeSize.isAccessibilitySize
        let columns = ax ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        return VStack(alignment: .leading, spacing: 10) {
            variantCHeader
            weatherStatusCard
            onDutyBanner
            variantUpNext
            LazyVGrid(columns: columns, spacing: 10) {
                if !statTiles.isEmpty {
                    ForEach(statTiles.prefix(2)) { tile in
                        variantCCountTile(tile)
                    }
                }
                if reminders.access == .granted, let grocerySummary {
                    variantCGroceriesTile(grocerySummary)
                }
                variantCWeatherTile
                variantCPredictionTiles
            }
            HearthNowCard()
            if showsTodayTimeline {
                todayTimelineSection
            }
            if reminders.access == .granted && reminders.hasLoaded {
                quickAddCard
            }
            TonightPlanCard()
            if showDeferredSections, !weekEvents.isEmpty || !weekTasksDue.isEmpty {
                weekOutlookCard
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
            if settings.householdPerson == nil, !(familyProfile.profile?.adults ?? []).isEmpty {
                identityCard
            }
        }
    }

    private var variantCHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(greeting.salutation + (greeting.firstName == nil ? "" : ","))
                    .font(.body.weight(.medium))
                    .foregroundStyle(HVColor.secondary)
                if let name = greeting.firstName {
                    Text(name)
                        .font(.system(size: 36, weight: .bold))
                        .tracking(-0.8)
                        .foregroundStyle(HVColor.ink)
                        .lineLimit(HomeGreetingLayout.nameLineLimit)
                        .minimumScaleFactor(CGFloat(HomeGreetingLayout.nameMinimumScaleFactor))
                }
                Text(Date.now, format: .dateTime.weekday(.wide).month(.wide).day())
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HVColor.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(greeting.spoken)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("home-greeting")
            Spacer(minLength: 8)
            talkToAskButton
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 6)
    }

    private func variantCTile<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 124, maxHeight: .infinity, alignment: .topLeading)
            .background(HVColor.cTile, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func variantCCountTile(_ tile: StatTileModel) -> some View {
        Button {
            navigation.tab = tile.destinationTab
        } label: {
            variantCTile {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tile.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HVColor.secondary)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Text(tile.value)
                        .font(.system(size: 44, weight: .semibold))
                        .monospacedDigit()
                        .tracking(-1)
                        .foregroundStyle(HVColor.ink)
                        .redacted(reason: tile.isPlaceholder ? .placeholder : [])
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tile.accessibilityLabel ?? "\(tile.value) \(tile.label)")
    }

    private func variantCGroceriesTile(_ summary: HomeGrocerySummary.Content) -> some View {
        Button {
            navigation.tab = .groceries
        } label: {
            variantCTile {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Groceries & Home")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HVColor.secondary)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Text("\(summary.neededCount)")
                        .font(.system(size: 44, weight: .semibold))
                        .monospacedDigit()
                        .tracking(-1)
                        .foregroundStyle(HVColor.ink)
                    if let preview = summary.previewText {
                        Text(preview)
                            .font(.subheadline)
                            .foregroundStyle(HVColor.secondary)
                            .lineLimit(2)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var variantCWeatherTile: some View {
        variantCTile {
            VStack(alignment: .leading, spacing: 2) {
                Text("Weather")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HVColor.secondary)
                Spacer(minLength: 8)
                if let snapshot = weather.snapshot {
                    HStack(alignment: .center, spacing: 6) {
                        Image(systemName: snapshot.symbolName)
                            .font(.title3)
                            .symbolRenderingMode(.monochrome)
                            .foregroundStyle(HVColor.ink)
                        Text(snapshot.temperature)
                            .font(.system(size: 44, weight: .semibold))
                            .tracking(-1)
                            .foregroundStyle(HVColor.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    Text("H \(snapshot.high)   L \(snapshot.low)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(HVColor.secondary)
                    Link("Weather", destination: weatherAttributionURL)
                        .font(.footnote)
                        .underline()
                        .foregroundStyle(HVColor.secondary)
                } else {
                    Text("—")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(HVColor.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var variantCPredictionTiles: some View {
        if showsFirstKidNextFeed {
            if entitlements.isUnlocked(.predictions) {
                if let nextFeed = jack.summary?.nextFeed {
                    variantCPredictionTile(title: "Next feed", figure: nextFeed.timeText, detail: nextFeed.countdownText, locked: false)
                } else if jack.summary == nil, let text = cache?.babyNextFeedText {
                    variantCPredictionTile(title: "Next feed", figure: nil, detail: text, locked: false)
                }
                if let nextNap = jack.summary?.nextNap {
                    variantCPredictionTile(title: "Next nap", figure: nextNap.rangeText, detail: nil, locked: false)
                } else if jack.summary == nil, let text = cache?.babyNextNapText {
                    variantCPredictionTile(title: "Next nap", figure: nil, detail: text, locked: false)
                }
            } else {
                if jack.summary?.nextFeed != nil {
                    variantCPredictionTile(title: "Next feed", figure: nil, detail: "BrightDoor Premium", locked: true)
                }
                if jack.summary?.nextNap != nil {
                    variantCPredictionTile(title: "Next nap", figure: nil, detail: "BrightDoor Premium", locked: true)
                }
            }
        }
    }

    private func variantCPredictionTile(title: String, figure: String?, detail: String?, locked: Bool) -> some View {
        Button {
            if locked { showPredictionsPaywall = true } else { navigation.tab = .kids }
        } label: {
            variantCTile {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HVColor.secondary)
                    Spacer(minLength: 8)
                    if let figure {
                        Text(figure)
                            .font(.system(size: 28, weight: .semibold))
                            .tracking(-0.6)
                            .foregroundStyle(HVColor.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                    if let detail {
                        Text(detail)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(locked ? HVColor.secondary : HVColor.accent)
                            .lineLimit(2)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }
}
