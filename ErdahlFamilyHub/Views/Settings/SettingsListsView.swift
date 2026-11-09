import SwiftUI

/// Settings > Lists: which Reminders lists back Groceries, Pantry, House
/// to-dos, Tasks, and Milestones, and which calendars the schedule uses.
struct SettingsListsView: View {
    @Environment(HubSettings.self) private var settings
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule

    @State private var infoMessage: String?

    var body: some View {
        Form {
            remindersSection
            calendarSection
        }
        .navigationTitle("Lists")
        .navigationBarTitleDisplayMode(.inline)
        .hubCanvas()
        .infoAlert($infoMessage)
        .task {
            if reminders.access == .granted {
                await reminders.refresh()
            }
            if schedule.access == .granted {
                schedule.reloadAnchor()
            }
        }
    }

    private var remindersSection: some View {
        Section {
            if reminders.access == .granted {
                listPicker(
                    title: "Groceries",
                    expectedName: settings.groceriesListName,
                    selection: listBinding(
                        id: settings.groceriesListID,
                        resolved: reminders.resolvedGroceries,
                        assign: { settings.setGroceriesList(id: $0, name: $1) }
                    ),
                    resolved: reminders.resolvedGroceries
                )
                listPicker(
                    title: "Pantry",
                    expectedName: settings.pantryListName,
                    selection: listBinding(
                        id: settings.pantryListID,
                        resolved: reminders.resolvedPantry,
                        assign: { settings.setPantryList(id: $0, name: $1) }
                    ),
                    resolved: reminders.resolvedPantry
                )
                listPicker(
                    title: "House to-dos",
                    expectedName: settings.houseListName,
                    selection: listBinding(
                        id: settings.houseListID,
                        resolved: reminders.resolvedHouse,
                        assign: { settings.setHouseList(id: $0, name: $1) }
                    ),
                    resolved: reminders.resolvedHouse
                )
                listPicker(
                    title: "Tasks",
                    expectedName: settings.tasksListName,
                    selection: listBinding(
                        id: settings.tasksListID,
                        resolved: reminders.resolvedTasks,
                        assign: { settings.setTasksList(id: $0, name: $1) }
                    ),
                    resolved: reminders.resolvedTasks
                )
                listPicker(
                    title: "Milestones",
                    expectedName: settings.milestonesListName,
                    selection: listBinding(
                        id: settings.milestonesListID,
                        resolved: reminders.resolvedMilestones,
                        assign: { settings.setMilestonesList(id: $0, name: $1) }
                    ),
                    resolved: reminders.resolvedMilestones
                )
                Button("Reset list names") {
                    settings.resetListMappings()
                    Task { await reminders.refresh() }
                }
            } else {
                Button(reminders.access == .notDetermined ? "Allow Reminders Access" : "Open Settings") {
                    if reminders.access == .notDetermined {
                        Task { await reminders.prepare() }
                    } else {
                        openSystemSettings()
                    }
                }
            }
        } header: {
            HStack {
                SageSectionHeader("Reminders")
                Spacer()
                InfoButton(
                    title: "Lists",
                    message: "Until you pick a list, groceries, pantry, house to-dos, tasks, and milestones use their default names. The house name uses a curly apostrophe. A straight apostrophe still matches."
                )
            }
        }
    }

    private var calendarSection: some View {
        Section {
            if schedule.access == .granted {
                NavigationLink {
                    CalendarSelectionView()
                } label: {
                    LabeledContent("On the schedule", value: schedule.scheduleCalendarSummary)
                }
                Picker("New events", selection: calendarSelection) {
                    Text("Calendar default").tag("")
                    ForEach(schedule.writableCalendars) { calendar in
                        Text("\(calendar.title) · \(calendar.source)").tag(calendar.id)
                    }
                }
            } else {
                Button(schedule.access == .notDetermined ? "Allow Calendar Access" : "Open Settings") {
                    if schedule.access == .notDetermined {
                        Task { await schedule.prepare() }
                    } else {
                        openSystemSettings()
                    }
                }
            }
        } header: {
            HStack {
                SageSectionHeader("Calendar")
                Spacer()
                InfoButton(
                    title: "Calendars",
                    message: "Birthdays and holiday calendars start off. A calendar that shows up later turns on by itself. New events use the calendar below unless you pick another while editing."
                )
            }
        }
    }

    private func listPicker(
        title: String,
        expectedName: String,
        selection: Binding<String>,
        resolved: ReminderListInfo?
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker(title, selection: selection) {
                if selection.wrappedValue.isEmpty {
                    Text("Choose a list").tag("")
                }
                ForEach(reminders.lists) { list in
                    Text(listLabel(list)).tag(list.id)
                }
            }
            if let resolved {
                Text("Using \(resolved.title) · \(resolved.source)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if !resolved.allowsModifications {
                    Text("This list is read-only.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else if reminders.hasLoaded {
                Text("No list matches “\(expectedName)” yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Create “\(expectedName)”") {
                    provision(expectedName) { id, name in
                        switch title {
                        case "Groceries":
                            settings.setGroceriesList(id: id, name: name)
                        case "House to-dos":
                            settings.setHouseList(id: id, name: name)
                        case "Milestones":
                            settings.setMilestonesList(id: id, name: name)
                        case "Pantry":
                            settings.setPantryList(id: id, name: name)
                        default:
                            settings.setTasksList(id: id, name: name)
                        }
                    }
                }
                .font(.footnote.weight(.semibold))
            }
        }
    }

    private func listLabel(_ list: ReminderListInfo) -> String {
        let duplicate = reminders.lists.filter { $0.title == list.title }.count > 1
        let base = duplicate ? "\(list.title) · \(list.source)" : list.title
        return list.allowsModifications ? base : "\(base) (Read-only)"
    }

    private func listBinding(
        id: String?,
        resolved: ReminderListInfo?,
        assign: @escaping (String, String) -> Void
    ) -> Binding<String> {
        Binding(
            get: {
                if let id, reminders.lists.contains(where: { $0.id == id }) {
                    return id
                }
                return resolved?.id ?? ""
            },
            set: { newValue in
                guard let list = reminders.lists.first(where: { $0.id == newValue }) else { return }
                assign(list.id, list.title)
                Task { await reminders.refresh() }
            }
        )
    }

    private var calendarSelection: Binding<String> {
        Binding(
            get: {
                guard let id = settings.defaultCalendarID,
                      schedule.writableCalendars.contains(where: { $0.id == id }) else { return "" }
                return id
            },
            set: { newValue in
                settings.setDefaultCalendar(id: newValue.isEmpty ? nil : newValue)
            }
        )
    }

    private func provision(_ name: String, assign: (String, String) -> Void) {
        do {
            let result = try reminders.provisionList(named: name)
            assign(result.id, result.name)
            infoMessage = result.info
            Task { await reminders.refresh() }
        } catch {
            reminders.report(error)
        }
    }
}

#Preview("Settings Lists") {
    NavigationStack {
        SettingsListsView()
    }
    .hubPreview()
}
