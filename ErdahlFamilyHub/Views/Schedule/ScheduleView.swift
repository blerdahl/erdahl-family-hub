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

struct ScheduleView: View {
    @Environment(CalendarStore.self) private var schedule
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedDay = Date()
    @State private var mode: ScheduleMode = .day
    @State private var showingAdd = false
    @State private var editingRoute: EventRoute?

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(selectedDay.formatted(.dateTime.month(.wide)))
                .navigationBarTitleDisplayMode(.large)
                .hubSettings()
                .toolbar {
                    if schedule.access == .granted {
                        ToolbarItem(placement: .primaryAction) {
                            Button {
                                showingAdd = true
                            } label: {
                                Image(systemName: "plus")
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
        }
        .onAppear {
            Task { await schedule.prepare() }
        }
        .onChange(of: weekStart) { _, newValue in
            guard schedule.access == .granted else { return }
            schedule.load(containing: newValue)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch schedule.access {
        case .notDetermined:
            LoadingState(title: "Waiting for Calendar access")
                .overlay(alignment: .bottom) {
                    Button("Allow Calendar Access") {
                        Task { await schedule.prepare() }
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.bottom, 32)
                }
        case .granted:
            if !schedule.hasLoaded {
                LoadingState(title: "Loading your calendar")
            } else if schedule.calendars.isEmpty {
                refreshablePlaceholder(
                    "No calendars yet",
                    message: "A shared calendar or an account you add in iOS Settings shows up here. Pull to refresh after it appears."
                )
            } else if schedule.includedCalendars.isEmpty {
                refreshablePlaceholder(
                    "No calendars selected",
                    message: "Turn on the calendars you want under Settings. The gear is at the top of this screen."
                )
            } else {
                VStack(spacing: 0) {
                    controlBar
                    if mode == .week {
                        weekMode
                    } else {
                        dayMode
                    }
                }
                .background(HubColor.canvas)
                .refreshable { schedule.load(containing: selectedDay) }
            }
        case .denied:
            AccessPrompt(
                title: "Calendar Access Is Off",
                systemImage: "calendar",
                message: "Turn on full Calendar access to see events and add new ones. Events are saved to the calendar you pick.",
                access: schedule.access,
                request: { Task { await schedule.prepare() } }
            )
        case .restricted:
            AccessPrompt(
                title: "Calendar Is Restricted",
                systemImage: "calendar",
                message: "This iPhone’s restrictions are blocking Calendar.",
                access: schedule.access,
                request: {}
            )
        case .writeOnly:
            AccessPrompt(
                title: "Full Calendar Access",
                systemImage: "calendar",
                message: "Write-only access can’t show your schedule. Allow full access in Settings.",
                access: schedule.access,
                request: {}
            )
        }
    }

    private var controlBar: some View {
        VStack(spacing: 12) {
            HStack {
                shiftButton(systemName: "chevron.left", label: mode == .week ? "Previous week" : "Previous day", direction: -1)
                Spacer()
                VStack(spacing: 2) {
                    Text(selectedDay.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(.subheadline.weight(.semibold))
                    if !Calendar.current.isDateInToday(selectedDay) {
                        Button("Today") { selectedDay = Date() }
                            .font(.caption.weight(.semibold))
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer()
                shiftButton(systemName: "chevron.right", label: mode == .week ? "Next week" : "Next day", direction: 1)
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

    private var dayMode: some View {
        VStack(spacing: 0) {
            weekStrip
            dayAgenda
        }
    }

    private var weekStrip: some View {
        HStack(spacing: 0) {
            ForEach(weekDays, id: \.self) { day in
                Button {
                    selectedDay = day
                } label: {
                    VStack(spacing: 6) {
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(day.formatted(.dateTime.day()))
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 34, height: 34)
                            .background(dayBackground(day), in: Circle())
                            .foregroundStyle(dayForeground(day))
                            .overlay {
                                if isSelected(day), !isToday(day) {
                                    Circle().stroke(Color.accentColor, lineWidth: 1.5)
                                }
                            }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .accessibilityAddTraits(isSelected(day) ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
    }

    private var dayAgenda: some View {
        let events = schedule.events(on: selectedDay)
        let allDay = events.filter(\.isAllDay)
        let timed = events.filter { !$0.isAllDay }
        return List {
            if events.isEmpty {
                ContentUnavailableView(
                    "Nothing scheduled",
                    systemImage: "calendar",
                    description: Text("Add something for \(selectedDay.formatted(.dateTime.weekday(.wide).month(.wide).day())).")
                )
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else {
                if !allDay.isEmpty {
                    Section("All day") {
                        ForEach(allDay) { event in
                            eventRow(event)
                        }
                    }
                }
                if !timed.isEmpty {
                    Section("Scheduled") {
                        ForEach(timed) { event in
                            eventRow(event)
                        }
                    }
                }
            }
        }
        .hubCanvas()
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
                        .background((event.personMarker ?? event.tint).opacity(0.22), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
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
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
            text = text + Text(badge.title).font(.caption.weight(.semibold)).foregroundStyle(badge.personColor)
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
                    .fill(badge.personColor)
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

    private func shift(_ direction: Int) {
        let component: Calendar.Component = mode == .week ? .weekOfYear : .day
        selectedDay = Calendar.current.date(byAdding: component, value: direction, to: selectedDay) ?? selectedDay
    }

    private func isToday(_ day: Date) -> Bool {
        Calendar.current.isDateInToday(day)
    }

    private func isSelected(_ day: Date) -> Bool {
        Calendar.current.isDate(day, inSameDayAs: selectedDay)
    }

    private func dayBackground(_ day: Date) -> Color {
        if isToday(day) { return Color.accentColor }
        return .clear
    }

    private func dayForeground(_ day: Date) -> Color {
        if isToday(day) {
            return colorScheme == .dark ? Color.black.opacity(0.88) : Color.white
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
                                Text("This is part of a repeating event. Saving or deleting changes this occurrence only.")
                            }
                            if !draft.alsoOnCalendarTitles.isEmpty {
                                Text("The same time is also on \(draft.alsoOnCalendarTitles.formatted(.list(type: .and))). Saving or deleting changes this calendar’s copy.")
                            }
                        }
                    }
                }

                Section {
                    if pickerCalendars.isEmpty {
                        Text("There’s no calendar you can add events to.")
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
                Text(draft.isRecurring ? "This removes one occurrence from the calendar." : "This removes the event from the calendar.")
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
