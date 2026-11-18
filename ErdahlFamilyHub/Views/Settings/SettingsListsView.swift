import SwiftUI

/// Settings > Lists: the optional, off-by-default one-way mirror of
/// Groceries, Pantry, House to-dos, Tasks, and Milestones out into Apple
/// Reminders, plus which calendars the schedule uses.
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

    /// Groceries, Pantry, House to-dos, Tasks, and Milestones already live
    /// in the app's own shared storage (see `HouseholdListStore`) — this
    /// section is only the optional, off-by-default, one-way mirror of
    /// those lists out into Apple Reminders, not where they're stored.
    private var remindersSection: some View {
        Section {
            Toggle("Sync with Apple Reminders", isOn: remindersSyncBinding)
            if settings.remindersSyncEnabled {
                if reminders.access == .granted {
                    mirrorPicker(title: "Groceries and household goods", bucket: .groceries, expectedName: settings.groceriesListName)
                    mirrorPicker(title: "Pantry", bucket: .pantry, expectedName: settings.pantryListName)
                    mirrorPicker(title: "House to-dos", bucket: .house, expectedName: settings.houseListName)
                    mirrorPicker(title: "Tasks", bucket: .tasks, expectedName: settings.tasksListName)
                    mirrorPicker(title: "Milestones", bucket: .milestones, expectedName: settings.milestonesListName)
                    ForEach(reminders.customLists) { list in
                        customListMirrorPicker(list)
                    }
                } else {
                    Button(reminders.access == .notDetermined ? "Allow Reminders Access" : "Open Settings") {
                        if reminders.access == .notDetermined {
                            Task {
                                _ = await reminders.requestRemindersSyncAccess()
                                await reminders.refresh()
                            }
                        } else {
                            openSystemSettings()
                        }
                    }
                }
            }
        } header: {
            HStack {
                SageSectionHeader("Apple Reminders")
                Spacer()
                InfoButton(
                    title: "Apple Reminders sync",
                    message: "Off by default. BrightDoor already keeps groceries, pantry, house to-dos, tasks, milestones, and any lists you've made yourself in its own shared storage either way — turning this on only pushes changes one-way into whichever existing Reminders list you pick for each one, so you can also see them in the Reminders app. Turning it off, or clearing a list below, stops pushing changes without touching anything already in Reminders."
                )
            }
        }
    }

    private var remindersSyncBinding: Binding<Bool> {
        Binding(
            get: { settings.remindersSyncEnabled },
            set: { newValue in
                settings.setRemindersSyncEnabled(newValue)
                if newValue {
                    Task {
                        _ = await reminders.requestRemindersSyncAccess()
                        await reminders.refresh()
                    }
                }
            }
        )
    }

    private func mirrorPicker(title: String, bucket: ReminderBucket, expectedName: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker(title, selection: mirrorBinding(for: bucket)) {
                Text("Off").tag("")
                ForEach(reminders.mirrorableLists) { list in
                    Text(mirrorListLabel(list)).tag(list.id)
                }
            }
            if settings.mirrorListID(for: bucket) == nil {
                Button("Create “\(expectedName)”") {
                    provisionMirror(expectedName, bucket: bucket)
                }
                .font(.footnote.weight(.semibold))
            }
        }
    }

    private func mirrorBinding(for bucket: ReminderBucket) -> Binding<String> {
        Binding(
            get: { settings.mirrorListID(for: bucket) ?? "" },
            set: { newValue in
                settings.setMirrorListID(newValue.isEmpty ? nil : newValue, for: bucket)
                Task { await reminders.refresh() }
            }
        )
    }

    private func mirrorListLabel(_ list: ReminderListInfo) -> String {
        let duplicate = reminders.mirrorableLists.filter { $0.title == list.title }.count > 1
        return duplicate ? "\(list.title) · \(list.source)" : list.title
    }

    private func provisionMirror(_ name: String, bucket: ReminderBucket) {
        do {
            let result = try reminders.provisionList(named: name)
            settings.setMirrorListID(result.id, for: bucket)
            infoMessage = result.info
            Task { await reminders.refresh() }
        } catch {
            reminders.report(error)
        }
    }

    /// Same Off / existing-Reminders-list / "Create <Name>" picker as the
    /// five built-in buckets, for one of the family's own lists — keyed
    /// by `HouseholdListDefinition.id` (`HubSettings.customMirrorListIDs`)
    /// rather than a `ReminderBucket`.
    private func customListMirrorPicker(_ list: HouseholdListDefinition) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker(list.name, selection: customListMirrorBinding(for: list.id)) {
                Text("Off").tag("")
                ForEach(reminders.mirrorableLists) { remindersList in
                    Text(mirrorListLabel(remindersList)).tag(remindersList.id)
                }
            }
            if settings.customMirrorListID(for: list.id) == nil {
                Button("Create “\(list.name)”") {
                    provisionCustomListMirror(list)
                }
                .font(.footnote.weight(.semibold))
            }
        }
    }

    private func customListMirrorBinding(for listID: String) -> Binding<String> {
        Binding(
            get: { settings.customMirrorListID(for: listID) ?? "" },
            set: { newValue in
                settings.setCustomMirrorListID(newValue.isEmpty ? nil : newValue, for: listID)
                Task { await reminders.refresh() }
            }
        )
    }

    private func provisionCustomListMirror(_ list: HouseholdListDefinition) {
        do {
            let result = try reminders.provisionList(named: list.name)
            settings.setCustomMirrorListID(result.id, for: list.id)
            infoMessage = result.info
            Task { await reminders.refresh() }
        } catch {
            reminders.report(error)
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
}

#Preview("Settings Lists") {
    NavigationStack {
        SettingsListsView()
    }
    .hubPreview()
}
