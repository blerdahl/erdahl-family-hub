import Charts
import SwiftUI
import UIKit

/// The Kids tab: a child picker + name/age header, three tappable "Right
/// now" cards for logging a feed/sleep/diaper without leaving this screen,
/// a merged "Today" timeline with daily totals, and two collapsed groups
/// ("Growth & health", "Memories") that push to the existing full section
/// screens. Works entirely on BrightDoor's own native log.
private enum KidsPushedSection: String, Hashable, Identifiable {
    case growth, teeth, vaccines, health, solids, sleepPatterns, thisWeek, weeklyTrends
    case milestones, memories, monthlyRecap
    var id: String { rawValue }
}

struct JackView: View {
    @Environment(JackStore.self) private var jack
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(HubNavigation.self) private var navigation
    @Environment(HubSettings.self) private var settings
    @Environment(MilestonePhotoStore.self) private var photos
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(OnDutyShiftStore.self) private var onDutyShift
    @Environment(JackGrowthStore.self) private var growth
    @Environment(JackMemoryStore.self) private var memories
    @Environment(JackVaccineStore.self) private var jackVaccines
    @Environment(NursingTimerStore.self) private var nursingTimer
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hubIPadWide) private var iPadWide

    @State private var showingHandoff = false
    @State private var growthHealthExpanded = false
    @State private var memoriesExpanded = false
    @State private var showingFamilyEdit = false
    @State private var familyEditStartsWithNewChild = false
    @State private var showingSettings = false
    @State private var showingPDFPaywall = false
    @State private var showingEmptyBabyBookAlert = false
    @State private var pdfTarget: PDFViewerTarget?
    @State private var showingFeedAmountSheet = false
    @State private var showingFeedEditor = false
    @State private var diaperEditorLaunch: DiaperEditorLaunch?
    @State private var showingSleepEditor = false
    @State private var showingDiaperChoice = false
    @State private var pendingUndo: QuickLogUndo?
    @State private var editingEntry: TodayEditTarget?
    @State private var showPredictionsPaywall = false
    @State private var showingOnDutyShift = false
    @State private var pushedSection: KidsPushedSection?
    /// Bumped once a minute so the nap-window section appears/disappears as
    /// the estimate does, without a data change.
    @State private var napWindowClock = Date()
    @State private var iPadWidth: CGFloat = 0
    @State private var iPadHeight: CGFloat = 0

    var body: some View {
        NavigationStack {
            kidsRootContent
                .navigationDestination(item: $pushedSection) { section in
                    pushedDestination(section)
                }
        }
        // Lets any pushed Kids section's `MissingBirthdayPrompt` open the
        // same Family edit sheet this screen already owns, without each
        // section presenting its own copy — see `openFamilyEdit`.
        .environment(\.openFamilyEdit) {
            familyEditStartsWithNewChild = false
            showingFamilyEdit = true
        }
        .task {
            await jack.restoreIfNeeded()
            await reminders.prepare()
            await schedule.prepare()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                jack.recomputeFromCache()
            }
        }
    }

    /// Everything that belongs to the Kids tab's own root screen — the
    /// list, its toolbar, and every sheet it presents — kept separate from
    /// `.navigationDestination` above (which lives on the `NavigationStack`
    /// itself, not on this content) so a pushed section screen never ends
    /// up sharing this view's toolbar registration. Growth/Milestones/
    /// Memories used to inherit this screen's trailing toolbar items on
    /// top of their own (TestFlight 11501: duplicated export buttons on
    /// pushed Kids screens).
    private var usesIPadLandscapeKids: Bool {
        iPadWide && iPadHeight > 0 && iPadWidth > iPadHeight && !dynamicTypeSize.isAccessibilitySize
    }

    private var iPadLandscapeKidsContent: some View {
        let rows = todayRows(now: Date())
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if (familyProfile.profile?.kids.count ?? 0) > 1 {
                    SageKidSwitcher(kids: familyProfile.profile?.kids ?? [], selection: kidSelection)
                }
                standardNameHeader
                VStack(alignment: .leading, spacing: 14) {
                            if let pregnancy = familyProfile.profile?.expectedBaby {
                                PregnancyCard(pregnancy: pregnancy)
                            }
                            if let shift = onDutyShift.activeShift() {
                                OnDutyShiftBanner(shift: shift) { showingOnDutyShift = true }
                            }
                // Two equal-width columns on a Grid. The top row pairs the
                // predicted-next-feed card with the "Today so far" chart card;
                // both get a section-header line above them and stretch to the
                // same height, so the row below starts on one line in both columns.
                Grid(alignment: .topLeading, horizontalSpacing: 20, verticalSpacing: 14) {
                    GridRow {
                        VStack(alignment: .leading, spacing: 8) {
                            SageSectionHeader("Next feed")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityAddTraits(.isHeader)
                                TimelineView(.periodic(from: .now, by: 30)) { context in
                                    heroCard(now: context.date)
                                }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        VStack(alignment: .leading, spacing: 8) {
                            SageSectionHeader("Today so far")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityAddTraits(.isHeader)
                            TimelineView(.periodic(from: .now, by: 60)) { context in
                                todayCard(now: context.date)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    .environment(\.hubFillCardHeight, true)

                    GridRow {
                        // Left column: quick-log tiles and supplies.
                        VStack(alignment: .leading, spacing: 14) {
                            VStack(alignment: .leading, spacing: 8) {
                                SageSectionHeader("Latest")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .accessibilityAddTraits(.isHeader)
                                TimelineView(.periodic(from: .now, by: 30)) { context in
                                    HStack(spacing: 10) {
                                        feedCard(now: context.date)
                                        sleepCard(now: context.date)
                                        diaperCard(now: context.date)
                                    }
                                    .coachAnchor("kids.logTiles")
                                }
                                if nursingTimer.session != nil {
                                    NursingProgressChip { showingFeedAmountSheet = true }
                                }
                            }
                            if KidsSectionVisibility.showsFormulaSupply(hasSelectedKid: familyProfile.selectedKid != nil) {
                                FormulaSupplyCard()
                            }
                            if KidsSectionVisibility.showsDiaperSupply(nudgesEnabled: settings.supplyNudgesEnabled, hasSelectedKid: familyProfile.selectedKid != nil) {
                                DiaperSupplyCard()
                            }
                            if KidsSectionVisibility.showsNapWindow(estimatedWindowStart: napWindowStart) {
                                NapWindowCard()
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)

                        // Right column: today's log, handoff, and sections.
                        VStack(alignment: .leading, spacing: 14) {
                                if !rows.isEmpty {
                                    VStack(spacing: 0) {
                                        ForEach(rows) { row in
                                            todayRowView(row)
                                                .padding(.horizontal, 14)
                                        }
                                    }
                                    .padding(.vertical, 4)
                                    .sageCard()
                                }
                            Button {
                                showingHandoff = true
                            } label: {
                                kidsCardRowLabel(title: "Handoff", systemName: "arrow.left.arrow.right.circle.fill", tint: HubColor.amber)
                            }
                            .buttonStyle(.plain)
                            .id("kids.handoff")

                            VStack(spacing: 8) {
                                kidsExpandableHeader(
                                    title: "Growth & health",
                                    systemName: "heart.text.square.fill",
                                    tint: HubColor.sage,
                                    isExpanded: $growthHealthExpanded,
                                    identifier: "disclosure-growth-health"
                                )
                                if growthHealthExpanded {
                                    kidsNestedRowsCard {
                                        navRow(title: "Growth", systemName: "chart.line.uptrend.xyaxis", tint: HubColor.sage, subtitle: growthPreviewText, identifier: "nav-growth", showSeparator: false, section: .growth)
                                        navRow(title: "Teeth", systemName: "mouth.fill", tint: HubColor.sage, section: .teeth)
                                        navRow(title: "Vaccines", systemName: "syringe.fill", tint: HubColor.sage, section: .vaccines)
                                        navRow(title: "Health", systemName: "pills.fill", tint: HubColor.sage, section: .health)
                                        navRow(title: "Solids", systemName: "fork.knife", tint: HubColor.sage, section: .solids)
                                        if hasSleepPatternData {
                                            navRow(title: "Sleep patterns", systemName: "moon.zzz.fill", tint: HubColor.sage, section: .sleepPatterns)
                                        }
                                        navRow(title: "This week", systemName: "calendar", tint: HubColor.sage, section: .thisWeek)
                                        if effectiveDashboard != nil {
                                            navRow(title: "Weekly trends", systemName: "chart.bar.fill", tint: HubColor.sage, section: .weeklyTrends)
                                        }
                                    }
                                    .transition(Motion.expand(reduceMotion))
                                }
                            }
                            .id("kids.growthHealth")

                            VStack(spacing: 8) {
                                kidsExpandableHeader(
                                    title: "Memories",
                                    systemName: "sparkles",
                                    tint: HubColor.plum,
                                    isExpanded: $memoriesExpanded,
                                    identifier: "disclosure-memories"
                                )
                                if memoriesExpanded {
                                    kidsNestedRowsCard {
                                        navRow(title: "Milestones", systemName: "star.fill", tint: HubColor.plum, subtitle: milestonesPreviewText, identifier: "nav-milestones", showSeparator: false, section: .milestones)
                                        navRow(title: "Memories", systemName: "photo.on.rectangle.angled", tint: HubColor.plum, subtitle: memoriesPreviewText, identifier: "nav-memories", section: .memories)
                                        navRow(title: "Monthly recap", systemName: "gift.fill", tint: HubColor.plum, section: .monthlyRecap)
                                    }
                                    .transition(Motion.expand(reduceMotion))
                                }
                            }
                            .id("kids.memories")
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
                }
            }
            .padding(.horizontal, HubIPadMetrics.dashboardPadding)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
    }

    private var kidsRootContent: some View {
        ScrollViewReader { proxy in
        Group {
            if usesIPadLandscapeKids {
                iPadLandscapeKidsContent
            } else {
                List {
                    headerSection
                    pregnancySection
                    onDutySection
                    heroSection
                    rightNowSection
                    todaySection
                    if KidsSectionVisibility.showsFormulaSupply(hasSelectedKid: familyProfile.selectedKid != nil) {
                        formulaSupplySection
                    }
                    if KidsSectionVisibility.showsDiaperSupply(nudgesEnabled: settings.supplyNudgesEnabled, hasSelectedKid: familyProfile.selectedKid != nil) {
                        diaperSupplySection
                    }
                    if KidsSectionVisibility.showsNapWindow(estimatedWindowStart: napWindowStart) {
                        napWindowSection
                    }
                    handoffSection
                    growthHealthSection
                    memoriesSection
                }
                .listStyle(.plain)
                .contentMargins(.top, 12, for: .scrollContent)
                .hubReadableWidth()
            }
        }
        .background {
            GeometryReader { geo in
                Color.clear
                    .preference(key: HomeSkyWidthKey.self, value: geo.size.width)
                    .preference(key: HomeSkyHeightKey.self, value: geo.size.height)
            }
        }
        .onPreferenceChange(HomeSkyWidthKey.self) { width in
            if width > 0 { iPadWidth = width }
        }
        .onPreferenceChange(HomeSkyHeightKey.self) { height in
            if height > 0 { iPadHeight = height }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                napWindowClock = Date()
            }
        }
        // The nap card cancels its own reminder when its estimate goes away,
        // but it is no longer in the list then; do it here.
        .task(id: napWindowStart) {
            if napWindowStart == nil, let kidID = familyProfile.selectedKid?.id {
                NapWindowNotifier.cancel(kidID: kidID)
            }
        }
        .sageTabBarClearance()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let pendingUndo {
                QuickLogUndoBar(undo: pendingUndo, onUndo: undo)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 8)
            }
        }
        .sageCustomLeadingToolbar(title: familyProfile.kidName) {
            phoneKidsLeadingToolbar
        }
        .hubCanvas()
        // iPad: paint the full detail area with the app background so portrait
        // readable-width margins never fall back to the NavigationStack's white.
        .background(HubBackground().ignoresSafeArea())
        .toolbar {
            // Export/overflow only here. The Settings gear comes from
            // `.hubSettings(isPresented:)` below so it is the rightmost
            // item in its own glass group on every tab (TestFlight
            // 27101). Keep this menu to one visible trailing control —
            // a 3rd+ item still gets collapsed by the system into a
            // plain "…" that renders blank for custom `SageToolbarIcon`
            // labels (TestFlight 8301 item 6). Stable `id` so the
            // system never confuses this screen's item with a pushed
            // section screen's own (TestFlight 11501).
            ToolbarItem(id: "kids.export", placement: .topBarTrailing) {
                Menu {
                    Menu {
                        Button("Last 30 Days") { exportPediatricianPDF(period: .last30Days) }
                        Button("Last 90 Days") { exportPediatricianPDF(period: .last90Days) }
                        Button("Since Birth") { exportPediatricianPDF(period: .allTime) }
                    } label: {
                        Label("Pediatrician PDF", systemImage: "doc.richtext")
                    }
                    Button {
                        exportBabyBookPDF()
                    } label: {
                        Label("Baby Book PDF", systemImage: "book.closed.fill")
                    }
                    ShareLink(item: todaySummaryText) {
                        Label("Share Summary", systemImage: "square.and.arrow.up")
                    }
                    Divider()
                    Button {
                        toggleNightMode()
                    } label: {
                        Label(
                            nightModeIsActive ? "Turn Off 3 AM Mode" : "Turn On 3 AM Mode",
                            systemImage: nightModeIsActive ? "moon.fill" : "moon"
                        )
                    }
                    Button {
                        showingOnDutyShift = true
                    } label: {
                        Label("On-Duty Shift", systemImage: "moon.stars.fill")
                    }
                    Divider()
                    Button {
                        showingHandoff = true
                    } label: {
                        Label("Hand off", systemImage: "arrow.left.arrow.right.circle")
                    }
                    Divider()
                    Button {
                        familyEditStartsWithNewChild = false
                        showingFamilyEdit = true
                    } label: {
                        Label("Edit \(familyProfile.kidName)", systemImage: "pencil")
                    }
                    Button {
                        familyEditStartsWithNewChild = true
                        showingFamilyEdit = true
                    } label: {
                        Label("Add Child", systemImage: "person.badge.plus")
                    }
                } label: {
                    SageToolbarIcon(systemName: "square.and.arrow.up")
                        .coachAnchor("kids.export")
                }
                .accessibilityLabel("Share or export")
                .accessibilityIdentifier("kids.export")
            }
        }
        .hubSettings(isPresented: $showingSettings)
        .sheet(isPresented: $showingHandoff) {
            HandoffView()
        }
        .sheet(isPresented: $showingOnDutyShift) {
            OnDutyShiftSheet()
        }
        .sheet(isPresented: $showingFamilyEdit) {
            if let profile = familyProfile.profile {
                NavigationStack {
                    FamilyProfileEditView(profile: profile, startsWithNewChild: familyEditStartsWithNewChild)
                }
            }
        }
        .sheet(isPresented: $showingPDFPaywall) {
            PaywallView()
        }
        .fullScreenCover(item: $pdfTarget) { target in
            PDFViewerSheet(target: target)
        }
        .sheet(isPresented: $showingFeedAmountSheet) {
            feedAmountSheet
        }
        .sheet(isPresented: $showingFeedEditor) {
            FeedLogEditorSheet()
        }
        .sheet(item: $diaperEditorLaunch) { launch in
            DiaperLogEditorSheet(
                existing: launch.existing,
                initialKind: launch.initialKind,
                startDetailsExpanded: launch.startDetailsExpanded
            )
        }
        .sheet(isPresented: $showingSleepEditor) {
            SleepLogEditorSheet()
        }
        .sheet(item: $editingEntry) { target in
            editorSheet(for: target)
        }
        .sheet(isPresented: $showPredictionsPaywall) {
            PaywallView()
        }
        .alert("Baby book is empty", isPresented: $showingEmptyBabyBookAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your baby book is empty for now — add a milestone or memory and it will appear here.")
        }
        .refreshable {
            await jack.refresh()
            await reminders.refresh()
        }
        .onChange(of: navigation.openDiaperPicker) { _, open in
            guard open else { return }
            consumePendingDiaperPicker()
        }
        .onChange(of: navigation.pendingOpenScreen) { _, _ in
            consumePendingOpenScreen()
        }
        .onAppear {
            // The `brightdoor://diaper` deep link can flip
            // `navigation.openDiaperPicker` to true before this view (or
            // even the Kids tab) exists — on a cold launch, or a warm
            // resume on a different tab — so `onChange` above never sees
            // a transition to catch. Checking again here, every time the
            // Kids tab is selected (SwiftUI re-fires `onAppear` on each
            // tab switch), picks up a pending request that was set
            // before anything was listening.
            consumePendingDiaperPicker()
            consumePendingOpenScreen()
        }
        .onChange(of: growthHealthExpanded) { _, expanded in
            scrollKidsSectionIntoView(
                id: "kids.growthHealth",
                isExpanded: expanded,
                proxy: proxy,
                isStillExpanded: { growthHealthExpanded }
            )
        }
        .onChange(of: memoriesExpanded) { _, expanded in
            scrollKidsSectionIntoView(
                id: "kids.memories",
                isExpanded: expanded,
                proxy: proxy,
                isStillExpanded: { memoriesExpanded }
            )
        }
        }
    }

    private func consumePendingDiaperPicker() {
        guard navigation.openDiaperPicker else { return }
        showingDiaperChoice = true
        navigation.openDiaperPicker = false
    }

    /// Opens a Kids sheet or pushed section requested by `-SeedOpenScreen`
    /// so screenshot and UAT tests don't have to swipe to below-the-fold
    /// disclosure rows.
    private func consumePendingOpenScreen() {
        guard let screen = navigation.pendingOpenScreen else { return }
        switch screen {
        case .growth:
            pushedSection = .growth
        case .milestones:
            pushedSection = .milestones
        case .memories:
            pushedSection = .memories
        case .logFeed:
            showingFeedEditor = true
        case .logSleep:
            showingSleepEditor = true
        case .logDiaper:
            diaperEditorLaunch = DiaperEditorLaunch(startDetailsExpanded: true)
        case .familyEdit:
            familyEditStartsWithNewChild = false
            showingFamilyEdit = true
        case .handoff:
            // Setting isPresented during the first layout pass can no-op
            // the sheet (same issue as the tour). Wait for the tab to mount.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                showingHandoff = true
            }
        case .paywall:
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                showingPDFPaywall = true
            }
        case .pdfExport:
            exportPediatricianPDF()
        case .settings:
            showingSettings = true
        case .tour:
            return
        }
        navigation.pendingOpenScreen = nil
    }

    /// A one-tap override for an actual night feed, regardless of the
    /// configured Auto window — see `SettingsAppearanceHomeView` for the
    /// full Auto/On/Off control and hours.
    private var nightModeIsActive: Bool {
        NightModeSchedule.isActive(
            setting: settings.nightModeSetting,
            startHour: settings.nightModeStartHour,
            endHour: settings.nightModeEndHour
        )
    }

    private func toggleNightMode() {
        settings.setNightModeSetting(nightModeIsActive ? .off : .on)
    }

    // MARK: - Overflow menu actions

    /// Pediatrician PDF export from the "Share or export" menu, defaulting
    /// to the last 30 days of feeding/diaper history (the same default
    /// range Settings' "Pediatrician PDF" row starts on) with "Last 90
    /// days" and "Since birth" also offered there — a picker-free export
    /// either way.
    private func exportPediatricianPDF(period: PediatricianReportPeriod = .last30Days) {
        guard entitlements.isUnlocked(.pediatricianPDF) else {
            showingPDFPaywall = true
            return
        }
        guard let kidID else { return }
        guard let url = DataExportService.quickPediatricianPDF(
            kidID: kidID,
            period: period,
            kidName: familyProfile.kidName,
            kidBirthday: familyProfile.kidBirthday,
            kidSex: familyProfile.selectedKid?.sex,
            calendar: jack.calendar,
            now: jack.clock(),
            feeds: allFeeds,
            diapers: allDiapers,
            growthEntries: growth.entries(forKidID: kidID),
            vaccineDoses: DataExportService.exportedVaccineDoses(from: jackVaccines.records(forKidID: kidID)),
            milestoneItems: reminders.milestoneItems,
            firstKidID: familyProfile.profile?.kids.first?.id
        ) else { return }
        pdfTarget = PDFViewerTarget(url: url, title: "Pediatrician PDF")
    }

    /// Baby Book PDF export from the same menu — same data
    /// `SettingsKidsTrackingView`'s "Baby Book PDF" row builds. Shows a
    /// friendly alert instead of a blank PDF when there's nothing logged
    /// yet for this kid.
    private func exportBabyBookPDF() {
        guard entitlements.isUnlocked(.babyBookPDF) else {
            showingPDFPaywall = true
            return
        }
        guard let kidID else { return }
        let milestones = MilestoneNote.entries(
            from: reminders.milestoneItems,
            forKidID: kidID,
            firstKidID: familyProfile.profile?.kids.first?.id
        )
        let book = BabyBookBuilder.make(
            kidName: familyProfile.kidName,
            birthday: familyProfile.kidBirthday,
            milestones: milestones,
            memories: memories.entries(forKidID: kidID),
            hasPhoto: photos.hasPhoto,
            now: jack.clock(),
            calendar: jack.calendar
        )
        guard !book.isEmpty else {
            showingEmptyBabyBookAlert = true
            return
        }
        guard let url = DataExportService.writeBabyBookPDF(book: book, thumbnail: photos.thumbnail) else { return }
        pdfTarget = PDFViewerTarget(url: url, title: "Baby Book PDF")
    }

    // MARK: - Status

    // MARK: - Header

    /// The child switcher used to live inside the hills header's `VStack`,
    /// which let its segmented control sit right under the header's sun —
    /// at a glance it read as a stray dot next to "Test" rather than part
    /// of the horizon motif. Pulling it above the hills entirely (its own
    /// row, visible only with more than one kid) leaves the sun with
    /// nothing but the avatar/name/age band beneath it, same as the app
    /// icon (sun above hills), for both the one-kid and multi-kid cases.
    /// Compact Wren/Theo segmented pill in the leading toolbar on iPhone
    /// (Direction B). Keeps individual `Button`s inside `kid-switcher` so
    /// existing UI tests can tap each kid.
    @ViewBuilder
    private var phoneKidsLeadingToolbar: some View {
        let kids = familyProfile.profile?.kids ?? []
        if kids.count > 1 {
            HStack(spacing: 2) {
                ForEach(kids) { kid in
                    let isSelected = kid.id == familyProfile.selectedKid?.id
                    Button {
                        familyProfile.selectKid(kid.id)
                    } label: {
                        Text(kid.name)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(isSelected ? HubColor.sage : Color.clear, in: Capsule())
                            .foregroundStyle(isSelected ? Color.white : HubColor.ink)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(HubColor.ink.opacity(colorScheme == .dark ? 0.16 : 0.06), in: Capsule())
            .fixedSize()
            .layoutPriority(1)
            .accessibilityIdentifier("kid-switcher")
        } else {
            Text("Kids")
                .font(.system(size: 30, weight: .bold))
                .tracking(-0.6)
                .foregroundStyle(HubColor.ink)
                .fixedSize()
                .layoutPriority(1)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var headerSection: some View {
        Section {
            if iPadWide {
                if (familyProfile.profile?.kids.count ?? 0) > 1 {
                    SageKidSwitcher(kids: familyProfile.profile?.kids ?? [], selection: kidSelection)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                if dynamicTypeSize.isAccessibilitySize {
                    accessibleNameHeader
                } else {
                    standardNameHeader
                }
            } else {
                phoneNameHeader
            }
        }
    }

    /// Direction B clean kid identity row on iPhone: terracotta/clay avatar
    /// circle (or photo) + bold name + muted age directly on the warm cream canvas.
    private var phoneNameHeader: some View {
        HStack(spacing: 14) {
            if let kidThumbnail {
                Image(uiImage: kidThumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 52, height: 52)
                    .clipShape(Circle())
            } else {
                Text(String(familyProfile.kidName.prefix(1)).uppercased())
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(HubColor.terracotta, in: Circle())
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(familyProfile.kidName)
                    .font(.title.weight(.bold))
                    .foregroundStyle(HubColor.ink)
                if let kidAgeText {
                    Text(kidAgeText)
                        .font(.subheadline)
                        .foregroundStyle(HubColor.muted)
                }
            }
            Spacer(minLength: 0)
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// Avatar + name/age overlaid on the hills/sun band, used below the
    /// Dynamic Type accessibility sizes.
    private var standardNameHeader: some View {
        ZStack(alignment: .bottomLeading) {
            SageHillsHeader(height: 118)
            HStack(spacing: 12) {
                SageKidAvatar(thumbnail: kidThumbnail, name: familyProfile.kidName)
                VStack(alignment: .leading, spacing: 1) {
                    Text(familyProfile.kidName)
                        .font(.title.weight(.bold))
                        .fontDesign(iPadWide ? .default : .serif)
                        .foregroundStyle(HubColor.ink)
                    if let kidAgeText {
                        Text(kidAgeText)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HubColor.ink.opacity(0.85))
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 10)
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// At accessibility Dynamic Type sizes, a long name ("Alexandra") plus
    /// a large age line used to grow tall enough, inside the same `ZStack`
    /// overlay `standardNameHeader` uses, to run into the hills header's
    /// sun/moon mark (always pinned top-trailing, fixed size) — TestFlight
    /// screenshot run 6af66827bcee0892d66ca335. Stacking the name/age below
    /// the hills band in normal flow instead of overlaying it guarantees
    /// they never share the same space no matter how large the text gets.
    private var accessibleNameHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            SageHillsHeader(height: 72)
            HStack(alignment: .top, spacing: 12) {
                SageKidAvatar(thumbnail: kidThumbnail, name: familyProfile.kidName)
                VStack(alignment: .leading, spacing: 2) {
                    Text(familyProfile.kidName)
                        .font(.title.weight(.bold))
                        .fontDesign(iPadWide ? .default : .serif)
                        .foregroundStyle(HubColor.ink)
                    if let kidAgeText {
                        Text(kidAgeText)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HubColor.ink.opacity(0.85))
                    }
                }
            }
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// Whole `Section` appears/disappears with the pregnancy itself, the
    /// same way `onDutySection` does for an active shift, so a `List` never
    /// leaves a stray empty row behind once "Baby's here" clears it.
    @ViewBuilder
    private var pregnancySection: some View {
        if let pregnancy = familyProfile.profile?.expectedBaby {
            Section {
                PregnancyCard(pregnancy: pregnancy)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
    }

    /// Whole `Section` appears/disappears with the shift itself (rather than
    /// a child inside an always-present row) so a `List` never leaves a
    /// stray empty row behind while nobody's on a declared shift.
    @ViewBuilder
    private var onDutySection: some View {
        if let shift = onDutyShift.activeShift() {
            Section {
                OnDutyShiftBanner(shift: shift) { showingOnDutyShift = true }
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
    }

    private var kidAgeText: String? {
        guard let birthday = familyProfile.kidBirthday ?? jack.birthdate else { return nil }
        return JackSummary.ageText(birthdate: birthday, now: jack.clock(), calendar: jack.calendar)
    }

    /// The selected kid's optional photo, set in Settings > Family — see
    /// `FamilyKidPhotoKey`/`FamilyProfileEditView`. `SageKidAvatar` falls
    /// back to a monogram when this is `nil`.
    private var kidThumbnail: UIImage? {
        guard let kidID else { return nil }
        return photos.thumbnail(for: FamilyKidPhotoKey.make(for: kidID))
    }

    private var kidSelection: Binding<String> {
        Binding(
            get: { familyProfile.selectedKid?.id ?? "" },
            set: { familyProfile.selectKid($0) }
        )
    }

    private var kidID: String? { familyProfile.selectedKid?.id }

    // MARK: - Hero (predicted next feed)

    private var heroSection: some View {
        Section {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                heroCard(now: context.date)
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    /// The Kids hero is one-tap logging, same as the Feed tile (and the
    /// Feed tile on Home's kid card): tapping it opens the quick feed
    /// sheet. The Premium-locked variant keeps opening the paywall instead.
    /// Computes the next-feed prediction fresh against `now` inside the
    /// periodic `TimelineView`, so it rolls forward as minutes pass and
    /// never stays frozen on a past time.
    private func liveNextFeed(now: Date) -> JackNextFeedEstimate? {
        JackSummary.nextFeedEstimate(feeds: allFeeds, now: now, calendar: jack.calendar)
    }

    @ViewBuilder
    private func heroCard(now: Date) -> some View {
        let nextFeed = liveNextFeed(now: now)
        if usesFirstKidData, nextFeed != nil, lastFeed != nil, !entitlements.isUnlocked(.predictions) {
            heroCardContent(now: now, nextFeed: nextFeed)
        } else if iPadWide {
            Button {
                showingFeedAmountSheet = true
            } label: {
                heroCardContent(now: now, nextFeed: nextFeed)
                    .contentShape(RoundedRectangle(cornerRadius: SageMetrics.cardRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Logs a feed")
        } else {
            phoneHeroCard(now: now, nextFeed: nextFeed)
        }
    }

    /// Direction B sage hero card for iPhone: eyebrow, large predicted time,
    /// bottle subtitle, and crisp white "+ Log feed" pill button on the right.
    @ViewBuilder
    private func phoneHeroCard(now: Date, nextFeed: JackNextFeedEstimate?) -> some View {
        let subtitle: String? = {
            if let lastFeed {
                return heroChips(lastFeed).first
            }
            return nil
        }()
        let eyebrow: String
        let headline: String
        if let nextFeed, entitlements.isUnlocked(.predictions) {
            eyebrow = "Predicted next feed"
            headline = "~\(nextFeed.timeText)"
        } else if let lastFeed {
            eyebrow = "Last feed"
            headline = JackSummary.timeSince(from: lastFeed.start, to: now)
        } else {
            eyebrow = "Feeding"
            headline = "No feeds yet"
        }

        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(eyebrow)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.84))
                Text(headline)
                    .font(.system(size: 32, weight: .bold))
                    .tracking(-0.5)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.86))
                }
            }
            Spacer(minLength: 8)
            Button {
                showingFeedAmountSheet = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                        .font(.caption.weight(.bold))
                    Text("Log feed")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(Color(hex: 0x2B2622))
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("kids.hero.logFeed")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [HubColor.sageHeroStart, HubColor.sageHeroEnd],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
    }

    @ViewBuilder
    private func heroCardContent(now: Date, nextFeed: JackNextFeedEstimate?) -> some View {
        if usesFirstKidData, let nextFeed, entitlements.isUnlocked(.predictions) {
            SageHeroCard(
                eyebrow: "Predicted next feed",
                headline: "~\(nextFeed.timeText)",
                chips: lastFeed.map(heroChips) ?? []
            ) {
                SageCountdownRing(
                    progress: heroProgress(nextFeed: nextFeed, now: now),
                    centerText: nextFeed.countdownText ?? ""
                )
            }
        } else if usesFirstKidData, nextFeed != nil, let lastFeed {
            Button {
                showPredictionsPaywall = true
            } label: {
                SageHeroCard(
                    eyebrow: "Predicted next feed",
                    headline: "BrightDoor Premium",
                    chips: heroChips(lastFeed) + ["Unlock predictions"]
                ) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(Color.white.opacity(0.22), in: Circle())
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.plain)
        } else if let lastFeed {
            SageHeroCard(
                eyebrow: "Last feed",
                headline: JackSummary.timeSince(from: lastFeed.start, to: now),
                chips: heroChips(lastFeed) + [feedClockText(lastFeed.start, now: now)]
            ) {
                heroFallbackIcon
            }
        } else {
            SageHeroCard(eyebrow: "Feeding", headline: "No feeds logged yet", chips: []) {
                heroFallbackIcon
            }
        }
    }

    private var heroFallbackIcon: some View {
        Image(systemName: "fork.knife")
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 56, height: 56)
            .background(Color.white.opacity(0.22), in: Circle())
    }

    private func heroProgress(nextFeed: JackNextFeedEstimate, now: Date) -> Double {
        guard let lastFeed else { return 0 }
        let total = nextFeed.time.timeIntervalSince(lastFeed.start)
        guard total > 0 else { return 1 }
        let elapsed = now.timeIntervalSince(lastFeed.start)
        return min(max(elapsed / total, 0), 1)
    }

    /// When the last feed happened, as a clock time — "Today 9:29 PM",
    /// "Yesterday 9:29 PM", or "Nov 6, 9:29 PM" — so "17 hr ago" next to an
    /// empty "Today so far" reads as "that was yesterday", not as a bug.
    private func feedClockText(_ date: Date, now: Date) -> String {
        let calendar = jack.calendar
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return "Today \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday \(time)"
        }
        return date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }

    /// Short chips describing a feed for the hero card — "Bottle 4 oz",
    /// "Left side", "Both sides", or "Solids".
    private func heroChips(_ feed: JackFeedEvent) -> [String] {
        switch feed.kind {
        case .bottle:
            guard let text = feedAmountText(feed) else { return [] }
            return ["Bottle \(text)"]
        case .breast:
            let left = feed.leftSeconds ?? 0
            let right = feed.rightSeconds ?? 0
            if left > 0 && right > 0 { return ["Both sides"] }
            if left > 0 { return ["Left side"] }
            if right > 0 { return ["Right side"] }
            return []
        case .solids:
            return ["Solids"]
        }
    }

    // MARK: - Right now

    private var rightNowSection: some View {
        Section {
            if iPadWide {
                kidsSectionTitle("Latest")
            }
            TimelineView(.periodic(from: .now, by: 30)) { context in
                if iPadWide {
                    HStack(spacing: 10) {
                        feedCard(now: context.date)
                        sleepCard(now: context.date)
                        diaperCard(now: context.date)
                    }
                    .coachAnchor("kids.logTiles")
                } else {
                    phoneStatTilesRow(now: context.date)
                        .coachAnchor("kids.logTiles")
                }
            }
            .listRowInsets(EdgeInsets(top: iPadWide ? 8 : 4, leading: 16, bottom: 8, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            if nursingTimer.session != nil {
                NursingProgressChip { showingFeedAmountSheet = true }
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
    }

    /// Direction B 3-column soft-tinted Feed / Sleep / Diaper stat cards with
    /// inline "+ Log" buttons for iPhone.
    private func phoneStatTilesRow(now: Date) -> some View {
        let feedFill = colorScheme == .dark ? HubColor.card : Color(hex: 0xFAF3E6)
        let sleepFill = colorScheme == .dark ? HubColor.card : Color(hex: 0xEDF3F8)
        let diaperFill = colorScheme == .dark ? HubColor.card : Color(hex: 0xF6EFF5)

        let feedPrimary = lastFeed.map { JackSummary.shortTimeSince(from: $0.start, to: now) } ?? "None yet"
        let feedSub = lastFeed.flatMap { feedAmountText($0) } ?? " "

        let sleepSub: String = {
            if let activeSleep {
                return JackSummary.timeSince(from: activeSleep.start, to: now)
            }
            if let lastSleepEnd {
                return "Woke \(JackSummary.shortTimeSince(from: lastSleepEnd, to: now).lowercased())"
            }
            return " "
        }()

        let diaperPrimary = lastDiaper.map { diaperLabel($0.kind) } ?? "None yet"
        let diaperSub = lastDiaper.map { JackSummary.shortTimeSince(from: $0.start, to: now) } ?? " "

        return HStack(spacing: 10) {
            phoneStatTile(
                icon: "fork.knife",
                iconTint: HubColor.amber,
                label: "Feed",
                primary: feedPrimary,
                secondary: feedSub,
                fill: feedFill,
                action: { showingFeedAmountSheet = true }
            )
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in showingFeedEditor = true })
            .accessibilityIdentifier("log-feed")

            phoneStatTile(
                icon: activeSleep == nil ? "sun.max" : "moon.zzz",
                iconTint: HubColor.dustyBlue,
                label: "Sleep",
                primary: sleepLine1,
                secondary: sleepSub,
                fill: sleepFill,
                action: toggleSleep
            )
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in showingSleepEditor = true })
            .accessibilityIdentifier("log-sleep")

            phoneStatTile(
                icon: "drop",
                iconTint: HubColor.plum,
                label: "Diaper",
                primary: diaperPrimary,
                secondary: diaperSub,
                fill: diaperFill,
                action: { showingDiaperChoice = true }
            )
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                diaperEditorLaunch = DiaperEditorLaunch(startDetailsExpanded: true)
            })
            .confirmationDialog("Log diaper", isPresented: $showingDiaperChoice, titleVisibility: .visible) {
                Button("Wet") { quickLogDiaper(.pee) }
                Button("Dirty") { quickLogDiaper(.poo) }
                Button("Wet & dirty") { quickLogDiaper(.both) }
                Button("Add details…") {
                    diaperEditorLaunch = DiaperEditorLaunch(startDetailsExpanded: true)
                }
                Button("Cancel", role: .cancel) {}
            }
            .coachAnchor("kids.diaperLog")
            .accessibilityIdentifier("log-diaper")
        }
    }

    private func phoneStatTile(
        icon: String,
        iconTint: Color,
        label: String,
        primary: String,
        secondary: String,
        fill: Color,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(iconTint)
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(HubColor.muted)
                    .lineLimit(1)
            }
            Text(primary)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(HubColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(secondary)
                .font(.caption)
                .foregroundStyle(HubColor.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 4)
            Button(action: action) {
                HStack(spacing: 3) {
                    Image(systemName: "plus")
                        .font(.caption2.weight(.bold))
                    Text("Log")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(HubColor.sage)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(HubColor.ink.opacity(colorScheme == .dark ? 0.14 : 0.06), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
        .background(fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            if colorScheme == .dark {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(HubColor.cardStroke, lineWidth: 1)
            }
        }
    }

    /// A scrolling title row instead of a pinned `Section` header: in this
    /// full-bleed plain list a pinned header is transparent, so the tiles
    /// slid up underneath it and looked clipped.
    private func kidsSectionTitle(_ title: String) -> some View {
        SageSectionHeader(title)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 0, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    private var formulaSupplySection: some View {
        Section {
            FormulaSupplyCard()
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
    }

    private var diaperSupplySection: some View {
        Section {
            DiaperSupplyCard()
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
    }

    /// The nap-window estimate, so its section is only in the list while the
    /// card has something to show.
    private var napWindowStart: Date? {
        guard let kidID = familyProfile.selectedKid?.id else { return nil }
        return NapWindowCard.estimatedWindowStart(kidID: kidID, now: max(napWindowClock, Date()), settings: settings, nativeLog: nativeLog, jack: jack, familyProfile: familyProfile)
    }

    private var napWindowSection: some View {
        Section {
            NapWindowCard()
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
    }

    // Sage, not amber — amber is reserved for a "needs attention" state
    // elsewhere in the app (overdue to-dos, etc.); a routine feed tile with
    // nothing wrong read as muddy brown/orange in dark mode and wasn't
    // actually flagging anything, per TestFlight 8001 feedback.
    //
    // Exactly two content rows every time (a placeholder space when
    // there's nothing to say on that row) so Feed/Sleep/Diaper stay the
    // same height as each other no matter which has more to show — a feed
    // with both an amount and a "Next ~" prediction used to grow to three
    // rows while an empty Sleep/Diaper tile sat at one (TestFlight 8301).
    private func feedCard(now: Date) -> some View {
        SageTile(systemImage: "fork.knife", title: "Feed", tint: HubColor.sage, action: {
            showingFeedAmountSheet = true
        }) {
            if let lastFeed {
                // `lineLimit(2)`, not 1 — "Last: 8 hr 37 min ago" still
                // truncated to "Last: 8 hr a…" on iPhone SE even after
                // `minimumScaleFactor` bottomed out (TestFlight screenshot
                // run 6af66827bcee0892d66ca335). `SageMetrics.tileHeight`
                // already has room for exactly one wrapped extra line.
                Text(JackSummary.shortTimeSince(from: lastFeed.start, to: now))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            } else {
                Text("No feed yet")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HubColor.muted)
            }
            Text(feedDetailLine(lastFeed))
                .font(.caption)
                .foregroundStyle(HubColor.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5).onEnded { _ in showingFeedEditor = true }
        )
        .accessibilityHint("Long press to log a feed manually")
        .accessibilityIdentifier("log-feed")
    }

    /// Combines the bottle/nursing amount and the "Next ~" prediction
    /// (first kid + predictions only) onto one caption line — a space
    /// when neither applies — instead of each being its own row.
    private func feedDetailLine(_ feed: JackFeedEvent?) -> String {
        guard let feed else { return " " }
        var parts: [String] = []
        if let detail = feedAmountText(feed) {
            parts.append(detail)
        }
        if usesFirstKidData, entitlements.isUnlocked(.predictions), let nextFeed = jack.summary?.nextFeed {
            parts.append("Next ~\(nextFeed.timeText)")
        }
        return parts.isEmpty ? " " : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func sleepCard(now: Date) -> some View {
        SageTile(
            systemImage: activeSleep == nil ? "sun.max.fill" : "moon.zzz.fill",
            title: "Sleep",
            tint: HubColor.sage,
            action: toggleSleep
        ) {
            Text(sleepLine1)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(activeSleep == nil && lastSleepEnd == nil ? HubColor.muted : HubColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            sleepLine2(now: now)
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5).onEnded { _ in showingSleepEditor = true }
        )
        .accessibilityHint("Long press to log sleep manually")
        .accessibilityIdentifier("log-sleep")
    }

    private var sleepLine1: String {
        if activeSleep != nil { return "Asleep" }
        if lastSleepEnd != nil { return "Awake" }
        return "No sleep yet"
    }

    @ViewBuilder
    private func sleepLine2(now: Date) -> some View {
        if let activeSleep {
            Text(activeSleep.start, style: .timer)
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(HubColor.sage)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        } else if let lastSleepEnd {
            // `lineLimit(2)`, not 1 — same truncation risk as the Feed/
            // Diaper tiles' own "Last: …" lines on iPhone SE (TestFlight
            // screenshot run 6af66827bcee0892d66ca335).
            Text("Woke \(JackSummary.timeSince(from: lastSleepEnd, to: now).lowercased())")
                .font(.caption)
                .foregroundStyle(HubColor.muted)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        } else {
            Text(" ")
                .font(.caption)
        }
    }

    /// `SageDiaperTile` — the same shared component Home's "<Name>" card
    /// uses — so the wet/dirty/both choice behaves identically on both
    /// screens: a `confirmationDialog` instead of an inline row that used to
    /// make this tile taller than its neighbors (TestFlight 8301).
    private func diaperCard(now: Date) -> some View {
        SageDiaperTile(
            subtitle: lastDiaper.map { diaperLabel($0.kind) } ?? "No diaper yet",
            detail: lastDiaper.map { JackSummary.shortTimeSince(from: $0.start, to: now) } ?? " ",
            showingChoice: $showingDiaperChoice,
            onChoose: { kind in quickLogDiaper(kind) },
            onLongPress: { diaperEditorLaunch = DiaperEditorLaunch(startDetailsExpanded: true) },
            onLongPressKind: { kind in
                diaperEditorLaunch = DiaperEditorLaunch(initialKind: kind, startDetailsExpanded: true)
            }
        )
        .coachAnchor("kids.diaperLog")
        .accessibilityIdentifier("log-diaper")
    }

    private func diaperLabel(_ kind: JackDiaperKind) -> String {
        switch kind {
        case .pee: "Wet"
        case .poo: "Dirty"
        case .both: "Wet & dirty"
        case .dry: "Dry"
        }
    }

    private func feedAmountText(_ feed: JackFeedEvent) -> String? {
        switch feed.kind {
        case .bottle:
            guard let amount = feed.bottleAmount, amount > 0, let unit = feed.bottleUnit else { return nil }
            let formatted = WeeklyTrendSummary.decimalFormat(amount)
            return "\(formatted) \(unit.label)"
        case .breast:
            let seconds = max(feed.leftSeconds ?? 0, feed.rightSeconds ?? 0)
            guard seconds > 0 else { return nil }
            return "\(Int((seconds / 60).rounded())) min"
        case .solids:
            return "Solids"
        }
    }

    @ViewBuilder
    private var feedAmountSheet: some View {
        if let kid = familyProfile.selectedKid {
            QuickFeedAmountSheet(kid: kid, lastFeed: lastFeed, preferBreastTab: nursingTimer.session != nil) { kidID, startedAt, fields in
                quickLogFeedAmount(kidID: kidID, startedAt: startedAt, fields: fields)
            }
        }
    }

    // MARK: - Right now actions

    private func quickLogFeedAmount(kidID: String, startedAt: Date, fields: NativeFeedFields) {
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

    private func quickLogDiaper(_ kind: JackDiaperKind) {
        guard let kidID else { return }
        showingDiaperChoice = false
        let entry = NativeLogEntry.diaper(kidID: kidID, kind: kind)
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

    private func toggleSleep() {
        guard let kidID else { return }
        Haptics.tap()
        if let active = activeSleep {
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
            let entry = NativeLogEntry.sleep(kidID: kidID)
            Task {
                await nativeLog.save(entry)
            }
            beginUndo(message: "Started sleep") {
                await nativeLog.delete(id: entry.id)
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

    // MARK: - Event sources

    /// The selected kid's events. `jack` only ever tracks the family's
    /// first kid (`familyProfile.firstKidID`), so only that kid reads
    /// `jack`'s cached events; every other kid reads purely from the
    /// native log, and the two never mix.
    private var usesFirstKidData: Bool {
        familyProfile.isFirstKid(kidID)
    }

    private var allFeeds: [JackFeedEvent] {
        guard let kidID else { return [] }
        return usesFirstKidData ? jack.feedEvents : nativeLog.feedEvents(forKidID: kidID)
    }

    private var allDiapers: [JackDiaperEvent] {
        guard let kidID else { return [] }
        return usesFirstKidData ? jack.diaperEvents : nativeLog.diaperEvents(forKidID: kidID)
    }

    private var allSleeps: [JackSleepEvent] {
        guard let kidID else { return [] }
        return usesFirstKidData ? jack.sleepEvents : nativeLog.sleepEvents(forKidID: kidID)
    }

    private var activeSleep: NativeLogEntry? {
        guard let kidID else { return nil }
        return nativeLog.activeSleep(forKidID: kidID)
    }

    private var lastFeed: JackFeedEvent? {
        allFeeds.max { $0.start < $1.start }
    }

    private var lastDiaper: JackDiaperEvent? {
        allDiapers.max { $0.start < $1.start }
    }

    private var lastSleepEnd: Date? {
        allSleeps.max { $0.end < $1.end }?.end
    }

    private func todayFeeds(now: Date) -> [JackFeedEvent] {
        allFeeds.filter { jack.calendar.isDate($0.start, inSameDayAs: now) }
    }

    private func todayDiapers(now: Date) -> [JackDiaperEvent] {
        allDiapers.filter { jack.calendar.isDate($0.start, inSameDayAs: now) }
    }

    /// Any completed sleep overlapping today at all — not just ones that
    /// *started* today — so an overnight nap that began before midnight but
    /// ended this morning still counts and still draws (clipped to today's
    /// portion by `todaySleepSpans`) instead of vanishing from both the
    /// stat pill and the timeline.
    private func todaySleeps(now: Date) -> [JackSleepEvent] {
        let dayStart = jack.calendar.startOfDay(for: now)
        guard let dayEnd = jack.calendar.date(byAdding: .day, value: 1, to: dayStart) else { return [] }
        return allSleeps.filter { $0.end > dayStart && $0.start < dayEnd }
    }

    // MARK: - Today

    /// "Today" on its own read as ambiguous next to the hero's "Last feed" —
    /// easy to mistake the zeroed-out totals for broken live data rather
    /// than "nothing logged since midnight." "Today so far" plus a plain
    /// empty line in place of an all-zero chart (see `todayCard`) makes the
    /// since-midnight framing explicit without changing the underlying data.
    private var todaySection: some View {
        // Computed once per render so the "is it empty" check and the
        // `ForEach` below agree on the same rows instead of each re-running
        // the feed/diaper/sleep filter-and-sort pass against (fractionally)
        // different `Date()` calls.
        let rows = todayRows(now: Date())
        return Section {
            kidsSectionTitle("Today so far")
            // Wrapped so the elapsed active-sleep total and the midnight
            // "today" boundary both stay current without a log/data change
            // — plain computed properties here only re-evaluated when some
            // other state changed, so the chart/stat pills could sit frozen
            // for hours.
            TimelineView(.periodic(from: .now, by: 60)) { context in
                todayCard(now: context.date)
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            if !rows.isEmpty {
                ForEach(rows) { row in
                    todayRowView(row)
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                .listRowSeparator(.hidden)
                // Every other row in this list clears its background so the
                // Sage canvas shows through; this `ForEach` was the one
                // place that didn't, so the timeline rows fell back to the
                // system row color — solid black in dark mode (TestFlight
                // 8001: "list switches to a plain black background").
                .listRowBackground(Color.clear)
            }
        }
    }

    private func todayCard(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if todayRows(now: now).isEmpty {
                Text("Nothing logged yet today")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HubColor.muted)
                    .frame(maxWidth: .infinity, minHeight: 70, alignment: .center)
                    .multilineTextAlignment(.center)
            } else if iPadWide {
                SageTodayTimelineChart(
                    sleepSpans: todaySleepSpans(now: now),
                    feedHours: todayFeedHours(now: now),
                    diaperHours: todayDiaperHours(now: now),
                    sleepColor: HubColor.sage,
                    feedColor: HubColor.amber,
                    diaperColor: HubColor.plum
                )
                .frame(height: 70)
            } else {
                phoneTodayStrip(now: now)
            }
            HStack(spacing: 8) {
                SageStatPill(systemImage: "fork.knife", value: feedsStatText(now: now), tint: HubColor.amber)
                SageStatPill(systemImage: "moon.zzz.fill", value: sleepStatText(now: now), tint: HubColor.sage)
                SageStatPill(systemImage: "drop.fill", value: diapersStatText(now: now), tint: HubColor.plum)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .sageCard()
    }

    /// Today's sleeps as real hour-of-day spans (0...24 since local
    /// midnight), clamped to today so a nap that started yesterday or is
    /// still running past midnight never draws outside the chart.
    /// Direction B 24-hour visual day strip for iPhone: sleep blocks in soft
    /// blue, feed triangles above in amber, diaper dots below in plum, and a
    /// dashed vertical "Now" marker.
    private func phoneTodayStrip(now: Date) -> some View {
        let dayStart = jack.calendar.startOfDay(for: now)
        let nowHour = min(max(JackSummary.hourOfDay(now, dayStart: dayStart, calendar: jack.calendar), 0), 24)
        let sleeps = todaySleepSpans(now: now)
        let feeds = todayFeedHours(now: now)
        let diapers = todayDiaperHours(now: now)

        return VStack(spacing: 6) {
            GeometryReader { geo in
                let w = geo.size.width
                let trackY: CGFloat = 14
                let trackH: CGFloat = 28
                ZStack(alignment: .topLeading) {
                    // Base 24h track
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(HubColor.ink.opacity(colorScheme == .dark ? 0.14 : 0.06))
                        .frame(width: w, height: trackH)
                        .offset(y: trackY)

                    // Sleep blocks
                    ForEach(sleeps) { span in
                        let startX = CGFloat(span.startHour / 24.0) * w
                        let endX = CGFloat(span.endHour / 24.0) * w
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(HubColor.dustyBlue.opacity(0.62))
                            .frame(width: max(6, endX - startX), height: trackH - 4)
                            .offset(x: startX, y: trackY + 2)
                    }

                    // Feed markers (amber triangles above track)
                    ForEach(Array(feeds.enumerated()), id: \.offset) { _, hour in
                        let x = CGFloat(hour / 24.0) * w
                        Image(systemName: "arrowtriangle.up.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(HubColor.amber)
                            .position(x: min(max(x, 6), w - 6), y: 6)
                    }

                    // Diaper markers (plum dots below track)
                    ForEach(Array(diapers.enumerated()), id: \.offset) { _, hour in
                        let x = CGFloat(hour / 24.0) * w
                        Circle()
                            .fill(HubColor.plum)
                            .frame(width: 6, height: 6)
                            .position(x: min(max(x, 6), w - 6), y: trackY + trackH + 7)
                    }

                    // Dashed "Now" line
                    let nowX = CGFloat(nowHour / 24.0) * w
                    Path { path in
                        path.move(to: CGPoint(x: nowX, y: trackY - 4))
                        path.addLine(to: CGPoint(x: nowX, y: trackY + trackH + 4))
                    }
                    .stroke(style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    .foregroundStyle(HubColor.muted)
                }
            }
            .frame(height: 54)
            .accessibilityHidden(true)

            HStack {
                Text("12a")
                Spacer()
                Text("6a")
                Spacer()
                Text("12p")
                Spacer()
                Text("6p")
                Spacer()
                Text("Now")
            }
            .font(.caption2)
            .foregroundStyle(HubColor.muted)
        }
    }

    private func todaySleepSpans(now: Date) -> [SageTodaySleepSpan] {
        let dayStart = jack.calendar.startOfDay(for: now)
        guard let dayEnd = jack.calendar.date(byAdding: .day, value: 1, to: dayStart) else { return [] }
        return todaySleeps(now: now).compactMap { sleep in
            let start = max(sleep.start, dayStart)
            let end = min(sleep.end, dayEnd)
            guard end > start else { return nil }
            return SageTodaySleepSpan(
                startHour: JackSummary.hourOfDay(start, dayStart: dayStart, calendar: jack.calendar),
                endHour: JackSummary.hourOfDay(end, dayStart: dayStart, calendar: jack.calendar)
            )
        }
    }

    private func todayFeedHours(now: Date) -> [Double] {
        let dayStart = jack.calendar.startOfDay(for: now)
        return todayFeeds(now: now).map { JackSummary.hourOfDay($0.start, dayStart: dayStart, calendar: jack.calendar) }
    }

    private func todayDiaperHours(now: Date) -> [Double] {
        let dayStart = jack.calendar.startOfDay(for: now)
        return todayDiapers(now: now).map { JackSummary.hourOfDay($0.start, dayStart: dayStart, calendar: jack.calendar) }
    }

    private func feedsStatText(now: Date) -> String {
        let count = todayFeeds(now: now).count
        let label = count == 1 ? "feed" : "feeds"
        guard let amount = todayFeedAmountText(now: now) else { return "\(count) \(label)" }
        return "\(count) \(label) · \(amount)"
    }

    private func diapersStatText(now: Date) -> String {
        let count = todayDiapers(now: now).count
        return count == 1 ? "1 diaper" : "\(count) diapers"
    }

    private func sleepStatText(now: Date) -> String {
        "\(sleepTotalValue(now: now)) sleep"
    }

    /// Plain-text today's-counts summary for the "…" menu's "Share
    /// Summary" — distinct from "Hand off," which covers a configurable
    /// look-back window plus medicine/to-dos for a caregiver taking over.
    private var todaySummaryText: String {
        let now = Date()
        var feedLine = "Feeds: \(todayFeeds(now: now).count)"
        if let amount = todayFeedAmountText(now: now) { feedLine += " · \(amount)" }
        if let lastFeed { feedLine += " · last \(JackSummary.timeSince(from: lastFeed.start, to: now).lowercased())" }

        var sleepLine = "Sleep: \(sleepTotalValue(now: now))"
        if let lastSleepEnd { sleepLine += " · last woke \(JackSummary.timeSince(from: lastSleepEnd, to: now).lowercased())" }

        var diaperLine = "Diapers: \(todayDiapers(now: now).count)"
        if let lastDiaper { diaperLine += " · last \(JackSummary.timeSince(from: lastDiaper.start, to: now).lowercased())" }

        return "\(familyProfile.kidName) — today so far\n\(feedLine)\n\(sleepLine)\n\(diaperLine)"
    }

    private func todayFeedAmountText(now: Date) -> String? {
        let bottles = todayFeeds(now: now).filter { $0.kind == .bottle }
        guard !bottles.isEmpty else { return nil }
        let unit = bottles.compactMap(\.bottleUnit).first ?? .oz
        var total = 0.0
        var counted = false
        for feed in bottles {
            guard let amount = feed.bottleAmount, let source = feed.bottleUnit else { continue }
            total += unit.amount(amount, convertedFrom: source)
            counted = true
        }
        guard counted, total > 0 else { return nil }
        let formatted = WeeklyTrendSummary.decimalFormat(total)
        return "\(formatted) \(unit.label)"
    }

    /// Summed from `todaySleepSpans`' clipped hour ranges, not each sleep's
    /// own full `durationSeconds` — an overnight nap that started before
    /// midnight should only count the portion that happened today.
    private func sleepTotalValue(now: Date) -> String {
        var seconds = todaySleepSpans(now: now).reduce(0.0) { $0 + ($1.endHour - $1.startHour) * 3600 }
        if let activeSleep, jack.calendar.isDateInToday(activeSleep.start) {
            seconds += max(0, now.timeIntervalSince(activeSleep.start))
        }
        let minutes = Int(seconds / 60)
        let hours = minutes / 60
        let remain = minutes % 60
        // A real nap under a minute long rounded down to "0m", which read
        // as if nothing had been logged at all even though it's already
        // counted above — show "<1m" instead so a short sleep still shows
        // as *something* happened.
        if hours == 0 && remain == 0 && seconds > 0 { return "<1m" }
        if hours == 0 { return "\(remain)m" }
        return "\(hours)h \(remain)m"
    }

    private func todayRows(now: Date) -> [TodayRowKind] {
        var rows: [TodayRowKind] = []
        rows += todayFeeds(now: now).map { .feed($0) }
        rows += todayDiapers(now: now).map { .diaper($0) }
        rows += todaySleeps(now: now).map { .sleep($0) }
        return rows.sorted { $0.start > $1.start }
    }

    @ViewBuilder
    private func todayRowView(_ row: TodayRowKind) -> some View {
        let target = editTarget(for: row)
        TodayTimelineRow(
            title: title(for: row),
            timeLabel: JackSummary.timeLabel(row.start, calendar: jack.calendar),
            symbolName: symbolName(for: row),
            tint: tint(for: row),
            isEditable: target != nil,
            authorName: authorName(for: row),
            detailsText: detailsText(for: row),
            detailsColor: detailsColor(for: row)
        ) {
            if let target { editingEntry = target }
        }
        .swipeActions(edge: .trailing) {
            if let target {
                Button(role: .destructive) {
                    delete(target)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }

    private func title(for row: TodayRowKind) -> String {
        switch row {
        case .feed(let feed): JackSummary.feedTitle(feed)
        case .diaper(let diaper): diaperLabel(diaper.kind)
        case .sleep(let sleep): JackSummary.sleepTitle(sleep)
        }
    }

    /// Compact optional-details caption for a diaper row, e.g. "Yellow ·
    /// Seedy · Rash" — `nil` for every other row kind, and for a diaper with
    /// no optional details, so a plain quick log still looks as it does today.
    private func detailsText(for row: TodayRowKind) -> String? {
        guard case .diaper(let diaper) = row else { return nil }
        return diaper.compactDetailsText
    }

    /// The small color dot shown alongside `detailsText` when a stool color
    /// was logged.
    private func detailsColor(for row: TodayRowKind) -> Color? {
        guard case .diaper(let diaper) = row, let stoolColor = diaper.stoolColor else { return nil }
        return stoolColor.swatchColor
    }

    private func symbolName(for row: TodayRowKind) -> String {
        switch row {
        case .feed: "fork.knife"
        case .diaper(let diaper): diaper.kind.symbolName
        case .sleep: "moon.zzz.fill"
        }
    }

    private func tint(for row: TodayRowKind) -> Color {
        switch row {
        case .feed: HubColor.amber
        case .diaper: HubColor.plum
        case .sleep: HubColor.sage
        }
    }

    private func nativeEntry(id: String) -> NativeLogEntry? {
        nativeLog.entries.first { $0.id == id }
    }

    /// Who was on duty when this entry was logged (`loggedBy`), as a short
    /// caption for the row — nil for an entry logged while nobody had
    /// declared a shift.
    private func authorName(for row: TodayRowKind) -> String? {
        let entryID: String
        switch row {
        case .feed(let feed): entryID = feed.id
        case .diaper(let diaper): entryID = diaper.id
        case .sleep(let sleep): entryID = sleep.id
        }
        guard let loggedBy = nativeEntry(id: entryID)?.loggedBy else { return nil }
        let name = HouseholdPerson(adultID: loggedBy).name(in: familyProfile.profile?.adults ?? [])
        return name == "Someone" ? nil : name
    }

    private func editTarget(for row: TodayRowKind) -> TodayEditTarget? {
        switch row {
        case .feed(let feed): nativeEntry(id: feed.id).map { .feed($0) }
        case .diaper(let diaper): nativeEntry(id: diaper.id).map { .diaper($0) }
        case .sleep(let sleep): nativeEntry(id: sleep.id).map { .sleep($0) }
        }
    }

    private func delete(_ target: TodayEditTarget) {
        Task {
            await nativeLog.delete(id: target.id)
            jack.recomputeFromCache()
        }
    }

    @ViewBuilder
    private func editorSheet(for target: TodayEditTarget) -> some View {
        switch target {
        case .feed(let entry): FeedLogEditorSheet(existing: entry)
        case .diaper(let entry): DiaperLogEditorSheet(existing: entry, startDetailsExpanded: true)
        case .sleep(let entry): SleepLogEditorSheet(existing: entry)
        }
    }

    // MARK: - Handoff

    /// Inline row for the same handoff flow the toolbar's arrow icon opens
    /// (`showingHandoff` / `HandoffView`) — the mockup shows it as a row on
    /// the Kids tab itself, in addition to the existing toolbar entry point.
    private var handoffSection: some View {
        Section {
            Button {
                showingHandoff = true
            } label: {
                kidsCardRowLabel(title: "Handoff", systemName: "arrow.left.arrow.right.circle.fill", tint: HubColor.amber)
            }
            .buttonStyle(.plain)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
        .id("kids.handoff")
    }

    /// One destination per `KidsPushedSection`, used by both the in-tab
    /// rows and the screenshot/UAT deep links. Keeping this on a single
    /// `navigationDestination(item:)` (instead of a `NavigationLink` per
    /// row) is what stops a tap from pushing the same screen more than once.
    @ViewBuilder
    private func pushedDestination(_ section: KidsPushedSection) -> some View {
        switch section {
        case .growth:
            JackSectionScreen(title: "Growth") { GrowthSection() }
        case .teeth:
            JackSectionScreen(title: "Teeth") { TeethSection() }
        case .vaccines:
            JackSectionScreen(title: "Vaccines") { VaccineSection() }
        case .health:
            JackSectionScreen(title: "Health") { HealthSection() }
        case .solids:
            JackSectionScreen(title: "Solids") { SolidsSection() }
        case .sleepPatterns:
            JackSectionScreen(title: "Sleep patterns") { SleepSection() }
        case .thisWeek:
            JackSectionScreen(title: "This week") { WeeklyPatternsSection() }
        case .weeklyTrends:
            weeklyTrendsScreen
        case .milestones:
            JackSectionScreen(title: "Milestones") { MilestonesSection() }
        case .memories:
            JackSectionScreen(title: "Memories") { MemoriesSection() }
        case .monthlyRecap:
            JackSectionScreen(title: "Monthly recap") { MonthlyRecapSection() }
        }
    }

    // MARK: - Growth & health

    private var growthHealthSection: some View {
        Section {
            kidsExpandableHeader(
                title: "Growth & health",
                systemName: "heart.text.square.fill",
                tint: HubColor.sage,
                isExpanded: $growthHealthExpanded,
                identifier: "disclosure-growth-health"
            )
            if growthHealthExpanded {
                kidsNestedRowsCard {
                    navRow(title: "Growth", systemName: "chart.line.uptrend.xyaxis", tint: HubColor.sage, subtitle: growthPreviewText, identifier: "nav-growth", showSeparator: false, section: .growth)
                    navRow(title: "Teeth", systemName: "mouth.fill", tint: HubColor.sage, section: .teeth)
                    navRow(title: "Vaccines", systemName: "syringe.fill", tint: HubColor.sage, section: .vaccines)
                    navRow(title: "Health", systemName: "pills.fill", tint: HubColor.sage, section: .health)
                    navRow(title: "Solids", systemName: "fork.knife", tint: HubColor.sage, section: .solids)
                    if hasSleepPatternData {
                        navRow(title: "Sleep patterns", systemName: "moon.zzz.fill", tint: HubColor.sage, section: .sleepPatterns)
                    }
                    navRow(title: "This week", systemName: "calendar", tint: HubColor.sage, section: .thisWeek)
                    if effectiveDashboard != nil {
                        navRow(title: "Weekly trends", systemName: "chart.bar.fill", tint: HubColor.sage, section: .weeklyTrends)
                    }
                }
                .transition(Motion.expand(reduceMotion))
            }
        }
        .id("kids.growthHealth")
    }

    /// Latest logged measurement, so the collapsed "Growth & health" group
    /// hints at real data instead of just a bare chevron.
    private var growthPreviewText: String {
        guard let kidID = familyProfile.selectedKid?.id,
              let latest = growth.entries(forKidID: kidID).max(by: { $0.date < $1.date }) else {
            return "No measurements yet"
        }
        let dateText = latest.date.formatted(date: .abbreviated, time: .omitted)
        if let ounces = latest.weightOunces {
            return "\(GrowthUnits.weightText(ounces: ounces)) on \(dateText)"
        }
        if let inches = latest.lengthInches {
            return "\(GrowthUnits.lengthText(inches: inches)) on \(dateText)"
        }
        return "Last logged \(dateText)"
    }

    /// `jack` only ever tracks the family's first kid (`familyProfile.firstKidID`),
    /// so `jack.dashboard`/`jack.sleepPattern` only apply to that kid; every
    /// other kid gets the same dashboard computed from their own native log
    /// (`allFeeds`/`allDiapers`/`allSleeps` already pick the right source).
    private var effectiveDashboard: JackDashboardData? {
        if usesFirstKidData { return jack.dashboard }
        guard !allFeeds.isEmpty || !allDiapers.isEmpty || !allSleeps.isEmpty else { return nil }
        return JackDashboardData.make(
            feeds: allFeeds,
            diapers: allDiapers,
            sleeps: allSleeps,
            preferredUnits: nil,
            now: jack.clock(),
            calendar: jack.calendar,
            locale: jack.calendar.locale ?? .current
        )
    }

    private var hasSleepPatternData: Bool {
        usesFirstKidData ? jack.sleepPattern != nil : !allSleeps.isEmpty
    }

    private var weeklyTrendsScreen: some View {
        Group {
            if let dashboard = effectiveDashboard {
                WeeklyTrendsScreen(
                    dashboard: dashboard,
                    allFeeds: allFeeds,
                    allDiapers: allDiapers,
                    allSleeps: allSleeps,
                    calendar: jack.calendar,
                    now: jack.clock()
                )
            }
        }
    }

    // MARK: - Memories

    private var memoriesSection: some View {
        Section {
            kidsExpandableHeader(
                title: "Memories",
                systemName: "sparkles",
                tint: HubColor.plum,
                isExpanded: $memoriesExpanded,
                identifier: "disclosure-memories"
            )
            if memoriesExpanded {
                kidsNestedRowsCard {
                    navRow(title: "Milestones", systemName: "star.fill", tint: HubColor.plum, subtitle: milestonesPreviewText, identifier: "nav-milestones", showSeparator: false, section: .milestones)
                    navRow(title: "Memories", systemName: "photo.on.rectangle.angled", tint: HubColor.plum, subtitle: memoriesPreviewText, identifier: "nav-memories", section: .memories)
                    navRow(title: "Monthly recap", systemName: "gift.fill", tint: HubColor.plum, section: .monthlyRecap)
                }
                .transition(Motion.expand(reduceMotion))
            }
        }
        .id("kids.memories")
    }

    /// Milestone count + the most recent one, so the collapsed "Memories"
    /// group hints at real data instead of just a bare chevron.
    private var milestonesPreviewText: String {
        guard let kidID = familyProfile.selectedKid?.id else { return "Nothing logged yet" }
        let entries = MilestoneNote.entries(from: reminders.milestoneItems, forKidID: kidID, firstKidID: familyProfile.profile?.kids.first?.id)
        guard let latest = entries.max(by: { $0.date < $1.date }) else { return "Nothing logged yet" }
        let label = entries.count == 1 ? "1 milestone" : "\(entries.count) milestones"
        let name = latest.value.nilIfBlank ?? latest.kind.title
        return "\(label) · latest: \(name)"
    }

    /// Memory count + the most recent title, so the collapsed "Memories"
    /// group hints at real data instead of just a bare chevron.
    private var memoriesPreviewText: String {
        guard let kidID = familyProfile.selectedKid?.id else { return "Nothing logged yet" }
        let entries = memories.entries(forKidID: kidID)
        guard let latest = entries.max(by: { $0.date < $1.date }) else { return "Nothing logged yet" }
        let label = entries.count == 1 ? "1 memory" : "\(entries.count) memories"
        return "\(label) · latest: \(latest.title)"
    }

    // MARK: - Card rows (Handoff, Growth & health, Memories)

    /// Shared look for the Kids tab's top-level rows (TestFlight 11801):
    /// rounded card, icon in a tinted circle, title, chevron — each row
    /// keeps its own Sage-palette tint (Handoff amber, Growth & health
    /// sage, Memories mauve).
    private func kidsCardRowLabel(title: String, systemName: String, tint: Color, chevronRotation: Double = 0) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(HubColor.textTertiary)
                .rotationEffect(.degrees(chevronRotation))
                .accessibilityHidden(true)
        }
        .padding(14)
        .frame(minHeight: 44)
        .frame(maxWidth: .infinity)
        .sageCard()
        .contentShape(Rectangle())
    }

    /// After the expand animation (~0.2s), scroll the opened section to the
    /// top of the Kids list so Growth & health / Memories content isn't
    /// hidden below the fold (TestFlight 11901). Handoff still presents a
    /// sheet, so it has a scroll id for consistency but no expand state.
    private func scrollKidsSectionIntoView(
        id: String,
        isExpanded: Bool,
        proxy: ScrollViewProxy,
        isStillExpanded: @escaping () -> Bool
    ) {
        guard isExpanded else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard isStillExpanded() else { return }
            hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
                proxy.scrollTo(id, anchor: .top)
            }
        }
    }

    /// Card-style header that expands its section's rows below it — replaces
    /// the system `DisclosureGroup` look so these match the Handoff row.
    private func kidsExpandableHeader(title: String, systemName: String, tint: Color, isExpanded: Binding<Bool>, identifier: String) -> some View {
        Button {
            hubWithAnimation(Motion.gentle, reduceMotion: reduceMotion) { isExpanded.wrappedValue.toggle() }
        } label: {
            kidsCardRowLabel(title: title, systemName: systemName, tint: tint, chevronRotation: isExpanded.wrappedValue ? 90 : 0)
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .accessibilityValue(isExpanded.wrappedValue ? "Expanded" : "Collapsed")
        .accessibilityHint(isExpanded.wrappedValue ? "Hides \(title)" : "Shows \(title)")
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Navigation row

    /// Tinted icon + bold title for a `DisclosureGroup`'s own header row
    /// ("Growth & health" / "Memories") — these used to be plain text with
    /// no icon, indistinguishable from a system list row (TestFlight
    /// 8301), unlike every other colorful card on this tab.
    private func navGroupLabel(title: String, systemName: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            SymbolBadge(systemName: systemName, tint: tint, size: 32)
            Text(title)
                .font(.body.weight(.bold))
                .foregroundStyle(HubColor.ink)
        }
        .padding(.vertical, 4)
    }

    /// One inset card wrapping the rows under Growth & health or Memories,
    /// so they match the header cards above instead of stretching edge to
    /// edge as separately tinted list rows.
    private func kidsNestedRowsCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .sageCard()
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 8, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// A single row inside `kidsNestedRowsCard`: color only on a small icon
    /// badge, primary title, secondary subtitle, and a consistent chevron.
    /// Opens a section by setting `pushedSection` once. A `NavigationLink`
    /// destination inside this stacked card (one `List` row wrapping many
    /// links) was pushing the same screen repeatedly, so Back had to be
    /// tapped over and over to return to Kids.
    private func navRow(
        title: String,
        systemName: String,
        tint: Color,
        subtitle: String? = nil,
        identifier: String? = nil,
        showSeparator: Bool = true,
        section: KidsPushedSection
    ) -> some View {
        VStack(spacing: 0) {
            if showSeparator {
                Divider()
                    .padding(.leading, 56)
            }
            Button {
                pushedSection = section
            } label: {
                HStack(spacing: 12) {
                    SageRowIcon(systemImage: systemName, tint: tint, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                        if let subtitle {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.9)
                        }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(HubColor.textTertiary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .accessibilityIdentifier(identifier ?? "")
    }

}

/// One entry in the "Today" merged timeline.
private enum TodayRowKind: Identifiable {
    case feed(JackFeedEvent)
    case diaper(JackDiaperEvent)
    case sleep(JackSleepEvent)

    var id: String {
        switch self {
        case .feed(let feed): "feed-\(feed.id)"
        case .diaper(let diaper): "diaper-\(diaper.id)"
        case .sleep(let sleep): "sleep-\(sleep.id)"
        }
    }

    var start: Date {
        switch self {
        case .feed(let feed): feed.start
        case .diaper(let diaper): diaper.start
        case .sleep(let sleep): sleep.start
        }
    }
}

/// Which native editor sheet "Today" should open, for an entry that's
/// native-logged (and so editable/deletable). An entry with no match in
/// `JackNativeLogStore` has no target, no chevron, and no tap/swipe action.
private enum TodayEditTarget: Identifiable {
    case feed(NativeLogEntry)
    case diaper(NativeLogEntry)
    case sleep(NativeLogEntry)

    var id: String {
        switch self {
        case .feed(let entry): entry.id
        case .diaper(let entry): entry.id
        case .sleep(let entry): entry.id
        }
    }
}

/// One row in the "Today" list: a time column, an icon, and a title, with a
/// chevron and tap/swipe-to-delete when the entry is editable.
private struct TodayTimelineRow: View {
    var title: String
    var timeLabel: String
    var symbolName: String
    var tint: Color
    var isEditable: Bool
    /// Who logged this entry, while a shift was active when it happened —
    /// shown as a small caption next to the title. Nil most of the time
    /// (no shift was active, or there's nothing native to attribute).
    var authorName: String?
    /// Compact optional-details caption (diapers only, e.g. "Yellow ·
    /// Seedy · Rash") shown on a second line — `nil` leaves the row exactly
    /// as it looked before diaper details existed.
    var detailsText: String? = nil
    /// Small stool-color dot shown next to `detailsText`, when set.
    var detailsColor: Color? = nil
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Text(timeLabel)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(width: 60, alignment: .trailing)
                ZStack {
                    Circle().fill(tint.opacity(0.18))
                    Image(systemName: symbolName)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(tint)
                }
                .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if let authorName {
                            Text(authorName)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(HubColor.textTertiary)
                                .lineLimit(1)
                        }
                    }
                    if let detailsText {
                        HStack(spacing: 4) {
                            if let detailsColor {
                                Circle()
                                    .fill(detailsColor)
                                    .frame(width: 8, height: 8)
                            }
                            Text(detailsText)
                                .font(.caption2)
                                .foregroundStyle(HubColor.textTertiary)
                                .lineLimit(1)
                        }
                    }
                }
                Spacer()
                if isEditable {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(HubColor.textTertiary)
                }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEditable)
    }
}

/// One bar in a Weekly trends chart. `label` is the Dynamic-Type-safe
/// readout shown in the card's callout above the chart — not squeezed onto
/// the bar itself — and `detail` is an optional second line (diapers' wet/
/// dirty/both breakdown).
private struct WeeklyTrendBar: Identifiable, Equatable {
    var date: Date
    var value: Double
    var label: String
    var detail: String?
    var id: Date { date }
}

/// The "Weekly trends" screen pushed from Growth & health — one compact
/// Swift Charts bar per metric (feeds, sleep, diapers, and milk when there's
/// bottle data), each with its own "Avg N/day" summary and a callout for the
/// selected (or today's) bar instead of text squeezed onto short bars.
private struct WeeklyTrendsScreen: View {
    var dashboard: JackDashboardData
    var allFeeds: [JackFeedEvent]
    var allDiapers: [JackDiaperEvent]
    var allSleeps: [JackSleepEvent]
    var calendar: Calendar
    var now: Date

    @State private var selectedFeedDay: Date?
    @State private var selectedSleepDay: Date?
    @State private var selectedDiaperDay: Date?
    @State private var selectedMilkDay: Date?

    private var today: Date { calendar.startOfDay(for: now) }
    private var windowStart: Date { dashboard.days.first?.start ?? today }
    private var periodDays: Int { dashboard.days.count }

    var body: some View {
        List {
            Section {
                WeeklyTrendCard(
                    bars: feedBars,
                    color: HubColor.amber,
                    today: today,
                    calendar: calendar,
                    summary: feedSummary,
                    emptyText: "No feeds logged this week",
                    accessibilityLabel: "Feeds per day for the last 7 days",
                    selectedDay: $selectedFeedDay
                )
            } header: {
                SageSectionHeader("Feeds")
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            Section {
                WeeklyTrendCard(
                    bars: sleepBars,
                    color: HubColor.sage,
                    today: today,
                    calendar: calendar,
                    summary: sleepSummary,
                    emptyText: "No sleep logged this week",
                    accessibilityLabel: "Sleep hours per day for the last 7 days",
                    selectedDay: $selectedSleepDay
                )
            } header: {
                SageSectionHeader("Sleep")
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            Section {
                WeeklyTrendCard(
                    bars: diaperBars,
                    color: HubColor.plum,
                    today: today,
                    calendar: calendar,
                    summary: diaperSummary,
                    emptyText: "No diapers logged this week",
                    accessibilityLabel: "Diapers per day for the last 7 days",
                    selectedDay: $selectedDiaperDay
                )
            } header: {
                SageSectionHeader("Diapers")
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            if dashboard.showsMilk, let unit = dashboard.milkUnit {
                Section {
                    WeeklyTrendCard(
                        bars: milkBars(unit: unit),
                        color: Color("HubHoney"),
                        today: today,
                        calendar: calendar,
                        summary: milkSummary(unit: unit),
                        emptyText: "No bottles logged this week",
                        accessibilityLabel: "Bottle milk per day in \(unit.label)",
                        selectedDay: $selectedMilkDay
                    )
                } header: {
                    SageSectionHeader("Milk · \(unit.label)")
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            SageBottomSpacer()
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Weekly trends")
        .navigationBarTitleDisplayMode(.inline)
        .hubCanvas()
    }

    // MARK: - Bars

    private var feedBars: [WeeklyTrendBar] {
        dashboard.days.map { day in
            WeeklyTrendBar(
                date: day.start,
                value: Double(day.feedCount),
                label: day.feedCount == 1 ? "1 feed" : "\(day.feedCount) feeds",
                detail: nil
            )
        }
    }

    private var sleepBars: [WeeklyTrendBar] {
        dashboard.days.map { day in
            let hours = day.sleepMinutes / 60
            return WeeklyTrendBar(date: day.start, value: hours, label: Self.sleepDurationLabel(hours: hours), detail: nil)
        }
    }

    private var diaperBars: [WeeklyTrendBar] {
        dashboard.days.map { day in
            var parts: [String] = []
            if day.wet > 0 { parts.append("\(day.wet) wet") }
            if day.dirty > 0 { parts.append("\(day.dirty) dirty") }
            if day.both > 0 { parts.append("\(day.both) both") }
            return WeeklyTrendBar(
                date: day.start,
                value: Double(day.diaperCount),
                label: day.diaperCount == 1 ? "1 diaper" : "\(day.diaperCount) diapers",
                detail: parts.isEmpty ? nil : parts.joined(separator: " · ")
            )
        }
    }

    private func milkBars(unit: VolumeUnit) -> [WeeklyTrendBar] {
        dashboard.days.map { day in
            WeeklyTrendBar(date: day.start, value: day.milk, label: VolumeText.bothUnits(day.milk, unit: unit), detail: nil)
        }
    }

    private static func sleepDurationLabel(hours: Double) -> String {
        let minutes = Int((hours * 60).rounded())
        guard minutes > 0 else { return "0m" }
        let h = minutes / 60
        let m = minutes % 60
        if h == 0 { return "\(m)m" }
        if m == 0 { return "\(h)h" }
        return "\(h)h \(m)m"
    }

    // MARK: - Summaries ("Avg 8 feeds/day, up 1 vs last week")

    private var feedSummary: String? {
        WeeklyTrendSummary.line(
            currentTotal: Double(dashboard.days.map(\.feedCount).reduce(0, +)),
            periodDays: periodDays,
            previousAverage: previousAverage(dates: allFeeds.map(\.start)),
            noun: "feeds",
            totalNoun: "feeds",
            formatValue: WeeklyTrendSummary.countFormat
        )
    }

    private var sleepSummary: String? {
        WeeklyTrendSummary.line(
            currentTotal: dashboard.days.map(\.sleepMinutes).reduce(0, +) / 60,
            periodDays: periodDays,
            previousAverage: previousSum(events: allSleeps.map { ($0.start, $0.durationSeconds / 3600) }),
            noun: "hr",
            totalNoun: "hr",
            formatValue: WeeklyTrendSummary.decimalFormat
        )
    }

    private var diaperSummary: String? {
        WeeklyTrendSummary.line(
            currentTotal: Double(dashboard.days.map(\.diaperCount).reduce(0, +)),
            periodDays: periodDays,
            previousAverage: previousAverage(dates: allDiapers.filter { $0.kind != .dry }.map(\.start)),
            noun: "diapers",
            totalNoun: "diapers",
            formatValue: WeeklyTrendSummary.countFormat
        )
    }

    private func milkSummary(unit: VolumeUnit) -> String? {
        let bottleEvents: [(Date, Double)] = allFeeds.compactMap { feed in
            guard feed.kind == .bottle, let amount = feed.bottleAmount, let source = feed.bottleUnit else { return nil }
            return (feed.start, unit.amount(amount, convertedFrom: source))
        }
        return WeeklyTrendSummary.line(
            currentTotal: dashboard.days.map(\.milk).reduce(0, +),
            periodDays: periodDays,
            previousAverage: previousSum(events: bottleEvents),
            noun: unit.label,
            totalNoun: unit.label,
            formatValue: WeeklyTrendSummary.decimalFormat
        )
    }

    /// Average count-per-day in the 7 days before `windowStart`, or nil if
    /// no events fall in that prior window at all (typical when the free
    /// 7-day history cap means there simply isn't a "last week" to compare
    /// to) — callers then omit the "vs last week" clause entirely rather
    /// than inventing a comparison.
    private func previousAverage(dates: [Date]) -> Double? {
        previousSum(events: dates.map { ($0, 1.0) })
    }

    private func previousSum(events: [(Date, Double)]) -> Double? {
        guard periodDays > 0, let previousStart = calendar.date(byAdding: .day, value: -periodDays, to: windowStart) else { return nil }
        let matching = events.filter { $0.0 >= previousStart && $0.0 < windowStart }
        guard !matching.isEmpty else { return nil }
        let total = matching.reduce(0.0) { $0 + $1.1 }
        return total / Double(periodDays)
    }
}

/// Shared "Avg N/day" phrasing for every Weekly trends summary line, pulled
/// out of `WeeklyTrendsScreen` as plain logic with no SwiftUI dependency so
/// it's unit-testable.
enum WeeklyTrendSummary {
    /// `currentTotal` is the metric's total over the `periodDays`-day
    /// window; `previousAverage` is nil when the prior `periodDays` aren't
    /// available (typical under the free history cap), which omits the
    /// "vs last week" clause rather than inventing a comparison.
    static func line(
        currentTotal: Double,
        periodDays: Int,
        previousAverage: Double?,
        noun: String,
        totalNoun: String,
        formatValue: (Double) -> String
    ) -> String? {
        guard periodDays > 0 else { return nil }
        let currentAverage = currentTotal / Double(periodDays)
        let formattedAverage = formatValue(currentAverage)
        let zeroText = formatValue(0)
        if formattedAverage == zeroText {
            guard currentTotal > 0 else { return nil }
            let count = Int(currentTotal.rounded())
            let noun = (count == 1 && totalNoun.hasSuffix("s") && totalNoun != "hrs")
                ? String(totalNoun.dropLast())
                : totalNoun
            return "\(formatValue(currentTotal)) \(noun) logged this week"
        }
        let base = "Avg \(formattedAverage) \(noun)/day"
        guard let previousAverage else { return base }
        let delta = currentAverage - previousAverage
        let formattedDelta = formatValue(abs(delta))
        if formattedDelta == zeroText { return "\(base) · about the same as last week" }
        let direction = delta > 0 ? "up" : "down"
        return "\(base) · \(direction) \(formattedDelta) vs last week"
    }

    static func countFormat(_ value: Double) -> String {
        String(Int(value.rounded()))
    }

    static func decimalFormat(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }
}

/// A single Weekly trends metric card: a Dynamic-Type-safe callout for the
/// selected (or today's) day above a compact bar chart, instead of text
/// squeezed onto short bars. Today's bar always reads at full strength;
/// every other day sits at a lower opacity so "today" is obvious at a
/// glance even before tapping anything.
private struct WeeklyTrendCard: View {
    @Environment(\.colorScheme) private var colorScheme
    var bars: [WeeklyTrendBar]
    var color: Color
    var today: Date
    var calendar: Calendar
    var summary: String?
    var emptyText: String
    var accessibilityLabel: String
    @Binding var selectedDay: Date?

    private var hasData: Bool { bars.contains { $0.value > 0 } }

    private var highlighted: WeeklyTrendBar? {
        selectedDay.flatMap { nearestBar(to: $0) } ?? nearestBar(to: today) ?? bars.last
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let summary {
                Text(summary)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HubColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if hasData {
                VStack(alignment: .leading, spacing: 10) {
                    calloutText
                    chart
                        .frame(height: 150)
                }
            } else {
                Text(emptyText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HubColor.muted)
                    .frame(maxWidth: .infinity, minHeight: 80, alignment: .center)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .sageCard()
    }

    @ViewBuilder
    private var calloutText: some View {
        if let bar = highlighted {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(dayLabel(bar.date))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(HubColor.muted)
                    Text(bar.label)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(HubColor.ink)
                }
                if let detail = bar.detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(HubColor.muted)
                }
            }
        }
    }

    private var chart: some View {
        Chart(bars) { bar in
            BarMark(
                x: .value("Day", bar.date, unit: .day),
                y: .value("Value", bar.value)
            )
            .foregroundStyle(fill(for: bar))
            .cornerRadius(4)
        }
        .chartXSelection(value: selectionBinding)
        .chartYScale(domain: 0...maxValue)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HubColor.muted)
            }
        }
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .accessibilityLabel(accessibilityLabel)
    }

    private var selectionBinding: Binding<Date?> {
        Binding(
            get: { selectedDay },
            set: { newValue in selectedDay = newValue.flatMap { nearestBar(to: $0) }?.date }
        )
    }

    private var maxValue: Double {
        max(bars.map(\.value).max() ?? 0, 1)
    }

    private func fill(for bar: WeeklyTrendBar) -> Color {
        let isToday = calendar.isDate(bar.date, inSameDayAs: today)
        let base = isToday ? color : color.opacity(0.55)
        return colorScheme == .dark ? base.deepened(by: 0.12, scheme: .dark) : base
    }

    private func nearestBar(to date: Date) -> WeeklyTrendBar? {
        bars.first { calendar.isDate($0.date, inSameDayAs: date) }
    }

    private func dayLabel(_ date: Date) -> String {
        calendar.isDate(date, inSameDayAs: today) ? "Today" : date.formatted(.dateTime.weekday(.abbreviated))
    }
}

/// Generic "push to a full section" destination, so Growth/Teeth/Vaccines/
/// Health/Solids/Milestones/Memories/Monthly recap each get their own
/// screen without each needing a bespoke wrapper type.
private struct JackSectionScreen<Content: View>: View {
    var title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        List {
            content()
            SageBottomSpacer()
        }
        .listStyle(.insetGrouped)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .hubCanvas()
    }
}

#Preview("Kids") {
    JackView()
        .hubPreview()
}
