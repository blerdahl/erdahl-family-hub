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

    var body: some View {
        NavigationStack {
            content
                .sageBrandToolbar(title: "Schedule")
                .hubSettings()
                .toolbar {
                    if schedule.access == .granted {
                        ToolbarItem(placement: .primaryAction) {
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
                    SageScreenHeader(todayEventsSubtitle)
                    controlBar
                    if mode == .week {
                        weekMode
                    } else {
                        monthMode
                    }
                }
                .background(HubBackground())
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

    /// Events on the actual calendar day "today," independent of whichever
    /// day `selectedDay` has scrolled to — a one-line status for the header
    /// now that the nav bar no longer shows the month name.
    private var todayEventsSubtitle: String {
        let count = schedule.events(on: Date()).count
        if count == 0 { return "Nothing today" }
        return count == 1 ? "1 event today" : "\(count) events today"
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
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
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
        VStack(spacing: 0) {
            monthGrid
            Divider()
            dayAgenda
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
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    private func monthCell(_ day: Date) -> some View {
        let inCurrentMonth = Calendar.current.isDate(day, equalTo: selectedDay, toGranularity: .month)
        let hasEvents = !schedule.events(on: day).isEmpty
        return Button {
            selectedDay = day
        } label: {
            VStack(spacing: 4) {
                Text(day.formatted(.dateTime.day()))
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 30, height: 30)
                    .background(dayBackground(day), in: Circle())
                    .foregroundStyle(inCurrentMonth ? dayForeground(day) : Color.secondary.opacity(0.35))
                Circle()
                    .fill(hasEvents ? HubColor.sage : Color.clear)
                    .frame(width: 5, height: 5)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()) + (hasEvents ? ", has events" : ""))
        .accessibilityAddTraits(isSelected(day) ? .isSelected : [])
    }

    private var dayAgenda: some View {
        let events = schedule.events(on: selectedDay)
        let allDay = events.filter(\.isAllDay)
        let timed = events.filter { !$0.isAllDay }
        return List {
            if events.isEmpty {
                SageEmptyState(
                    systemImage: "calendar",
                    title: "Nothing scheduled",
                    caption: "Add an event to get the day started.",
                    tint: HubColor.sage,
                    actionTitle: "Add event"
                ) {
                    showingAdd = true
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else {
                if !allDay.isEmpty {
                    Section {
                        ForEach(allDay) { event in
                            eventRow(event)
                        }
                    } header: {
                        SageSectionHeader("All day")
                    }
                }
                if !timed.isEmpty {
                    Section {
                        ForEach(timed) { event in
                            eventRow(event)
                        }
                    } header: {
                        SageSectionHeader("Scheduled")
                    }
                }
            }
        }
        .hubCanvas()
        .sageTabBarClearance()
    }

    private var weekMode: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 6) {
                ForEach(weekDays, id: \.self) { day in
                    weekColumn(day)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 24)
        }
        .sageTabBarClearance()
        .coachAnchor("schedule.agenda")
    }

    private func weekColumn(_ day: Date) -> some View {
        let events = schedule.events(on: day)
        return VStack(spacing: 6) {
            Button {
                selectedDay = day
            } label: {
                VStack(spacing: 4) {
                    Text(day.formatted(.dateTime.weekday(.narrow)))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(day.formatted(.dateTime.day()))
                        .font(.caption.weight(.bold))
                        .frame(width: 28, height: 28)
                        .background(dayBackground(day), in: Circle())
                        .foregroundStyle(dayForeground(day))
                }
            }
            .buttonStyle(.plain)

            ForEach(events) { event in
                Button {
                    editingRoute = EventRoute(event)
                } label: {
                    Text(weekChipText(event))
                        .font(.caption2.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .lineLimit(5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                        .padding(.leading, stripeWidth(event))
                        .background((event.personMarker(adults: familyProfile.profile?.adults ?? []) ?? event.tint).opacity(0.22), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(alignment: .leading) {
                            calendarStripes(event)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .foregroundStyle(Color.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(event.displayTitle), \(event.timeRangeLabel), \(event.calendarLabel)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func eventRow(_ event: CalendarEventItem) -> some View {
        Button {
            editingRoute = EventRoute(event)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                calendarStripes(event)
                    .frame(width: stripeWidth(event))
                VStack(alignment: .leading, spacing: 4) {
                    Text(event.displayTitle)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    Text(event.timeRangeLabel)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let location = event.location.nilIfBlank {
                        Label(location, systemImage: "mappin.and.ellipse")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    calendarNames(event)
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
        .accessibilityLabel("\(event.displayTitle), \(event.timeRangeLabel), \(event.calendarLabel)")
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

    private func weekChipText(_ event: CalendarEventItem) -> String {
        let title = event.isAllDay
            ? event.displayTitle
            : "\(event.start.formatted(date: .omitted, time: .shortened)) \(event.displayTitle)"
        return "\(title)\n\(event.calendarLabel)"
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
        let component: Calendar.Component = mode == .week ? .weekOfYear : .month
        selectedDay = Calendar.current.date(byAdding: component, value: direction, to: selectedDay) ?? selectedDay
    }

    private func isToday(_ day: Date) -> Bool {
        Calendar.current.isDateInToday(day)
    }

    private func isSelected(_ day: Date) -> Bool {
        Calendar.current.isDate(day, inSameDayAs: selectedDay)
    }

    /// Today = solid sage fill; a selected day that isn't today = a
    /// lighter sage fill (used by both the week picker's day chips and the
    /// month grid) — was a thin `sectionSchedule` (dusty blue) stroke ring
    /// for "selected but not today," rather than the mockup's sage fill.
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
}

struct EventEditorSheet: View {
    @Environment(CalendarStore.self) private var schedule
    @Environment(\.dismiss) private var dismiss

    @State private var draft: EventDraft
    @State private var confirmDelete = false
    @State private var localError: String?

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
                        .disabled(!canSave)
                }
            }
            .onChange(of: draft.isAllDay) { _, isAllDay in
                normalizeDates(isAllDay: isAllDay)
            }
            .onChange(of: draft.start) { _, newStart in
                keepEndAfterStart(newStart)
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
        Task {
            do {
                try schedule.save(draft)
                dismiss()
            } catch {
                localError = error.localizedDescription
            }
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
