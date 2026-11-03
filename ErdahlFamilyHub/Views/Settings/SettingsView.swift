import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(HubSettings.self) private var settings
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(FamilyStore.self) private var family
    @Environment(FamilyProfileStore.self) private var familyProfileStore
    @Environment(JackStore.self) private var jack
    @Environment(TaskNotificationScheduler.self) private var notifications
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(FamilyCloud.self) private var familyCloud
    @Environment(MilestonePhotoStore.self) private var milestonePhotos
    @Environment(JackGrowthStore.self) private var jackGrowth
    @Environment(JackVaccineStore.self) private var jackVaccines
    @Environment(JackHealthStore.self) private var jackHealth
    @Environment(JackTeethStore.self) private var jackTeeth
    @Environment(JackSolidsStore.self) private var jackSolids
    @Environment(JackNativeLogStore.self) private var jackNativeLog
    @Environment(JackMemoryStore.self) private var jackMemories
    @EnvironmentObject private var familySync: FamilySyncStore
    @Environment(\.dismiss) private var dismiss

    @State private var infoMessage: String?
    @State private var notificationAuthorization: UNAuthorizationStatus = .notDetermined
    @State private var showFamilyView = false
    @State private var showWiFiView = false
    @State private var showPaywall = false
    @State private var showManageSubscriptions = false
    @State private var versionTapCount = 0
    @State private var showDebugEntitlements = false
    @State private var showDeleteConfirmation = false
    @State private var isDeletingData = false

    var body: some View {
        Form {
            premiumSection
            appearanceSection
            remindersSection
            phoneSection
            notificationsSection
            calendarSection
            ourFamilySection
            invitePartnerSection
            familySection
            mentalLoadSection
            integrationsSection
            if settings.huckleberryImportEnabled {
                HuckleberryAccountSection()
            }
            wifiSection
            syncSection
            yourDataSection
            legalSection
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
        .confirmationDialog(
            "Delete all my data?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete Everything", role: .destructive) {
                Task { await deleteAllData() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes every log, measurement, milestone, memory, and photo BrightDoor has stored for your family from this phone and iCloud. If you’re sharing with a partner, their access to this family’s data ends too. This can’t be undone.")
        }
        .disabled(isDeletingData)
        .sheet(isPresented: $showFamilyView, onDismiss: { family.refresh() }) {
            FamilyView()
        }
        .sheet(isPresented: $showWiFiView) {
            WiFiView()
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView()
        }
        .manageSubscriptionsSheet(isPresented: $showManageSubscriptions)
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
            await familyProfileStore.fetch()
            notificationAuthorization = await notifications.authorizationStatus()
        }
    }

    private var premiumSection: some View {
        Section {
            if entitlements.isPremiumActive {
                LabeledContent("BrightDoor Premium", value: "Active")
                Button("Manage Subscription") {
                    showManageSubscriptions = true
                }
            } else {
                Button {
                    showPaywall = true
                } label: {
                    HStack(spacing: 12) {
                        SymbolBadge(systemName: "sparkles", tint: HubColor.ochre, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Upgrade to BrightDoor Premium")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("Looking ahead, recaps, the Tonight plan, and more")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                Button("Restore Purchases") {
                    Task { await entitlements.restorePurchases() }
                }
            }
        } header: {
            Text("Premium")
        }
    }

    private var appearanceSection: some View {
        Section {
            Picker("Appearance", selection: appearanceModeBinding) {
                ForEach(AppearanceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
        } header: {
            HStack {
                Text("Appearance")
                Spacer()
                InfoButton(
                    title: "Appearance",
                    message: "System follows the device appearance. Light and Dark stay fixed, even in daylight or at night. This stays on this phone."
                )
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
                Text("Reminders")
                Spacer()
                InfoButton(
                    title: "Lists",
                    message: "Until you pick a list, groceries, pantry, house to-dos, tasks, and milestones use their default names. The house name uses a curly apostrophe. A straight apostrophe still matches."
                )
            }
        }
    }

    private var phoneSection: some View {
        Section {
            Picker("Who am I", selection: identitySelection) {
                Text("Not set").tag(HouseholdPerson?.none)
                ForEach(familyProfileStore.profile?.adults ?? []) { adult in
                    Text(adult.name).tag(HouseholdPerson?.some(HouseholdPerson(adultID: adult.id)))
                }
            }
        } header: {
            Text("This phone")
        } footer: {
            Text("Used for notifications and for what’s overdue for you.")
        }
    }

    private var notificationsSection: some View {
        Section {
            Toggle("Due reminders", isOn: dueNotificationsBinding)
            Toggle("Daily digest", isOn: digestNotificationsBinding)
            if settings.digestNotificationsEnabled {
                DatePicker("Digest time", selection: digestTimeBinding, displayedComponents: .hourAndMinute)
            }
            Toggle("Weekly summary", isOn: weeklySummaryNotificationsBinding)
            notificationStatus
        } header: {
            HStack {
                Text("Notifications")
                Spacer()
                InfoButton(
                    title: "Notifications",
                    message: "A due time notifies at that time. A date without a time notifies at 9:00 AM. Items that already have an alarm are left alone. The digest lists your overdue and due-today items. Unassigned items with a due date can notify this phone too. The weekly summary notifies every Sunday at 6 PM with the week’s to-dos, your child’s feeding and sleep, and what’s due next week."
                )
            }
        }
    }

    @ViewBuilder
    private var notificationStatus: some View {
        switch notificationAuthorization {
        case .denied:
            Text("Notifications are off.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Open Settings", action: openSystemSettings)
        case .notDetermined:
            Text("Allow notifications for reminders.")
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
            HStack {
                Text("Calendar")
                Spacer()
                InfoButton(
                    title: "Calendars",
                    message: "Birthdays and holiday calendars start off. A calendar that shows up later turns on by itself. New events use the calendar below unless you pick another while editing."
                )
            }
        }
    }

    private var ourFamilySection: some View {
        let profile = familyProfileStore.profile ?? .empty
        return Section {
            NavigationLink {
                FamilyProfileEditView(profile: profile)
            } label: {
                LabeledContent(profile.familyName.isEmpty ? "Family" : profile.familyName) {
                    Text("\(profile.adults.count) adults · \(profile.kids.count) kids")
                }
            }
        } header: {
            Text("Our Family")
        } footer: {
            Text("Family name, adults, and kids, shared with this family.")
        }
    }

    private var invitePartnerSection: some View {
        Section {
            NavigationLink {
                InvitePartnerView()
            } label: {
                Label("Invite Partner", systemImage: "person.badge.plus")
            }
        } footer: {
            Text("A direct way to invite a partner if the one on the Family screen doesn't respond.")
        }
    }

    private var familySection: some View {
        Section {
            Button {
                showFamilyView = true
            } label: {
                Label("Open Family", systemImage: "person.2.fill")
            }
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
            Text("A group, or people you pick.")
        }
    }

    private var mentalLoadSection: some View {
        Section {
            if entitlements.isUnlocked(.mentalLoadView) {
                NavigationLink {
                    MentalLoadBalanceView()
                } label: {
                    Label("Mental-load balance", systemImage: "chart.bar.fill")
                }
                Toggle("Show on Home", isOn: mentalLoadHomeVisibleBinding)
            } else {
                Button {
                    showPaywall = true
                } label: {
                    Label("Mental-load balance", systemImage: "lock.fill")
                }
            }
        } header: {
            Text("Mental load")
        } footer: {
            Text("Who's noticed, planned, and finished tasks over the last week or month. Private to this phone unless you turn on Home.")
        }
    }

    private var integrationsSection: some View {
        Section {
            Toggle("Import from Huckleberry", isOn: huckleberryImportBinding)
        } header: {
            Text("Integrations")
        } footer: {
            Text("When on, feeds, sleep, and diapers logged in Huckleberry are merged into \(familyProfileStore.kidName)’s log here, alongside what BrightDoor logs natively. Off shows only what's logged in BrightDoor.")
        }
    }

    private var wifiSection: some View {
        Section {
            Button {
                showWiFiView = true
            } label: {
                Label("Open Wi-Fi", systemImage: "wifi")
            }
            Text("Passwords stay on this phone.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } header: {
            Text("Wi-Fi")
        }
    }

    private var syncSection: some View {
        Section {
            HStack {
                Text("How lists stay shared")
                Spacer()
                InfoButton(
                    title: "How lists stay shared",
                    message: "Groceries, pantry, to-dos, chores, and milestones are reminders. Pantry quantity, unit, and category are notes lines. Events are calendar items. Assignment is an Assigned: line in the notes. An aisle override is an Aisle: line. Who uses this phone, appearance, and Wi-Fi stay on this phone. Diapers and feeds are read from Huckleberry."
                )
            }
        } header: {
            Text("Sync")
        }
    }

    private var yourDataSection: some View {
        Section {
            if let exportJSONURL {
                ShareLink(item: exportJSONURL) {
                    Label("Export my data", systemImage: "square.and.arrow.up")
                }
            }
            if entitlements.isUnlocked(.pediatricianPDF) {
                if let pediatricianPDFURL {
                    ShareLink(item: pediatricianPDFURL) {
                        Label("Pediatrician PDF", systemImage: "doc.richtext")
                    }
                }
            } else {
                Button {
                    showPaywall = true
                } label: {
                    Label("Pediatrician PDF", systemImage: "lock.fill")
                }
            }
            Button(role: .destructive) {
                showDeleteConfirmation = true
            } label: {
                if isDeletingData {
                    Label("Deleting…", systemImage: "trash")
                } else {
                    Label("Delete all my data", systemImage: "trash")
                }
            }
        } header: {
            Text("Your data")
        } footer: {
            Text("Export is a JSON file with every log, measurement, milestone, memory, and photo BrightDoor has stored for your family — for the pediatrician PDF, growth, vaccines, and visits only.")
        }
    }

    private var legalSection: some View {
        Section {
            Link("Privacy Policy", destination: LegalLinks.privacyPolicyURL)
            Link("Terms of Service", destination: LegalLinks.termsOfServiceURL)
            Link("Contact Support", destination: LegalLinks.supportMailtoURL)
        } header: {
            Text("Legal & Support")
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("Version", value: versionText)
                .contentShape(Rectangle())
                .onTapGesture {
                    versionTapCount += 1
                    if versionTapCount >= 7 {
                        showDebugEntitlements = true
                        versionTapCount = 0
                    }
                }
            if showDebugEntitlements {
                Toggle("Preview free tier", isOn: debugForceFreeTierBinding)
            }
            Text("Groceries, pantry, to-dos, the calendar, family, Wi-Fi, kids, and Ask.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } header: {
            Text("About")
        }
    }

    private var debugForceFreeTierBinding: Binding<Bool> {
        Binding(
            get: { entitlements.debugForceFreeTier },
            set: { entitlements.debugForceFreeTier = $0 }
        )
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

    private var weeklySummaryNotificationsBinding: Binding<Bool> {
        Binding(
            get: { settings.weeklySummaryNotificationsEnabled },
            set: { newValue in
                settings.setWeeklySummaryNotificationsEnabled(newValue)
                Task {
                    if newValue {
                        _ = await notifications.requestAuthorization()
                    }
                    notificationAuthorization = await notifications.authorizationStatus()
                    await notifications.rescheduleWeeklySummary(reminders: reminders, schedule: schedule, jack: jack, settings: settings)
                }
            }
        )
    }

    private var mentalLoadHomeVisibleBinding: Binding<Bool> {
        Binding(
            get: { settings.mentalLoadHomeVisible },
            set: { settings.setMentalLoadHomeVisible($0) }
        )
    }

    private var huckleberryImportBinding: Binding<Bool> {
        Binding(
            get: { settings.huckleberryImportEnabled },
            set: { newValue in
                settings.setHuckleberryImportEnabled(newValue)
                Task { await jack.refreshIfSignedIn() }
            }
        )
    }

    private var appearanceModeBinding: Binding<AppearanceMode> {
        Binding(
            get: { settings.appearanceMode },
            set: { settings.setAppearanceMode($0) }
        )
    }

    private func refreshNotificationPreference(requestPermission: Bool) async {
        if requestPermission {
            _ = await notifications.requestAuthorization()
        }
        notificationAuthorization = await notifications.authorizationStatus()
        await notifications.reschedule(reminders: reminders, settings: settings)
    }

    /// Everything `DataExportService.buildPayload` needs, pulled from
    /// whichever stores already hold it in memory — no extra fetch, since
    /// `FamilySyncStore` keeps all of these current while Settings is open.
    private var exportPayload: DataExportPayload {
        DataExportService.buildPayload(
            familyProfile: familyProfileStore.profile,
            growthEntries: jackGrowth.entries,
            vaccineRecords: jackVaccines.records,
            milestones: MilestoneNote.entries(from: reminders.milestoneItems),
            medicineDoses: jackHealth.doses,
            temperatureReadings: jackHealth.temperatures,
            toothRecords: jackTeeth.records,
            solidFoods: jackSolids.foods,
            nativeLogs: jackNativeLog.entries,
            memories: jackMemories.entries
        )
    }

    private var exportJSONURL: URL? {
        DataExportService.writeJSONExport(exportPayload)
    }

    /// Unlike `exportPayload` (every record the family has, for the full
    /// JSON backup), this is just the selected kid's — a pediatrician visit
    /// summary for one kid shouldn't include another kid's growth,
    /// vaccines, or doctor visits.
    private var pediatricianPDFURL: URL? {
        guard let kidID = familyProfileStore.selectedKid?.id else { return nil }
        let visits = MilestoneNote.entries(
            from: reminders.milestoneItems,
            forKidID: kidID,
            firstKidID: familyProfileStore.profile?.kids.first?.id
        ).filter { $0.kind == .doctor }
        return DataExportService.writePDFSummary(
            kidName: familyProfileStore.kidName,
            kidBirthday: familyProfileStore.kidBirthday,
            growthEntries: jackGrowth.entries(forKidID: kidID).sorted { $0.date < $1.date },
            vaccineDoses: DataExportService.exportedVaccineDoses(from: jackVaccines.records(forKidID: kidID)),
            visits: visits
        )
    }

    /// Deletes the CloudKit side (the owner's zone and share, or just this
    /// device's participant state), then every local cache and this
    /// device's UserDefaults, then resets each store's in-memory state so
    /// the rest of Settings reflects the wipe without needing a relaunch.
    private func deleteAllData() async {
        isDeletingData = true
        await familyCloud.deleteFamilyData()
        familySync.deleteAllLocalData()
        milestonePhotos.deleteAllLocalData()
        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
        }
        settings.resetAllToDefaults()
        entitlements.debugForceFreeTier = false
        isDeletingData = false
        infoMessage = "All your BrightDoor data has been deleted from this phone and iCloud."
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

#Preview("Settings") {
    NavigationStack {
        SettingsView()
    }
    .hubPreview()
}
