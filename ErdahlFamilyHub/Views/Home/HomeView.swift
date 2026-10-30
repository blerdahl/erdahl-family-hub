import Charts
import SwiftUI

struct HomeView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(JackStore.self) private var jack
    @Environment(HubSettings.self) private var settings
    @Environment(HubNavigation.self) private var navigation
    @Environment(TaskNotificationScheduler.self) private var notifications

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(Date.now, format: .dateTime.weekday(.wide).month(.wide).day())
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if settings.householdPerson == nil {
                        identityCard
                    }

                    scheduleCard
                    todosCard
                    groceriesCard
                    jackCard
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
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
        VStack(alignment: .leading, spacing: 12) {
            Text("Who uses this phone?")
                .font(.headline)
            HouseholdIdentityPrompt(
                message: "Mine, and task reminders, follow this choice. It stays on this iPhone."
            ) { person in
                Task {
                    await notifications.choosePerson(person, settings: settings, reminders: reminders)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var scheduleCard: some View {
        DashboardCard(title: "Schedule", systemImage: "calendar", hint: "Opens the schedule") {
            navigation.tab = .schedule
        } content: {
            scheduleContent
        }
    }

    @ViewBuilder
    private var scheduleContent: some View {
        switch schedule.access {
        case .notDetermined:
            cardMessage("Calendar access hasn’t been allowed yet.")
        case .denied, .writeOnly:
            cardMessage("Calendar access is off. Open the schedule to turn it on.")
        case .restricted:
            cardMessage("Calendar is restricted on this iPhone.")
        case .granted:
            if !schedule.hasLoaded {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .center)
            } else if schedule.calendars.isEmpty {
                cardMessage("No calendars on this iPhone yet.")
            } else if schedule.includedCalendars.isEmpty {
                cardMessage("Turn on Ben’s and Jordyn’s calendars in Settings.")
            } else if upcomingRows.isEmpty {
                cardMessage("Nothing scheduled for the next few days.")
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(upcomingRows) { row in
                        if let title = row.dayTitle {
                            Text(title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(row.event.timeRangeLabel)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(row.event.tint)
                                .frame(width: 92, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.event.displayTitle)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(row.event.calendarLabel)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    if hiddenUpcomingCount > 0 {
                        Text("\(hiddenUpcomingCount) more on the schedule")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var todosCard: some View {
        DashboardCard(title: "To-Dos", systemImage: "checklist", hint: "Opens to-dos") {
            navigation.tab = .todos
        } content: {
            todosContent
        }
    }

    @ViewBuilder
    private var todosContent: some View {
        switch reminders.access {
        case .notDetermined:
            cardMessage("Reminders access hasn’t been allowed yet.")
        case .denied, .writeOnly:
            cardMessage("Reminders access is off. Open to-dos to turn it on.")
        case .restricted:
            cardMessage("Reminders are restricted on this iPhone.")
        case .granted:
            if !reminders.hasLoaded {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .center)
            } else if openTodos.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    cardMessage("No open to-dos.")
                    overdueLine
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Chart(personBars) { bar in
                        BarMark(
                            x: .value("Person", bar.name),
                            y: .value("Open", bar.count)
                        )
                        .foregroundStyle(by: .value("Person", bar.name))
                        .annotation(position: .top) {
                            if bar.count > 0 {
                                Text("\(bar.count)")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .chartForegroundStyleScale([
                        "Ben": Color.accentColor,
                        "Jordyn": Color("HubHoney"),
                        "Unassigned": Color.secondary
                    ])
                    .chartLegend(.hidden)
                    .chartYScale(domain: 0.0...Double(max(personBars.map(\.count).max() ?? 0, 1)))
                    .frame(height: 140)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                    Text(personBars.map { "\($0.name) \($0.count)" }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    overdueLine
                }
            }
        }
    }

    private var overdueLine: some View {
        Text(reminders.overdueCount == 0 ? "None overdue" : "\(reminders.overdueCount) overdue")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(reminders.overdueCount == 0 ? Color.secondary : Color.red)
    }

    private var groceriesCard: some View {
        DashboardCard(title: "Groceries", systemImage: "cart.fill", hint: "Opens groceries") {
            navigation.tab = .groceries
        } content: {
            groceriesContent
        }
    }

    @ViewBuilder
    private var groceriesContent: some View {
        switch reminders.access {
        case .notDetermined:
            cardMessage("Reminders access hasn’t been allowed yet.")
        case .denied, .writeOnly:
            cardMessage("Reminders access is off. Open groceries to turn it on.")
        case .restricted:
            cardMessage("Reminders are restricted on this iPhone.")
        case .granted:
            if !reminders.hasLoaded {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .center)
            } else if reminders.resolvedGroceries == nil {
                cardMessage("The Groceries list isn’t chosen yet. Pick it in Settings.")
            } else if openGroceries.isEmpty {
                cardMessage("The grocery list is clear.")
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(openGroceries.count) to buy")
                        .font(.subheadline.weight(.semibold))
                    ForEach(openGroceries.prefix(3)) { item in
                        Text(item.displayTitle)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    if openGroceries.count > 3 {
                        Text("\(openGroceries.count - 3) more")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var jackCard: some View {
        DashboardCard(title: "Jack", systemImage: "figure.and.child.holdinghands", hint: "Opens Jack") {
            navigation.tab = .jack
        } content: {
            jackContent
        }
    }

    @ViewBuilder
    private var jackContent: some View {
        if let summary = jack.summary {
            VStack(alignment: .leading, spacing: 8) {
                if let age = summary.ageText {
                    Text("\(summary.childName) · \(age)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                labeledRow("Last feed", value: feedLine(summary))
                labeledRow("Last diaper", value: diaperLine(summary))
                Text(jackTodayLine(summary))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let dashboard = jack.dashboard, dashboard.days.contains(where: { $0.feedCount > 0 }) {
                    Chart(dashboard.days) { day in
                        BarMark(
                            x: .value("Day", day.start, unit: .day),
                            y: .value("Feeds", day.feedCount)
                        )
                        .foregroundStyle(Color.accentColor)
                    }
                    .chartLegend(.hidden)
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day)) { _ in
                            AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                        }
                    }
                    .chartYAxis(.hidden)
                    .frame(height: 72)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    Text("Feeds over the last 7 days")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let message = jack.statusMessage, jack.statusIsError {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } else if jack.isSignedIn && (jack.isLoading || jack.isAuthenticating) {
            ProgressView()
                .frame(maxWidth: .infinity, alignment: .center)
        } else if jack.isSignedIn {
            cardMessage(jack.statusMessage ?? "Jack’s day isn’t available right now.")
        } else {
            cardMessage("Sign in on the Jack tab to see diapers and feeds. Logging stays in Huckleberry.")
        }
    }

    private var openTodos: [ReminderItem] {
        reminders.todos.filter { !$0.isCompleted }
    }

    private var openGroceries: [ReminderItem] {
        reminders.groceryItems.filter { !$0.isCompleted }
    }

    private var personBars: [PersonBar] {
        [
            PersonBar(name: "Ben", count: openTodos.filter { $0.assignee == .ben }.count),
            PersonBar(name: "Jordyn", count: openTodos.filter { $0.assignee == .jordyn }.count),
            PersonBar(name: "Unassigned", count: openTodos.filter { $0.assignee == nil }.count)
        ]
    }

    private var upcomingRows: [UpcomingRow] {
        var rows: [UpcomingRow] = []
        var shown = 0
        for group in upcomingGroups {
            var didMarkDay = false
            for event in group.events {
                guard shown < 6 else { return rows }
                rows.append(
                    UpcomingRow(
                        id: "\(group.day.timeIntervalSince1970)-\(event.id)",
                        dayTitle: didMarkDay ? nil : dayTitle(group.day),
                        event: event
                    )
                )
                didMarkDay = true
                shown += 1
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
        return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    private func feedLine(_ summary: JackSummary) -> String {
        guard let kind = summary.lastFeedText, let ago = summary.lastFeedAgo else {
            return "Nothing in the last week"
        }
        return "\(kind) · \(ago)"
    }

    private func diaperLine(_ summary: JackSummary) -> String {
        guard let kind = summary.lastDiaperText, let ago = summary.lastDiaperAgo else {
            return "Nothing in the last week"
        }
        return "\(kind) · \(ago)"
    }

    private func jackTodayLine(_ summary: JackSummary) -> String {
        let feeds = summary.feedCountToday == 1 ? "1 feed" : "\(summary.feedCountToday) feeds"
        let diapers = summary.diaperCountToday == 1 ? "1 diaper" : "\(summary.diaperCountToday) diapers"
        if let bottles = summary.bottleTotalText {
            return "Today · \(feeds) · \(bottles) by bottle · \(diapers)"
        }
        return "Today · \(feeds) · \(diapers)"
    }

    private func labeledRow(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
        }
    }

    private func cardMessage(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct PersonBar: Identifiable {
    var name: String
    var count: Int
    var id: String { name }
}

private struct UpcomingRow: Identifiable {
    var id: String
    var dayTitle: String?
    var event: CalendarEventItem
}

private struct DashboardCard<Content: View>: View {
    var title: String
    var systemImage: String
    var hint: String
    var action: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(title, systemImage: systemImage)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                content()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint(hint)
    }
}
