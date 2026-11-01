import SwiftUI

struct HomeView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(JackStore.self) private var jack
    @Environment(HubSettings.self) private var settings
    @Environment(HubNavigation.self) private var navigation
    @Environment(TaskNotificationScheduler.self) private var notifications
    @Environment(WeatherStore.self) private var weather
    @Environment(FamilyProfileStore.self) private var familyProfile

    @State private var quickAddText = ""
    @State private var quickAddKind: QuickAddKind = .grocery
    @State private var quickAddConfirmation: String?
    @FocusState private var quickAddFocused: Bool
    @State private var selectedWeekDay = Calendar.current.startOfDay(for: Date())

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header

                    weatherCard

                    if reminders.access == .granted && reminders.hasLoaded {
                        quickAddCard
                    }

                    if settings.householdPerson == nil {
                        identityCard
                    }

                    upNextCard

                    if !statTiles.isEmpty {
                        statRow
                    }

                    if let nextFeed = jack.summary?.nextFeed {
                        nextFeedCard(nextFeed)
                    }

                    if reminders.access == .granted && reminders.hasLoaded {
                        prioritiesCard
                    }

                    if !todayEvents.isEmpty {
                        timelineCard
                    }

                    if !weekEvents.isEmpty || !weekTasksDue.isEmpty {
                        weekOutlookCard
                    }
                }
                .padding(16)
                .hubReadableWidth()
            }
            .background(HubBackground())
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
            weather.start()
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(greeting)
                .font(.largeTitle.weight(.bold))
            Text(Date.now, format: .dateTime.weekday(.wide).month(.wide).day())
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

    @ViewBuilder
    private var weatherCard: some View {
        if let snapshot = weather.snapshot {
            HubSectionCard(icon: "cloud.sun.fill", title: "Weather", tint: .blue) {
                HStack(spacing: 14) {
                    Image(systemName: snapshot.symbolName)
                        .font(.largeTitle)
                        .symbolRenderingMode(.multicolor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snapshot.temperature)
                            .font(.title2.weight(.bold))
                        HStack(spacing: 6) {
                            Text("H:\(snapshot.high)")
                            Text("L:\(snapshot.low)")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Link(" Weather", destination: weatherAttributionURL)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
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
        HubSectionCard(icon: "plus.circle.fill", title: "Quick Add", tint: .green) {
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
                            .foregroundStyle(Color.green)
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
            .animation(.default, value: quickAddConfirmation)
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

    fileprivate enum UpNextItem {
        case event(CalendarEventItem)
        case task(ReminderItem)
    }

    private var upNextItem: UpNextItem? {
        if let event = nextEvent {
            return .event(event)
        }
        if let task = mostUrgentTask {
            return .task(task)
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
    }

    private var statTiles: [StatTileModel] {
        var tiles: [StatTileModel] = []
        if reminders.access == .granted && reminders.hasLoaded {
            tiles.append(
                StatTileModel(
                    id: "overdue",
                    systemImage: "exclamationmark.triangle.fill",
                    tint: reminders.overdueCount == 0 ? Color.secondary : Color.red,
                    value: "\(reminders.overdueCount)",
                    label: "Overdue"
                )
            )
            tiles.append(
                StatTileModel(
                    id: "dueToday",
                    systemImage: "calendar.badge.clock",
                    tint: Color.accentColor,
                    value: "\(dueTodayCount)",
                    label: "Due today"
                )
            )
            tiles.append(
                StatTileModel(
                    id: "groceries",
                    systemImage: "cart.fill",
                    tint: Color.green,
                    value: "\(openGroceries.count)",
                    label: "Groceries"
                )
            )
        }
        if let ago = jack.summary?.lastFeedAgo {
            tiles.append(
                StatTileModel(
                    id: "jack",
                    systemImage: "fork.knife",
                    tint: HubColor.jordyn,
                    value: ago,
                    label: "\(familyProfile.kidName) fed"
                )
            )
        }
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
        HubSectionCard(icon: "chart.bar.fill", title: "At a Glance", tint: .purple) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(statTiles) { tile in
                        StatTileView(tile: tile)
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    private struct StatTileView: View {
        var tile: StatTileModel

        var body: some View {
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
                Text(tile.label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(width: 108, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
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
    }

    private func nextFeedCard(_ estimate: JackNextFeedEstimate) -> some View {
        HubSectionCard(icon: "fork.knife", title: familyProfile.kidName, tint: HubColor.jordyn) {
            HStack(spacing: 12) {
                Text(estimate.displayText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
            }
        }
    }

    // MARK: - Today's priorities

    private var priorityTasks: [ReminderItem] {
        Array(openTodos.filter { $0.isOverdue || isDueToday($0) }.sortedForTodos().prefix(5))
    }

    private var prioritiesCard: some View {
        HubSectionCard(icon: "checklist", title: "Today's priorities", tint: .orange) {
            Button {
                navigation.tab = .todos
            } label: {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
        } content: {
            if priorityTasks.isEmpty {
                Text("Nothing due today 🎉")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 10) {
                    ForEach(priorityTasks) { item in
                        priorityRow(item)
                    }
                }
            }
        }
    }

    private func priorityRow(_ item: ReminderItem) -> some View {
        HStack(spacing: 12) {
            if let person = item.assignee {
                PersonMark(person: person, size: 32)
            } else {
                Circle()
                    .fill(Color.secondary.opacity(0.14))
                    .frame(width: 32, height: 32)
                    .overlay {
                        Image(systemName: "person.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayTitle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if let due = item.dueDescription {
                    Text(due)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(item.isOverdue ? Color.red : .secondary)
                }
            }
            Spacer(minLength: 8)
            CheckCircle(
                isOn: item.isCompleted,
                accessibilityLabel: "Mark \(item.displayTitle) done"
            ) {
                toggleTask(item)
            }
        }
    }

    private func toggleTask(_ item: ReminderItem) {
        Haptics.tap()
        Task {
            do { try await reminders.setCompleted(true, id: item.id) }
            catch { reminders.report(error) }
        }
    }

    // MARK: - Today timeline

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

    private var timelineCard: some View {
        HubSectionCard(icon: "calendar", title: "Today", tint: .indigo) {
            Button {
                navigation.tab = .schedule
            } label: {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(todayEvents.prefix(4)) { event in
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(event.personMarker(adults: familyProfile.profile?.adults ?? []) ?? event.tint)
                            .frame(width: 4, height: 22)
                        Text(shortTime(event))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 72, alignment: .leading)
                        Text(event.displayTitle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                if todayEvents.count > 4 {
                    Text("+\(todayEvents.count - 4) more")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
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
        HubSectionCard(icon: "calendar.badge.clock", title: "This week", tint: .teal) {
            Button {
                navigation.tab = .schedule
            } label: {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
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
                            withAnimation(.snappy) { selectedWeekDay = day }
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
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(event.personMarker(adults: familyProfile.profile?.adults ?? []) ?? event.tint)
                            .frame(width: 4, height: 18)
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
                            .foregroundStyle(Color.orange)
                            .frame(width: 20, alignment: .leading)
                        Text(item.displayTitle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }
                }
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
                Text(day, format: .dateTime.weekday(.narrow))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(isSelected ? .white : .secondary)
                Text(day, format: .dateTime.day())
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(isSelected ? .white : (isToday ? Color.accentColor : .primary))
                HStack(spacing: 3) {
                    if eventCount > 0 {
                        Circle()
                            .fill(isSelected ? Color.white : Color.teal)
                            .frame(width: 5, height: 5)
                    }
                    if taskCount > 0 {
                        Circle()
                            .fill(isSelected ? Color.white : Color.orange)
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
                    colors: gradientColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 28, style: .continuous)
            )
            .shadow(color: gradientColors[0].opacity(colorScheme == .dark ? 0.5 : 0.3), radius: 16, y: 8)
        }
        .buttonStyle(.plain)
    }

    private var kicker: String {
        switch item {
        case .event: return "Up next"
        case .task(let task): return task.isOverdue ? "Overdue" : "Due soon"
        }
    }

    private var systemImage: String {
        switch item {
        case .event: return "calendar"
        case .task: return "checklist"
        }
    }

    private var title: String {
        switch item {
        case .event(let event): return event.displayTitle
        case .task(let task): return task.displayTitle
        }
    }

    private var subtitle: String {
        switch item {
        case .event(let event):
            if event.isAllDay { return "All day" }
            return event.start.formatted(date: .omitted, time: .shortened)
        case .task(let task):
            return task.dueDescription ?? "No due date"
        }
    }

    private var gradientColors: [Color] {
        switch item {
        case .event:
            return [Color.accentColor, HubColor.jordyn]
        case .task(let task):
            return task.isOverdue ? [Color.red, Color.orange] : [Color.accentColor, Color.orange]
        }
    }
}

#Preview("Home") {
    HomeView()
        .hubPreview()
}
