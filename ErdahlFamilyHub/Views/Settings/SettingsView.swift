import SwiftUI

struct SettingsView: View {
    @Environment(HubSettings.self) private var settings
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(FamilyStore.self) private var family
    @Environment(\.dismiss) private var dismiss

    @State private var infoMessage: String?

    var body: some View {
        Form {
            remindersSection
            calendarSection
            familySection
            HuckleberryAccountSection()
            wifiSection
            syncSection
            aboutSection
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .infoAlert($infoMessage)
        .task {
            if reminders.access == .granted {
                await reminders.refresh()
            }
            if schedule.access == .granted {
                schedule.reloadAnchor()
            }
            if family.access == .granted {
                family.refresh()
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
            Text("Reminders")
        } footer: {
            Text("Until you pick a list, groceries look for “\(ListDefaults.groceries)”, house to-dos look for “\(ListDefaults.house)”, and tasks look for “\(ListDefaults.tasks)”. The house name uses a curly apostrophe (’). A straight apostrophe still matches. Names that differ can be chosen here.")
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
            Text("Calendar")
        } footer: {
            Text("The schedule shows events from the calendars you turn on. Birthdays, and read-only calendars with “holiday” in the name, stay off until you turn them on. A calendar shared with you, or one from an account you add later, turns on by itself. New events use the calendar below unless you pick a different one while editing.")
        }
    }

    private var familySection: some View {
        Section {
            if family.access == .granted {
                Picker("Show", selection: familySourceSelection) {
                    ForEach(FamilySource.allCases) { source in
                        Text(source.title).tag(source)
                    }
                }
                if settings.familySource == .group {
                    Picker("Group", selection: groupSelection) {
                        Text("Choose a group").tag("")
                        ForEach(family.groups) { group in
                            Text(group.name).tag(group.id)
                        }
                    }
                } else {
                    NavigationLink {
                        ContactDirectoryList(mode: .familyMembers)
                    } label: {
                        LabeledContent("People", value: "\(settings.familyContactIDs.count) selected")
                    }
                }
                NavigationLink {
                    ContactDirectoryList(mode: .careTeam)
                } label: {
                    LabeledContent("Doctors & pediatricians", value: "\(settings.careRoles.count)")
                }
            } else {
                Button(family.access == .notDetermined ? "Allow Contacts Access" : "Open Settings") {
                    if family.access == .notDetermined {
                        Task { await family.prepare() }
                    } else {
                        openSystemSettings()
                    }
                }
            }
        } header: {
            Text("Family")
        } footer: {
            Text("Choose a Contacts group or a hand-picked set of people. Doctors and your pediatrician can be pinned even if they aren’t in that set. Contacts stay on this iPhone.")
        }
    }

    private var wifiSection: some View {
        Section {
            Text("Add networks on the Wi-Fi tab. Each password is stored in the Keychain and can be shown, copied, or shared from there.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } header: {
            Text("Wi-Fi")
        }
    }

    private var syncSection: some View {
        Section {
            Text("Groceries, to-dos, and events are written into Reminders and Calendar. When those lists and calendars are shared through iCloud, your wife sees the same changes in Reminders, Calendar, and this app on her phone.")
            Text("The family selection, care-team marks, and Wi-Fi passwords stay on this iPhone. She chooses her own contacts, and you can share a Wi-Fi password from the Wi-Fi tab.")
            Text("Jack’s diapers and feeds are read from Huckleberry. The Hub does not log a change, and the Huckleberry sign-in stays in this iPhone’s Keychain.")
        } header: {
            Text("How syncing works")
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("Version", value: versionText)
            Text("Erdahl Family Hub keeps groceries, to-dos, the calendar, family contacts, the home Wi-Fi password, and a read-only look at Jack’s Huckleberry day in one place.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } header: {
            Text("About")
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

    private var familySourceSelection: Binding<FamilySource> {
        Binding(
            get: { settings.familySource },
            set: { newValue in
                settings.setFamilySource(newValue)
                family.refresh()
            }
        )
    }

    private var groupSelection: Binding<String> {
        Binding(
            get: {
                guard let id = settings.familyGroupID,
                      family.groups.contains(where: { $0.id == id }) else { return "" }
                return id
            },
            set: { newValue in
                settings.setFamilyGroup(id: newValue.isEmpty ? nil : newValue)
                family.refresh()
            }
        )
    }

    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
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
