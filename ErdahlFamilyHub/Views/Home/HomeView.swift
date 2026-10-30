import Charts
import SwiftUI

struct HomeView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(JackStore.self) private var jack
    @Environment(HubSettings.self) private var settings
    @Environment(HubNavigation.self) private var navigation
    @Environment(TaskNotificationScheduler.self) private var notifications

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(Date.now, format: .dateTime.weekday(.wide).month(.wide).day())
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)

                    if settings.householdPerson == nil {
                        identityCard
                    }

                    LazyVGrid(columns: columns, spacing: 12) {
                        overdueCard
                        groceriesCard
                        pantryCard
                        askCard
                        doneCard
                        jackCard
                    }

                    if showOpenChart {
                        openChartCard
                    }

                    scheduleCard
                }
                .padding(16)
            }
            .background(HubColor.canvas)
            .navigationTitle("Home")
            .navigationBarTitleDisplayMode(.large)
            .hubSettings()
            .refreshable {
                await reminders.refresh()
                schedule.reloadAnchor()
                await jack.refreshIfSignedIn()
            }
        }
        .task {
            await reminders.prepare()
            await schedule.prepare()
        }
    }

    private var identityCard: some View {
        HouseholdIdentityPrompt(message: "Who uses this phone?") { person in
            Task {
                await notifications.choosePerson(person, settings: settings, reminders: reminders)
            }
        }
        .padding(16)
        .hubCard()
    }

    private var overdueCard: some View {
        GlanceCard(
            systemImage: "exclamationmark.circle.fill",
            tint: reminders.overdueCount == 0 ? Color.secondary : Color.red,
            title: "Overdue",
            hint: "Opens to-dos"
        ) {
            navigation.tab = .todos
        } content: {
            if let message = reminderBlocker {
                statusText(message)
            } else if !reminders.hasLoaded {
                ProgressView()
            } else {
                HeroStat(
                    value: "\(reminders.overdueCount)",
                    label: reminders.overdueCount == 1 ? "task" : "tasks",
                    tint: reminders.overdueCount == 0 ? Color.secondary : Color.red
                )
            }
        }
    }

    private var groceriesCard: some View {
        GlanceCard(
            systemImage: "cart.fill",
            tint: Color.accentColor,
            title: "Groceries",
            hint: "Opens groceries"
        ) {
            navigation.tab = .groceries
        } content: {
            if let message = reminderBlocker {
                statusText(message)
            } else if !reminders.hasLoaded {
                ProgressView()
            } else if reminders.resolvedGroceries == nil {
                statusText("Pick a list in Settings.")
            } else {
                HStack(alignment: .center, spacing: 8) {
                    HeroStat(value: "\(openGroceries.count)", label: "left", tint: Color.accentColor)
                    Spacer(minLength: 4)
                    ProgressRing(progress: groceryProgress, tint: Color.accentColor)
                        .frame(width: 48, height: 48)
                }
            }
        }
    }

    private var doneCard: some View {
        GlanceCard(
            systemImage: "checkmark.circle.fill",
            tint: Color.accentColor,
            title: "Today",
            hint: "Opens to-dos"
        ) {
            navigation.tab = .todos
        } content: {
            if let message = reminderBlocker {
                statusText(message)
            } else if !reminders.hasLoaded {
                ProgressView()
            } else {
                HStack(alignment: .center, spacing: 8) {
                    HeroStat(value: "\(doneTodayCount)", label: "done", tint: Color.accentColor)
                    Spacer(minLength: 4)
                    ProgressRing(progress: doneProgress, tint: Color.accentColor)
                        .frame(width: 48, height: 48)
                }
            }
        }
    }

    private var pantryCard: some View {
        GlanceCard(
            systemImage: "archivebox.fill",
            tint: Color.accentColor,
            title: "Pantry",
            hint: "Opens pantry"
        ) {
            navigation.tab = .groceries
            navigation.showPantry = true
        } content: {
            if let message = reminderBlocker {
                statusText(message)
            } else if !reminders.hasLoaded {
                ProgressView()
            } else {
                HeroStat(value: "\(reminders.incompletePantryCount)", label: "stocked", tint: Color.accentColor)
            }
        }
    }

    private var askCard: some View {
        GlanceCard(
            systemImage: "bubble.left.and.bubble.right.fill",
            tint: HubColor.ben,
            title: "Ask",
            hint: "Opens Ask"
        ) {
            navigation.tab = .ask
        } content: {
            Text("Chat")
                .font(.title2.weight(.bold))
                .foregroundStyle(HubColor.ben)
        }
    }

    private var jackCard: some View {
        GlanceCard(
            systemImage: "figure.and.child.holdinghands",
            tint: HubColor.jordyn,
            title: "Jack",
            hint: "Opens Jack"
        ) {
            navigation.tab = .jack
        } content: {
            jackContent
        }
    }

    @ViewBuilder
    private var jackContent: some View {
        if let summary = jack.summary {
            HStack(alignment: .center, spacing: 8) {
                HeroStat(
                    value: "\(summary.feedCountToday)",
                    label: jackFeedLabel,
                    tint: HubColor.jordyn
                )
                Spacer(minLength: 4)
                ProgressRing(progress: feedProgress(count: summary.feedCountToday), tint: HubColor.jordyn)
                    .frame(width: 48, height: 48)
            }
        } else if jack.isSignedIn && (jack.isLoading || jack.isAuthenticating) {
            ProgressView()
        } else if jack.isSignedIn {
            statusText("Not available.")
        } else {
            Text("Sign in")
                .font(.title2.weight(.bold))
                .foregroundStyle(HubColor.jordyn)
        }
    }

    private var openChartCard: some View {
        WideCard(systemImage: "checklist", tint: Color.accentColor, title: "Open", hint: "Opens to-dos") {
            navigation.tab = .todos
        } content: {
            Chart(personBars) { bar in
                BarMark(
                    x: .value("Person", bar.name),
                    y: .value("Open", bar.count)
                )
                .foregroundStyle(by: .value("Person", bar.name))
                .cornerRadius(6)
            }
            .chartForegroundStyleScale([
                "Ben": HubColor.ben,
                "Jordyn": HubColor.jordyn,
                "Unassigned": Color.secondary
            ])
            .chartLegend(.hidden)
            .chartYScale(domain: 0.0...Double(max(personBars.map(\.count).max() ?? 0, 1)))
            .chartYAxis(.hidden)
            .frame(height: 110)
            .allowsHitTesting(false)
            .accessibilityLabel(personBars.map { "\($0.name) \($0.count)" }.joined(separator: ", "))
        }
    }

    private var scheduleCard: some View {
        WideCard(systemImage: "calendar", tint: Color.accentColor, title: "Schedule", hint: "Opens the schedule") {
            navigation.tab = .schedule
        } content: {
            scheduleContent
        }
    }

    @ViewBuilder
    private var scheduleContent: some View {
        switch schedule.access {
        case .notDetermined:
            statusText("Calendar access is needed.")
        case .denied, .writeOnly:
            statusText("Calendar access is off.")
        case .restricted:
            statusText("Calendar is restricted.")
        case .granted:
            if !schedule.hasLoaded {
                ProgressView()
            } else if schedule.calendars.isEmpty {
                statusText("No calendars yet.")
            } else if schedule.includedCalendars.isEmpty {
                statusText("Turn calendars on in Settings.")
            } else if upcomingRows.isEmpty {
                statusText("Nothing soon.")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(upcomingRows) { row in
                        HStack(spacing: 8) {
                            Text(row.dayTitle)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 62, alignment: .leading)
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(row.event.personMarker ?? row.event.tint)
                                .frame(width: 4, height: 22)
                            Text(shortTime(row.event))
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 72, alignment: .leading)
                            Text(row.event.displayTitle)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                        }
                    }
                    if hiddenUpcomingCount > 0 {
                        Text("+\(hiddenUpcomingCount)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func statusText(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var reminderBlocker: String? {
        switch reminders.access {
        case .notDetermined:
            return "Access needed."
        case .denied, .writeOnly:
            return "Access is off."
        case .restricted:
            return "Reminders are restricted."
        case .granted:
            return nil
        }
    }

    private var openTodos: [ReminderItem] {
        reminders.todos.filter { !$0.isCompleted }
    }

    private var openGroceries: [ReminderItem] {
        reminders.groceryItems.filter { !$0.isCompleted }
    }

    private var groceryProgress: Double {
        let total = reminders.groceryItems.count
        guard total > 0 else { return 0 }
        let done = reminders.groceryItems.filter(\.isCompleted).count
        return Double(done) / Double(total)
    }

    private var dueToday: [ReminderItem] {
        reminders.todos.filter { item in
            guard let due = item.dueDate else { return false }
            return Calendar.current.isDateInToday(due)
        }
    }

    private var doneTodayCount: Int {
        dueToday.filter(\.isCompleted).count
    }

    private var doneProgress: Double {
        guard !dueToday.isEmpty else { return 0 }
        return Double(doneTodayCount) / Double(dueToday.count)
    }

    private var showOpenChart: Bool {
        if reminders.access != .granted { return false }
        if !reminders.hasLoaded { return false }
        return openTodos.isEmpty == false
    }

    private var personBars: [PersonBar] {
        [
            PersonBar(name: "Ben", count: openTodos.filter { $0.assignee == .ben }.count),
            PersonBar(name: "Jordyn", count: openTodos.filter { $0.assignee == .jordyn }.count),
            PersonBar(name: "Unassigned", count: openTodos.filter { $0.assignee == nil }.count)
        ]
    }

    private var jackFeedLabel: String {
        if let typical = jack.dashboard?.typicalFeedCount {
            return "feeds · \(typical) usual"
        }
        return "feeds"
    }

    private func feedProgress(count: Int) -> Double {
        guard let typical = jack.dashboard?.typicalFeedCount, typical > 0 else {
            if count > 0 {
                return 1
            }
            return 0
        }
        return min(Double(count) / Double(typical), 1)
    }

    private var upcomingRows: [UpcomingRow] {
        var rows: [UpcomingRow] = []
        for group in upcomingGroups {
            for event in group.events {
                if rows.count >= 3 { return rows }
                rows.append(
                    UpcomingRow(
                        id: "\(group.day.timeIntervalSince1970)-\(event.id)",
                        dayTitle: dayTitle(group.day),
                        event: event
                    )
                )
            }
        }
        return rows
    }

    private var hiddenUpcomingCount: Int {
        let total = upcomingGroups.reduce(0) { $0 + $1.events.count }
        return max(0, total - upcomingRows.count)
    }

    private var upcomingGroups: [(day: Date, events: [CalendarEventItem])] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let days = (0..<4).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        return days.compactMap { day in
            let events = schedule.comingUp
                .filter { $0.occurs(on: day, calendar: calendar) }
                .sorted { lhs, rhs in
                    if lhs.isAllDay != rhs.isAllDay {
                        return lhs.isAllDay && !rhs.isAllDay
                    }
                    if lhs.start != rhs.start { return lhs.start < rhs.start }
                    return lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle) == .orderedAscending
                }
            guard !events.isEmpty else { return nil }
            return (day, events)
        }
    }

    private func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInTomorrow(day) { return "Tomorrow" }
        return day.formatted(.dateTime.weekday(.abbreviated))
    }

    private func shortTime(_ event: CalendarEventItem) -> String {
        if event.isAllDay { return "All day" }
        return event.start.formatted(date: .omitted, time: .shortened)
    }
}

private struct PersonBar: Identifiable {
    var name: String
    var count: Int
    var id: String { name }
}

private struct UpcomingRow: Identifiable {
    var id: String
    var dayTitle: String
    var event: CalendarEventItem
}

private struct GlanceCard<Content: View>: View {
    var systemImage: String
    var tint: Color
    var title: String
    var hint: String
    var action: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    SymbolBadge(systemName: systemImage, tint: tint, size: 30)
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                content()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
            .hubCard(radius: 22)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(hint)
    }
}

private struct WideCard<Content: View>: View {
    var systemImage: String
    var tint: Color
    var title: String
    var hint: String
    var action: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    SymbolBadge(systemName: systemImage, tint: tint, size: 30)
                    Text(title)
                        .font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                content()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .hubCard(radius: 22)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(hint)
    }
}

#Preview("Home") {
    HomeView()
        .hubPreview()
}
