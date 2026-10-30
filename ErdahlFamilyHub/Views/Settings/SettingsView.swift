import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(HubSettings.self) private var settings
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(FamilyStore.self) private var family
    @Environment(TaskNotificationScheduler.self) private var notifications
    @Environment(\.dismiss) private var dismiss

    @State private var infoMessage: String?
    @State private var notificationAuthorization: UNAuthorizationStatus = .notDetermined

    var body: some View {
        Form {
            appearanceSection
            remindersSection
            phoneSection
            notificationsSection
            calendarSection
            familySection
            HuckleberryAccountSection()
            wifiSection
            syncSection
            aboutSection
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .hubCanvas()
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
            notificationAuthorization = await notifications.authorizationStatus()
        }
    }

    private var appearanceSection: some View {
        Section {
            Toggle("Night mode", isOn: nightModeBinding)
        } header: {
            Text("Appearance")
        } footer: {
            Text("Night mode keeps the dim, warm dark colors on, even when the iPhone is set to light. It’s for the middle of the night. Off follows the iPhone’s appearance. This choice stays on this phone.")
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
                listPicker(
                    title: "Jack Milestones",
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
            Text("Reminders")
        } footer: {
            Text("Until you pick a list, groceries look for “\(ListDefaults.groceries)”, house to-dos look for “\(ListDefaults.house)”, tasks look for “\(ListDefaults.tasks)”, and Jack’s milestones look for “\(ListDefaults.milestones)”. The house name uses a curly apostrophe (’). A straight apostrophe still matches. Names that differ can be chosen here.")
        }
    }

    private var phoneSection: some View {
        Section {
            Picker("Who am I", selection: identitySelection) {
                Text("Not set").tag(HouseholdPerson?.none)
                Text("Ben").tag(HouseholdPerson?.some(.ben))
                Text("Jordyn").tag(HouseholdPerson?.some(.jordyn))
            }
        } header: {
            Text("This phone")
        } footer: {
            Text("Mine uses this choice. It is saved on this iPhone only, so Ben’s phone and Jordyn’s phone can each say who they are.")
        }
    }

    private var notificationsSection: some View {
        Section {
            Toggle("Due reminders", isOn: dueNotificationsBinding)
            Toggle("Daily digest", isOn: digestNotificationsBinding)
            if settings.digestNotificationsEnabled {
                DatePicker("Digest time", selection: digestTimeBinding, displayedComponents: .hourAndMinute)
            }
            notificationStatus
        } header: {
            Text("Notifications")
        } footer: {
            Text("Due reminders fire on this iPhone. A time fires at that time. A date without a time fires at 9:00 AM that day. If the Reminders app already has an alarm, this app doesn’t add another. Unassigned reminders with a due date notify this phone too. The digest is \(digestClockLabel) Central and lists overdue and due-today tasks assigned to you. iOS background refresh is best-effort, so that list updates when you open the app, when you come back to it, and when iOS runs a refresh.")
        }
    }

    @ViewBuilder
    private var notificationStatus: some View {
        switch notificationAuthorization {
        case .denied:
            Text("Notifications are off for Erdahl Family Hub in iOS Settings.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Open Settings", action: openSystemSettings)
        case .notDetermined:
            Text("You’ll be asked to allow notifications when you choose who uses this phone, or when you turn a reminder on.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .authorized, .provisional, .ephemeral:
            EmptyView()
        @unknown default:
            EmptyView()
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
            Text("Groceries, to-dos, chores, milestones, and events are written into Reminders and Calendar. When those lists and calendars are shared through iCloud, your wife sees the same changes in Reminders, Calendar, and this app on her phone.")
            Text("Assigning a to-do writes a line such as “Assigned: Ben” into the reminder notes. A grocery aisle override is a line such as “Aisle: Produce”. Both sync with the shared list. The title is left as it is.")
            Text("Repeating chores live on the house list. Jack’s milestones live on \(ListDefaults.milestones). A doctor visit is also a calendar event with an alert the day before.")
            Text("Who uses this phone, night mode, the aisle grouping switch, notification times, the family selection, care-team marks, and Wi-Fi passwords stay on this iPhone.")
            Text("Jack’s diapers and feeds are read from Huckleberry. The Hub does not log a change, and the Huckleberry sign-in stays in this iPhone’s Keychain. Siri’s “when did Jack last eat” uses the last summary this phone loaded.")
        } header: {
            Text("How syncing works")
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("Version", value: versionText)
            Text("Erdahl Family Hub keeps groceries, to-dos, the calendar, family contacts, the home Wi-Fi password, and a read-only look at Jack’s Huckleberry day in one place. Home is a summary of those.")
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
                        case "Jack Milestones":
                            settings.setMilestonesList(id: id, name: name)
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

    private var identitySelection: Binding<HouseholdPerson?> {
        Binding(
            get: { settings.householdPerson },
            set: { newValue in
                Task {
                    await notifications.choosePerson(newValue, settings: settings, reminders: reminders)
                    notificationAuthorization = await notifications.authorizationStatus()
                }
            }
        )
    }

    private var dueNotificationsBinding: Binding<Bool> {
        Binding(
            get: { settings.dueNotificationsEnabled },
            set: { newValue in
                settings.setDueNotificationsEnabled(newValue)
                Task { await refreshNotificationPreference(requestPermission: newValue) }
            }
        )
    }

    private var digestNotificationsBinding: Binding<Bool> {
        Binding(
            get: { settings.digestNotificationsEnabled },
            set: { newValue in
                settings.setDigestNotificationsEnabled(newValue)
                Task { await refreshNotificationPreference(requestPermission: newValue) }
            }
        )
    }

    private var digestTimeBinding: Binding<Date> {
        Binding(
            get: {
                var parts = DateComponents()
                parts.hour = settings.digestHour
                parts.minute = settings.digestMinute
                return Calendar.current.date(from: parts) ?? Date()
            },
            set: { newValue in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                settings.setDigestTime(hour: parts.hour ?? 18, minute: parts.minute ?? 0)
                Task { await notifications.reschedule(reminders: reminders, settings: settings) }
            }
        )
    }

    private var nightModeBinding: Binding<Bool> {
        Binding(
            get: { settings.nightMode },
            set: { settings.setNightMode($0) }
        )
    }

    private var digestClockLabel: String {
        var parts = DateComponents()
        parts.hour = settings.digestHour
        parts.minute = settings.digestMinute
        let date = Calendar.current.date(from: parts) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    private func refreshNotificationPreference(requestPermission: Bool) async {
        if requestPermission {
            _ = await notifications.requestAuthorization()
        }
        notificationAuthorization = await notifications.authorizationStatus()
        await notifications.reschedule(reminders: reminders, settings: settings)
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
