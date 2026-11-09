import SwiftUI

/// Settings > Family: the family profile (name, parents, kids, and which
/// kid is shown everywhere), this phone's identity, and the contacts-based
/// family circle and care team used by the Family tab.
struct SettingsFamilyView: View {
    @Environment(HubSettings.self) private var settings
    @Environment(FamilyStore.self) private var family
    @Environment(FamilyProfileStore.self) private var familyProfileStore
    @Environment(ReminderStore.self) private var reminders
    @Environment(TaskNotificationScheduler.self) private var notifications

    @State private var showFamilyView = false

    var body: some View {
        Form {
            ourFamilySection
            phoneSection
            familyCircleSection
        }
        .navigationTitle("Family")
        .navigationBarTitleDisplayMode(.inline)
        .hubCanvas()
        .sheet(isPresented: $showFamilyView, onDismiss: { family.refresh() }) {
            FamilyView()
        }
        .task {
            if family.access == .granted {
                family.refresh()
            }
            await familyProfileStore.fetch()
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
            SageSectionHeader("Our Family")
        } footer: {
            Text("Family name, adults, and kids, shared with this family. Add, edit, or remove kids here, and choose which one Home and the Kids tab show.")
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
            SageSectionHeader("This Phone")
        } footer: {
            Text("Used for notifications and for what’s overdue for you.")
        }
    }

    private var familyCircleSection: some View {
        Section {
            Button {
                showFamilyView = true
            } label: {
                SageLabel("Open Family", systemImage: "person.2.fill", tint: HubColor.plum)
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
            SageSectionHeader("Family Circle")
        } footer: {
            Text("A group, or people you pick, for the Family tab.")
        }
    }

    private var identitySelection: Binding<HouseholdPerson?> {
        Binding(
            get: { settings.householdPerson },
            set: { newValue in
                Task {
                    await notifications.choosePerson(newValue, settings: settings, reminders: reminders)
                }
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
}

#Preview("Settings Family") {
    NavigationStack {
        SettingsFamilyView()
    }
    .hubPreview()
}
