import SwiftUI

/// Sheet identity for one occurrence. `CalendarEventItem` carries a `Color`, which
/// is not `Hashable`, and newer SDKs require `sheet(item:)` values to be both.
private struct EventRoute: Identifiable, Hashable {
    let id: String
    let draft: EventDraft

    init(_ event: CalendarEventItem) {
        id = event.id
        draft = EventDraft(item: event)
    }
}

/// The draft smart-add just parsed, waiting for `EventEditorSheet` to
/// present once the smart-add sheet has finished dismissing.
private struct SmartAddRoute: Identifiable, Hashable {
    let id = UUID()
    let draft: EventDraft
}

struct ScheduleView: View {
    @Environment(CalendarStore.self) private var schedule
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedDay = Date()
    @State private var mode: ScheduleMode = .week
    @State private var showingAdd = false
    @State private var editingRoute: EventRoute?
    @State private var showingSmartAdd = false
    @State private var smartAddResult: EventDraft?
    @State private var smartAddRoute: SmartAddRoute?
    /// Full-width iPad layout (always false on iPhone).
    @Environment(\.hubIPadWide) private var iPadWide
    @State private var iPadWidth: CGFloat = 0
    @State private var iPadHeight: CGFloat = 0

    var body: some View {
        NavigationStack {
            content
                .sageScreenTitleToolbar(title: "Schedule")
                .toolbar {
                    if schedule.access == .granted {
                        // `.topBarTrailing`, not `.primaryAction` — matches
                        // every other tab's trailing icon so modifier order
                        // (below) reliably decides left-to-right position;
                        // `.primaryAction` is its own placement bucket and
                        // doesn't reorder predictably against `.hubSettings()`'s
                        // own `.topBarTrailing` gear.
                        ToolbarItem(id: "schedule.add", placement: .topBarTrailing) {
                            Menu {
                                Button {
                                    showingAdd = true
                                } label: {
                                    Label("New Event", systemImage: "plus")
                                }
                                Button {
                                    showingSmartAdd = true
                                } label: {
                                    Label("Smart Add", systemImage: "sparkles")
                                }
                            } label: {
                                SageToolbarIcon(systemName: "plus")
                            }
                            .accessibilityLabel("Add event")
                        }
                    }
                }
                // Applied last so its gear lands to the right of "Add
                // event" above — Settings is always the rightmost visible
                // item on every tab. Still shown even when calendar access
                // isn't granted (`schedule.access != .granted`), unlike the
                // Add menu above.
                .hubSettings()
                .sheet(isPresented: $showingAdd) {
                    EventEditorSheet(draft: .create(on: selectedDay, calendarID: schedule.preferredCalendarID()))
                }
                .sheet(item: $editingRoute) { route in
                    EventEditorSheet(draft: route.draft)
                }
                .sheet(isPresented: $showingSmartAdd, onDismiss: {
                    if let smartAddResult {
                        smartAddRoute = SmartAddRoute(draft: smartAddResult)
                        self.smartAddResult = nil
                    }
                }) {
                    SmartEventEntrySheet(calendarID: schedule.preferredCalendarID()) { draft in
                        smartAddResult = draft
                        showingSmartAdd = false
                    }
                }
                .sheet(item: $smartAddRoute) { route in
                    EventEditorSheet(draft: route.draft)
                }
        }
        .onAppear {
            Task { await schedule.prepare() }
        }
        .onChange(of: weekStart) { _, newValue in
            guard schedule.access == .granted, mode == .week else { return }
            schedule.load(containing: newValue)
        }
        .onChange(of: monthStart) { _, newValue in
            guard schedule.access == .granted, mode == .month else { return }
            schedule.load(containing: newValue)
        }
        .onChange(of: mode) { _, newMode in
            schedule.setMode(newMode)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch schedule.access {
        case .notDetermined:
            LoadingState(title: "Waiting for Calendar")
                .overlay(alignment: .bottom) {
                    Button("Allow Calendar Access") {
                        Task { await schedule.prepare() }
                    }
                    .buttonStyle(.sagePrimary)
                    .padding(.horizontal, 48)
                    .padding(.bottom, 32)
                }
        case .granted:
            if !schedule.hasLoaded {
                LoadingState(title: "Loading the calendar")
            } else if schedule.calendars.isEmpty {
                refreshablePlaceholder(
                    "No calendars yet",
                    message: "Add an account, then pull to refresh."
                )
            } else if schedule.includedCalendars.isEmpty {
                refreshablePlaceholder(
                    "No calendars selected",
                    message: "Turn calendars on in Settings."
                )
            } else {
                VStack(spacing: 0) {
                    if iPadWide {
                        scheduleGlanceCard
                            .hubScheduleSideInset()
                            .padding(.top, 8)
                            .padding(.bottom, 8)
                            .hubReadableWidth()
                            .frame(maxWidth: .infinity)
                        controlBar
                    } else {
                        phoneScheduleHeader
                    }
                    if mode == .week {
                        weekMode
                    } else {
                        monthMode
                    }
                }
                .background(HubBackground())
                // iPad: the schedule uses the detail area; each pane inside
                // keeps its own sensible width (see weekMode / monthMode).
                .hubReadableWidth(iPadWide ? .infinity : 700)
                .background {
                    GeometryReader { geo in
                        Color.clear.preference(key: HomeSkyWidthKey.self, value: geo.size.width)
                            .preference(key: HomeSkyHeightKey.self, value: geo.size.height)
                    }
                }
                .onPreferenceChange(HomeSkyWidthKey.self) { width in
                    if width > 0 { iPadWidth = width }
                }
                .onPreferenceChange(HomeSkyHeightKey.self) { height in
                    if height > 0 { iPadHeight = height }
                }
                .refreshable { schedule.load(containing: selectedDay) }
            }
        case .denied:
            AccessPrompt(
                title: "Calendar Access Is Off",
                systemImage: "calendar",
                message: "Turn on Calendar to see and add events.",
                access: schedule.access,
                request: { Task { await schedule.prepare() } }
            )
        case .restricted:
            AccessPrompt(
                title: "Calendar Is Restricted",
                systemImage: "calendar",
                message: "Calendar is restricted on this device.",
                access: schedule.access,
                request: {}
            )
        case .writeOnly:
            AccessPrompt(
                title: "Full Calendar Access",
                systemImage: "calendar",
                message: "Full access is needed to show the schedule.",
                access: schedule.access,
                request: {}
            )
        }
    }

    /// Direction B ("Warm & Clear") unboxed Schedule header for iPhone:
    /// date row with inline Today pill, clean 7-day strip with subtle event
    /// dots, and Week/Month segmented control directly on the warm cream canvas.
    private var phoneScheduleHeader: some View {
        let counts = weekDays.map { schedule.events(on: $0).count }
        return VStack(spacing: 10) {
            HStack {
                shiftButton(systemName: "chevron.left", label: mode == .week ? "Previous week" : "Previous month", direction: -1)
                    .foregroundStyle(HubColor.sage)
                Spacer()
                HStack(spacing: 8) {
                    Text(headerDateText)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(HubColor.ink)
                    if Calendar.current.isDateInToday(selectedDay) {
                        Text("Today")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(HubColor.sage)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(HubColor.sage.opacity(0.14), in: Capsule())
                    } else {
                        Button("Today") { selectedDay = Date() }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(HubColor.sage)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(HubColor.sage.opacity(0.14), in: Capsule())
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer()
                shiftButton(systemName: "chevron.right", label: mode == .week ? "Next week" : "Next month", direction: 1)
                    .foregroundStyle(HubColor.sage)
            }

            if mode == .week {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(zip(weekDays, counts)), id: \.0) { day, count in
                        phoneWeekDayCell(day, count: count)
                    }
                }
                .hubAnimation(Motion.snappy, value: selectedDay)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("schedule.ribbon")
            }

            Picker("Calendar view", selection: $mode) {
                ForEach(ScheduleMode.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 10)
    }

    private func phoneWeekDayCell(_ day: Date, count: Int) -> some View {
        let events = schedule.events(on: day)
        return Button {
            selectedDay = day
        } label: {
            VStack(spacing: 6) {
                Text(day.formatted(.dateTime.weekday(.narrow)))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(HubColor.muted)
                Text(day.formatted(.dateTime.day()))
                    .font(.body.weight(isSelected(day) ? .bold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 34, height: 34)
                    .background(dayBackground(day), in: Circle())
                    .foregroundStyle(dayForeground(day))
                Circle()
                    .fill(count > 0 ? HubColor.sage.opacity(0.7) : Color.clear)
                    .frame(width: 5, height: 5)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("schedule.day.\(Self.dayIdentifierFormatter.string(from: day))")
        .accessibilityLabel(dayAccessibilityLabel(day, events: events))
        .accessibilityAddTraits(isSelected(day) ? .isSelected : [])
    }

    private var controlBar: some View {
        VStack(spacing: 12) {
            HStack {
                shiftButton(systemName: "chevron.left", label: mode == .week ? "Previous week" : "Previous month", direction: -1)
                Spacer()
                VStack(spacing: 4) {
                    Text(headerDateText)
                        .font(.subheadline.weight(.semibold))
                    if Calendar.current.isDateInToday(selectedDay) {
                        Text("Today")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(HubColor.sage)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(HubColor.sage.opacity(0.14), in: Capsule())
                    } else {
                        Button("Today") { selectedDay = Date() }
                            .font(.caption.weight(.semibold))
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer()
                shiftButton(systemName: "chevron.right", label: mode == .week ? "Next week" : "Next month", direction: 1)
            }
            Picker("Calendar view", selection: $mode) {
                ForEach(ScheduleMode.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
        }
        .hubScheduleSideInset()
        .padding(.top, 4)
        .padding(.bottom, 8)
        // iPad: keep the arrows near the date instead of at far screen edges.
        .hubReadableWidth()
        .frame(maxWidth: .infinity)
    }

    private func shiftButton(systemName: String, label: String, direction: Int) -> some View {
        Button {
            shift(direction)
        } label: {
            Image(systemName: systemName)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel(label)
    }

    private var monthMode: some View {
        Group {
        if iPadWide && iPadHeight > 0 && iPadWidth > iPadHeight {
            // iPad landscape: the month sits beside the selected day's
            // agenda instead of squeezing the agenda under a tall grid.
            // No divider between the columns: the agenda sits on the same
            // background as the month grid, like the other screens.
            HStack(alignment: .top, spacing: 0) {
                ScrollView {
                    monthGrid
                        .padding(.top, 8)
                }
                .frame(maxWidth: 520)
                // The agenda list keeps the shared 24pt side inset. Its
                // column ends at the glance card's right edge, so with that
                // inset the cards would stop 24pt short of it. Let the list
                // run on to the detail area's trailing edge instead, where
                // the same 24pt inset lands exactly on the glance card's
                // right edge. The leading padding keeps the columns (and the
                // month grid) where the centered pair used to sit.
                dayAgendaList(drawsBackground: false)
                    .frame(maxWidth: 560 + HubIPadMetrics.listPadding)
            }
            .padding(.leading, HubIPadMetrics.listPadding)
            .frame(maxWidth: 1104 + HubIPadMetrics.listPadding)
            .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 0) {
                monthGrid
                Divider()
                dayAgenda
            }
            .hubReadableWidth()
            .frame(maxWidth: .infinity)
        }
        }
    }

    private var monthGrid: some View {
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(Array(monthWeekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 10) {
                ForEach(monthDays, id: \.self) { day in
                    monthCell(day)
                }
            }
        }
        .hubScheduleSideInset()
        .padding(.top, 4)
        .padding(.bottom, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("schedule.monthGrid")
    }

    private func monthCell(_ day: Date) -> some View {
        let inCurrentMonth = Calendar.current.isDate(day, equalTo: selectedDay, toGranularity: .month)
        let events = schedule.events(on: day)
        return Button {
            selectedDay = day
        } label: {
            VStack(spacing: 4) {
                Text(day.formatted(.dateTime.day()))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: 30, height: 30)
                    .background(monthDayBackground(day), in: Circle())
                    // "Today ringed in sage" per the mockup — only drawn
                    // when today isn't also the filled selection, since a
                    // ring on top of the same-color fill would be invisible.
                    .overlay {
                        if isToday(day), !isSelected(day) {
                            Circle().strokeBorder(HubColor.sage, lineWidth: 1.5)
                        }
                    }
                    .foregroundStyle(inCurrentMonth ? monthDayForeground(day) : Color.secondary.opacity(0.35))
                eventDots(events)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("schedule.day.\(Self.dayIdentifierFormatter.string(from: day))")
        .accessibilityLabel(dayAccessibilityLabel(day, events: events))
        .accessibilityAddTraits(isSelected(day) ? .isSelected : [])
    }

    private var dayAgenda: some View {
        dayAgendaList(drawsBackground: true)
    }

    private func dayAgendaList(drawsBackground: Bool) -> some View {
        let events = schedule.events(on: selectedDay)
        let allDay = events.filter(\.isAllDay)
        let timed = events.filter { !$0.isAllDay }
        return List {
            if events.isEmpty {
                SageEmptyState(
                    systemImage: "sun.max",
                    title: "Nothing on the calendar",
                    caption: "Enjoy the breathing room.",
                    tint: HubColor.sage,
                    actionTitle: "Add event"
                ) {
                    showingAdd = true
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("schedule.empty")
            } else {
                if iPadWide {
                    if !allDay.isEmpty {
                        Section {
                            ForEach(Array(allDay.enumerated()), id: \.element.id) { offset, event in
                                eventRow(event, index: offset)
                            }
                        } header: {
                            SageSectionHeader("All day")
                        }
                    }
                    if !timed.isEmpty {
                        Section {
                            ForEach(Array(timed.enumerated()), id: \.element.id) { offset, event in
                                eventRow(event, index: allDay.count + offset)
                            }
                        } header: {
                            SageSectionHeader("Scheduled")
                        }
                    }
                } else {
                    Section {
                        ForEach(Array((allDay + timed).enumerated()), id: \.element.id) { offset, event in
                            phoneEventRow(event, index: offset)
                        }
                    } header: {
                        Text(events.count == 1 ? "1 event" : "\(events.count) events")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HubColor.muted)
                            .textCase(nil)
                    }
                }
            }
        }
        .listSectionSpacing(12)
        // iPad landscape Month puts this list beside the month grid, which
        // shows the screen's own background. Drawing HubBackground again
        // inside the list restarts the gradient at the column's edge and
        // leaves a faint vertical seam, so there the list stays transparent.
        .scrollContentBackground(.hidden)
        .background {
            if drawsBackground { HubBackground() }
        }
        // iPad: Home-matching list side inset, so event cards line up with the
        // glance card and Week/Month switch (the column adds Home's inset).
        .hubIPadListInsets()
        .coachAnchor("schedule.agenda")
        .sageTabBarClearance()
    }

    /// Compact week summary that replaced the hills header: next-up line
    /// plus a 7-day strip with per-day event-count bars. Tapping a day
    /// selects it for the agenda below, the same as the old week ribbon.
    private var scheduleGlanceCard: some View {
        let counts = weekDays.map { schedule.events(on: $0).count }
        let maxCount = max(counts.max() ?? 0, 1)
        let todayEvents = schedule.events(on: Date())
        let nextUp = ScheduleWeekSummary.nextUpText(
            eventsToday: todayEvents.map {
                ScheduleWeekSummary.UpcomingEvent(
                    title: $0.displayTitle,
                    start: $0.start,
                    end: $0.end,
                    isAllDay: $0.isAllDay
                )
            },
            now: Date()
        )
        return VStack(alignment: .leading, spacing: 12) {
            Text(nextUp)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("schedule.nextUp")

            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(zip(weekDays, counts)), id: \.0) { day, count in
                    glanceDayCell(day, count: count, maxCount: maxCount)
                }
            }
            .hubAnimation(Motion.snappy, value: selectedDay)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("schedule.ribbon")
        }
        .padding(14)
        .sageCard()
    }

    private func glanceDayCell(_ day: Date, count: Int, maxCount: Int) -> some View {
        let events = schedule.events(on: day)
        let barHeight = count == 0 ? 3 : max(6, CGFloat(count) / CGFloat(maxCount) * 22)
        return Button {
            selectedDay = day
        } label: {
            VStack(spacing: 6) {
                Text(day.formatted(.dateTime.weekday(.narrow)))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Text(day.formatted(.dateTime.day()))
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: 32, height: 32)
                    .background(dayBackground(day), in: Circle())
                    .foregroundStyle(dayForeground(day))
                Capsule()
                    .fill(count == 0 ? HubColor.sage.opacity(0.18) : HubColor.sage)
                    .frame(width: 10, height: barHeight)
                    .hubAnimation(Motion.gentle, value: barHeight)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(mode == .week ? "schedule.day.\(Self.dayIdentifierFormatter.string(from: day))" : "schedule.glanceDay.\(Self.dayIdentifierFormatter.string(from: day))")
        .accessibilityLabel(dayAccessibilityLabel(day, events: events))
        .accessibilityAddTraits(isSelected(day) ? .isSelected : [])
    }

    /// Up to 3 small calendar-color dots for a day chip/month cell, plus a
    /// "+N" count past that — never event text, per the mockup (no more
    /// truncated titles crammed into a grid cell).
    private func eventDots(_ events: [CalendarEventItem]) -> some View {
        HStack(spacing: 3) {
            ForEach(Array(events.prefix(3).enumerated()), id: \.offset) { _, event in
                Circle()
                    .fill(event.personMarker(adults: familyProfile.profile?.adults ?? []) ?? event.tint)
                    .frame(width: 5, height: 5)
            }
            if events.count > 3 {
                Text("+\(events.count - 3)")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }

    private func dayAccessibilityLabel(_ day: Date, events: [CalendarEventItem]) -> String {
        let dateText = day.formatted(.dateTime.weekday(.wide).month(.wide).day())
        let countText = events.isEmpty ? "No events" : (events.count == 1 ? "1 event" : "\(events.count) events")
        return isSelected(day) ? "\(dateText), \(countText), selected" : "\(dateText), \(countText)"
    }

    private var weekMode: some View {
        dayAgenda
            .hubReadableWidth()
            .frame(maxWidth: .infinity)
    }

    /// Direction B unified-card event row for iPhone: time column on left,
    /// vertical sage accent bar, event title + calendar on right, separated by
    /// subtle hairlines inside a single rounded white/cream card.
    private func phoneEventRow(_ event: CalendarEventItem, index: Int) -> some View {
        Button {
            editingRoute = EventRoute(event)
        } label: {
            HStack(alignment: .center, spacing: 12) {
                eventTimeColumn(event)
                calendarStripes(event)
                    .frame(width: max(3, stripeWidth(event)), height: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(event.displayTitle)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(HubColor.ink)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    if let location = event.location.nilIfBlank {
                        Label(location, systemImage: "mappin.and.ellipse")
                            .font(.caption)
                            .foregroundStyle(HubColor.muted)
                            .lineLimit(1)
                    }
                    calendarNames(event)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(HubColor.card)
        .listRowSeparatorTint(HubColor.hairline)
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .accessibilityLabel("\(event.isAllDay ? "All day" : event.start.formatted(date: .omitted, time: .shortened)), \(event.displayTitle), Calendar: \(event.calendarLabel)")
        .accessibilityIdentifier("schedule.event.\(index)")
    }

    private func eventRow(_ event: CalendarEventItem, index: Int) -> some View {
        Button {
            editingRoute = EventRoute(event)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                calendarStripes(event)
                    .frame(width: stripeWidth(event))
                eventTimeColumn(event)
                VStack(alignment: .leading, spacing: 4) {
                    Text(event.displayTitle)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    if let location = event.location.nilIfBlank {
                        Label(location, systemImage: "mappin.and.ellipse")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    calendarNames(event)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .sageCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(iPadWide ? EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0) : nil)
        .accessibilityLabel("\(event.isAllDay ? "All day" : event.start.formatted(date: .omitted, time: .shortened)), \(event.displayTitle), Calendar: \(event.calendarLabel)")
        .accessibilityIdentifier("schedule.event.\(index)")
    }

    /// Fixed-leading time column for an event card — start time bold on top,
    /// end time (or "All day") muted underneath. `minWidth` rather than a
    /// hard `width` so it grows at larger Dynamic Type sizes instead of
    /// clipping "12:29 PM".
    private func eventTimeColumn(_ event: CalendarEventItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if event.isAllDay {
                Text("All day")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            } else {
                Text(event.start.formatted(date: .omitted, time: .shortened))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)
                Text(event.end.formatted(date: .omitted, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 58, alignment: .leading)
        .accessibilityHidden(true)
    }

    private func refreshablePlaceholder(_ title: String, message: String) -> some View {
        List {
            ContentUnavailableView(title, systemImage: "calendar", description: Text(message))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .refreshable { schedule.load(containing: selectedDay) }
        .hubCanvas()
    }

    private func stripeWidth(_ event: CalendarEventItem) -> CGFloat {
        let count = max(event.badges.count, 1)
        return CGFloat(count) * 4 + CGFloat(max(count - 1, 0)) * 2
    }

    private func calendarNames(_ event: CalendarEventItem) -> some View {
        let badges = event.badges.isEmpty
            ? [EventCalendarBadge(id: event.calendarID, title: event.calendarTitle, tint: event.tint, allowsModifications: false)]
            : event.badges
        var text = Text("")
        for (index, badge) in badges.enumerated() {
            if index > 0 {
                text = text + Text(" · ").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            text = text + Text(badge.title).font(.caption.weight(.semibold)).foregroundStyle(badge.personColor(adults: familyProfile.profile?.adults ?? []))
        }
        return text.accessibilityHidden(true)
    }

    private func calendarStripes(_ event: CalendarEventItem) -> some View {
        let badges = event.badges.isEmpty
            ? [EventCalendarBadge(id: event.calendarID, title: event.calendarTitle, tint: event.tint, allowsModifications: false)]
            : event.badges
        return HStack(spacing: 2) {
            ForEach(Array(badges.enumerated()), id: \.offset) { _, badge in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(badge.personColor(adults: familyProfile.profile?.adults ?? []))
                    .frame(width: 4)
            }
        }
        .accessibilityHidden(true)
    }

    /// `schedule.day.<yyyy-MM-dd>` accessibility identifiers for day
    /// chips/cells. `en_US_POSIX` keeps the digits ASCII regardless of the
    /// device locale/calendar, matching the `MilestoneNote` date-key pattern.
    private static let dayIdentifierFormatter: DateFormatter = {
        let formatter = DateFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private var weekDays: [Date] {
        WeekCalendar.days(containing: selectedDay)
    }

    private var weekStart: Date {
        WeekCalendar.startOfWeek(containing: selectedDay)
    }

    private var monthDays: [Date] {
        MonthCalendar.gridDays(containing: selectedDay)
    }

    private var monthStart: Date {
        MonthCalendar.startOfMonth(containing: selectedDay)
    }

    private var monthWeekdaySymbols: [String] {
        monthDays.prefix(7).map { $0.formatted(.dateTime.weekday(.abbreviated)) }
    }

    private var headerDateText: String {
        mode == .month
            ? selectedDay.formatted(.dateTime.month(.wide).year())
            : selectedDay.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    private func shift(_ direction: Int) {
        selectedDay = ScheduleNavigation.shifted(selectedDay, by: direction, month: mode == .month, calendar: .current)
    }

    private func isToday(_ day: Date) -> Bool {
        Calendar.current.isDateInToday(day)
    }

    private func isSelected(_ day: Date) -> Bool {
        Calendar.current.isDate(day, inSameDayAs: selectedDay)
    }

    /// Today = solid sage fill; a selected day that isn't today = a
    /// lighter sage fill — used by the week ribbon's day chips. The month
    /// grid uses `monthDayBackground` instead, where today only rings
    /// unless it's also selected.
    private func dayBackground(_ day: Date) -> Color {
        if isToday(day) { return HubColor.sage }
        if isSelected(day) { return HubColor.sage.opacity(0.32) }
        return .clear
    }

    private func dayForeground(_ day: Date) -> Color {
        if isToday(day) {
            return colorScheme == .dark ? Color.black.opacity(0.88) : Color.white
        }
        if isSelected(day) {
            // `sageHeroEnd` only gets *darker* in dark mode (tuned for
            // white text on its own gradient, not general use) — on the
            // `sage.opacity(0.32)` wash from `dayBackground` that read as
            // dark-on-dark in dark mode (TestFlight 8401's diaper-dialog
            // bug class). Plain `sage` lightens in dark mode instead.
            return colorScheme == .dark ? HubColor.sage : HubColor.sageHeroEnd
        }
        return .primary
    }

    /// Month grid only: unlike the week ribbon's chips (where today is
    /// always a solid fill), today here stays unfilled — just the ring
    /// `monthCell` draws — unless it's also the selected day, so "ringed"
    /// and "filled" read as two distinct states per the mockup.
    private func monthDayBackground(_ day: Date) -> Color {
        guard isSelected(day) else { return .clear }
        return isToday(day) ? HubColor.sage : HubColor.sage.opacity(0.32)
    }

    private func monthDayForeground(_ day: Date) -> Color {
        if isSelected(day) {
            if isToday(day) {
                return colorScheme == .dark ? Color.black.opacity(0.88) : Color.white
            }
            return colorScheme == .dark ? HubColor.sage : HubColor.sageHeroEnd
        }
        if isToday(day) { return HubColor.sage }
        return .primary
    }
}

struct EventEditorSheet: View {
    @Environment(CalendarStore.self) private var schedule
    @Environment(\.dismiss) private var dismiss

    @State private var draft: EventDraft
    @State private var confirmDelete = false
    @State private var localError: String?
    @State private var isSaving = false

    init(draft: EventDraft) {
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $draft.title, axis: .vertical)
                        .lineLimit(1...3)
                    TextField("Location", text: $draft.location)
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                        .lineLimit(2...6)
                }

                Section {
                    Toggle("All day", isOn: $draft.isAllDay.animation())
                    DatePicker(
                        "Starts",
                        selection: $draft.start,
                        displayedComponents: draft.isAllDay ? [.date] : [.date, .hourAndMinute]
                    )
                    DatePicker(
                        "Ends",
                        selection: $draft.end,
                        displayedComponents: draft.isAllDay ? [.date] : [.date, .hourAndMinute]
                    )
                } footer: {
                    if draft.isRecurring || !draft.alsoOnCalendarTitles.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            if draft.isRecurring {
                                Text("Changes this occurrence only.")
                            }
                            if !draft.alsoOnCalendarTitles.isEmpty {
                                Text("Also on \(draft.alsoOnCalendarTitles.formatted(.list(type: .and))).")
                            }
                        }
                    }
                }

                Section {
                    if pickerCalendars.isEmpty {
                        Text("No calendar to add to.")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Calendar", selection: $draft.calendarID) {
                            if draft.calendarID.isEmpty {
                                Text("Choose a calendar").tag("")
                            }
                            ForEach(pickerCalendars) { calendar in
                                HStack {
                                    Circle()
                                        .fill(calendar.tint)
                                        .frame(width: 10, height: 10)
                                    Text(calendar.allowsModifications ? calendar.title : "\(calendar.title) (Read-only)")
                                }
                                .tag(calendar.id)
                            }
                        }
                    }
                }

                if draft.id != nil {
                    Section {
                        Button("Delete Event", role: .destructive) {
                            confirmDelete = true
                        }
                    }
                }
            }
            .hubCanvas()
            .navigationTitle(draft.id == nil ? "New Event" : "Edit Event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!canSave || isSaving)
                }
            }
            .onChange(of: draft.isAllDay) { _, isAllDay in
                normalizeDates(isAllDay: isAllDay)
            }
            .onChange(of: draft.start) { _, newStart in
                keepEndAfterStart(newStart)
            }
            .onChange(of: draft.end) { _, _ in
                // Show the same correction Save would make, instead of
                // quietly saving a different end than the one on screen.
                keepEndAfterStart(draft.start)
            }
            .confirmationDialog("Delete this event?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { delete() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(draft.isRecurring ? "Removes this occurrence." : "Removes the event.")
            }
            .alert("Couldn’t save", isPresented: errorPresented) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(localError ?? "")
            }
        }
    }

    private var pickerCalendars: [CalendarInfo] {
        var result = schedule.writableCalendars
        if !draft.calendarID.isEmpty,
           !result.contains(where: { $0.id == draft.calendarID }),
           let current = schedule.calendars.first(where: { $0.id == draft.calendarID }) {
            result.insert(current, at: 0)
        }
        return result
    }

    private var canSave: Bool {
        guard !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard let calendar = schedule.calendars.first(where: { $0.id == draft.calendarID }) else { return false }
        return calendar.allowsModifications
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { localError != nil },
            set: { if !$0 { localError = nil } }
        )
    }

    private func normalizeDates(isAllDay: Bool) {
        let calendar = Calendar.current
        if isAllDay {
            draft.start = calendar.startOfDay(for: draft.start)
            draft.end = calendar.startOfDay(for: max(draft.start, draft.end))
        } else if draft.end <= draft.start {
            draft.end = calendar.date(byAdding: .hour, value: 1, to: draft.start) ?? draft.start.addingTimeInterval(3600)
        }
    }

    private func keepEndAfterStart(_ newStart: Date) {
        let calendar = Calendar.current
        if draft.isAllDay {
            if draft.end < calendar.startOfDay(for: newStart) {
                draft.end = calendar.startOfDay(for: newStart)
            }
        } else if draft.end <= newStart {
            draft.end = calendar.date(byAdding: .hour, value: 1, to: newStart) ?? newStart.addingTimeInterval(3600)
        }
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        Haptics.tap()
        do {
            try schedule.save(draft)
            dismiss()
        } catch {
            isSaving = false
            localError = error.localizedDescription
        }
    }

    private func delete() {
        guard draft.id != nil else { return }
        Task {
            do {
                try schedule.delete(draft)
                dismiss()
            } catch {
                localError = error.localizedDescription
            }
        }
    }
}

#Preview("Schedule") {
    ScheduleView()
        .hubPreview()
}
