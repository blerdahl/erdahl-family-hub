import SwiftUI

private enum PhoneKind {
    case call
    case text

    var title: String {
        switch self {
        case .call: "Call"
        case .text: "Text"
        }
    }
}

struct FamilyView: View {
    @Environment(FamilyStore.self) private var family
    @Environment(HubSettings.self) private var settings

    @State private var search = ""
    @State private var showCarePicker = false
    @State private var showSettings = false
    @State private var dialogPhones: [LabeledPhone] = []
    @State private var dialogKind: PhoneKind = .call
    @State private var showNumberDialog = false
    @State private var unavailableMessage: String?

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Family")
                .navigationBarTitleDisplayMode(.large)
                .searchable(text: $search, prompt: "Search family")
                .refreshable { family.refresh() }
                .hubSettings()
                .navigationDestination(for: FamilyContact.self) { contact in
                    ContactDetailView(contact: contact)
                }
                .sheet(isPresented: $showCarePicker, onDismiss: { family.refresh() }) {
                    NavigationStack {
                        ContactDirectoryList(mode: .careTeam, showsDoneButton: true)
                    }
                }
                .sheet(isPresented: $showSettings, onDismiss: { family.refresh() }) {
                    NavigationStack {
                        SettingsView()
                    }
                    .presentationDragIndicator(.visible)
                }
                .confirmationDialog(dialogKind.title, isPresented: $showNumberDialog, titleVisibility: .visible) {
                    ForEach(dialogPhones) { phone in
                        Button("\(phone.label) · \(phone.number)") {
                            perform(dialogKind, number: phone.number)
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                }
                .alert("Can’t reach them", isPresented: unavailablePresented) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(unavailableMessage ?? "")
                }
        }
        .onAppear {
            Task { await family.prepare() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch family.access {
        case .notDetermined:
            LoadingState(title: "Waiting for Contacts access")
                .overlay(alignment: .bottom) {
                    Button("Allow Contacts Access") {
                        Task { await family.prepare() }
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.bottom, 32)
                }
        case .granted:
            if !family.hasLoaded {
                LoadingState(title: "Loading contacts")
            } else {
                familyList
            }
        case .denied, .writeOnly:
            AccessPrompt(
                title: "Contacts Access Is Off",
                systemImage: "person.2",
                message: "Turn on Contacts access to call and text the people you choose. Contacts stay on this iPhone.",
                access: family.access,
                request: { Task { await family.prepare() } }
            )
        case .restricted:
            AccessPrompt(
                title: "Contacts Are Restricted",
                systemImage: "person.2",
                message: "This iPhone’s restrictions are blocking Contacts.",
                access: family.access,
                request: {}
            )
        }
    }

    private var familyList: some View {
        List {
            if query.isEmpty && doctors.isEmpty && pediatricians.isEmpty {
                Section {
                    Button {
                        showCarePicker = true
                    } label: {
                        Label("Add a doctor or pediatrician", systemImage: "stethoscope")
                    }
                } footer: {
                    Text("Pinned here so you can call them without searching the whole address book.")
                }
            } else {
                careSection(.doctor, contacts: doctors)
                careSection(.pediatrician, contacts: pediatricians)
                if query.isEmpty {
                    Section {
                        Button {
                            showCarePicker = true
                        } label: {
                            Label("Add to care team", systemImage: "plus")
                        }
                    }
                }
            }

            Section {
                if family.isGroupMissing {
                    Text("The selected contact group is no longer on this iPhone. Choose another one in Settings.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else if visibleFamily.isEmpty {
                    if query.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(emptyFamilyMessage)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button("Choose Family") { showSettings = true }
                                .font(.subheadline.weight(.semibold))
                        }
                        .padding(.vertical, 4)
                    } else {
                        Text("No matches")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(visibleFamily) { contact in
                        contactRow(contact, includeRole: true)
                    }
                }
            } header: {
                Text(familyHeader)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .hubCanvas()
    }

    @ViewBuilder
    private func careSection(_ role: CareRole, contacts: [FamilyContact]) -> some View {
        if !contacts.isEmpty {
            Section(contacts.count == 1 ? role.title : role.pluralTitle) {
                ForEach(contacts) { contact in
                    contactRow(contact, includeRole: false)
                        .swipeActions {
                            Button(role: .destructive) {
                                settings.setCareRole(nil, for: contact.id)
                                family.refresh()
                            } label: {
                                Label("Remove", systemImage: "person.badge.minus")
                            }
                        }
                }
            }
        }
    }

    private func contactRow(_ contact: FamilyContact, includeRole: Bool) -> some View {
        HStack(spacing: 12) {
            NavigationLink(value: contact) {
                HStack(spacing: 12) {
                    Avatar(contact: contact)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(contact.displayName)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                        if let subtitle = subtitle(for: contact, includeRole: includeRole) {
                            Text(subtitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 4)
                }
            }
            actionButton(systemName: "phone.fill", color: .green, label: "Call \(contact.displayName)") {
                start(.call, contact: contact)
            }
            actionButton(systemName: "message.fill", color: .blue, label: "Text \(contact.displayName)") {
                start(.text, contact: contact)
            }
        }
    }

    private func actionButton(systemName: String, color: Color, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.body.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 36, height: 36)
                .background(color.opacity(0.14), in: Circle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }

    private func subtitle(for contact: FamilyContact, includeRole: Bool) -> String? {
        var parts: [String] = []
        if includeRole, let role = settings.role(for: contact.id) {
            parts.append(role.title)
        }
        if let organization = contact.organization.nilIfBlank, organization != contact.displayName {
            parts.append(organization)
        }
        if let phone = contact.primaryPhone {
            parts.append(phone.number)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var query: String {
        search.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var doctors: [FamilyContact] {
        family.doctors(role: .doctor).filter(matches)
    }

    private var pediatricians: [FamilyContact] {
        family.doctors(role: .pediatrician).filter(matches)
    }

    private var visibleFamily: [FamilyContact] {
        family.familyMembers.filter(matches)
    }

    private func matches(_ contact: FamilyContact) -> Bool {
        guard !query.isEmpty else { return true }
        return contact.displayName.localizedStandardContains(query)
            || contact.organization.localizedStandardContains(query)
            || contact.phoneNumbers.contains { $0.number.localizedStandardContains(query) }
    }

    private var familyHeader: String {
        switch settings.familySource {
        case .group:
            family.selectedGroupName ?? "Family"
        case .people:
            "Family"
        }
    }

    private var emptyFamilyMessage: String {
        switch settings.familySource {
        case .group:
            "Pick a Contacts group in Settings. Only people in that group show up here."
        case .people:
            "Choose the people who should show up here. The rest of your address book stays out of the list."
        }
    }

    private var unavailablePresented: Binding<Bool> {
        Binding(
            get: { unavailableMessage != nil },
            set: { if !$0 { unavailableMessage = nil } }
        )
    }

    private func start(_ kind: PhoneKind, contact: FamilyContact) {
        guard !contact.phoneNumbers.isEmpty else {
            unavailableMessage = "\(contact.displayName) doesn’t have a phone number."
            return
        }
        if contact.phoneNumbers.count == 1, let only = contact.phoneNumbers.first {
            perform(kind, number: only.number)
            return
        }
        dialogKind = kind
        dialogPhones = contact.phoneNumbers
        showNumberDialog = true
    }

    private func perform(_ kind: PhoneKind, number: String) {
        let opened = kind == .call ? PhoneActions.call(number) : PhoneActions.text(number)
        if !opened {
            unavailableMessage = "Calls and texts aren’t available on this device."
        }
    }
}

struct ContactDetailView: View {
    @Environment(HubSettings.self) private var settings
    @Environment(FamilyStore.self) private var family

    let contact: FamilyContact
    @State private var unavailableMessage: String?

    var body: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    Avatar(contact: contact, size: 88)
                    Text(contact.displayName)
                        .font(.title2.weight(.semibold))
                        .multilineTextAlignment(.center)
                    if let organization = contact.organization.nilIfBlank, organization != contact.displayName {
                        Text(organization)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
            }

            Section("Care team") {
                Picker("Role", selection: roleBinding) {
                    Text("Not on the care team").tag(nil as CareRole?)
                    ForEach(CareRole.allCases) { role in
                        Label(role.title, systemImage: role.systemImage).tag(Optional(role))
                    }
                }
            }

            if contact.phoneNumbers.isEmpty {
                Section {
                    Text("No phone number in Contacts.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section("Phone") {
                    ForEach(contact.phoneNumbers) { phone in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(phone.label)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(phone.number)
                            }
                            Spacer()
                            Button {
                                dial(.call, number: phone.number)
                            } label: {
                                Image(systemName: "phone.fill")
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.green)
                            .accessibilityLabel("Call \(phone.number)")
                            Button {
                                dial(.text, number: phone.number)
                            } label: {
                                Image(systemName: "message.fill")
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.blue)
                            .accessibilityLabel("Text \(phone.number)")
                        }
                    }
                }
            }
        }
        .hubCanvas()
        .navigationTitle(contact.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .alert("Can’t reach them", isPresented: unavailablePresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(unavailableMessage ?? "")
        }
    }

    private var roleBinding: Binding<CareRole?> {
        Binding(
            get: { settings.role(for: contact.id) },
            set: { newRole in
                settings.setCareRole(newRole, for: contact.id)
                family.refresh()
            }
        )
    }

    private var unavailablePresented: Binding<Bool> {
        Binding(
            get: { unavailableMessage != nil },
            set: { if !$0 { unavailableMessage = nil } }
        )
    }

    private func dial(_ kind: PhoneKind, number: String) {
        let opened = kind == .call ? PhoneActions.call(number) : PhoneActions.text(number)
        if !opened {
            unavailableMessage = "Calls and texts aren’t available on this device."
        }
    }
}

struct ContactDirectoryList: View {
    @Environment(FamilyStore.self) private var family
    @Environment(HubSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    enum Mode {
        case familyMembers
        case careTeam
    }

    var mode: Mode
    var showsDoneButton = false

    @State private var search = ""
    @State private var pendingCare: FamilyContact?
    @State private var showRoleDialog = false

    var body: some View {
        Group {
            if family.access != .granted {
                if family.access == .notDetermined {
                    LoadingState(title: "Waiting for Contacts access")
                } else {
                    AccessPrompt(
                        title: "Contacts Access",
                        systemImage: "person.crop.circle",
                        message: "Allow Contacts access to choose people.",
                        access: family.access,
                        request: { Task { await family.prepare() } }
                    )
                }
            } else if family.isLoadingDirectory && !family.directoryLoaded {
                LoadingState(title: "Loading contacts")
            } else {
                directoryList
            }
        }
        .navigationTitle(mode == .careTeam ? "Care Team" : "Choose People")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Search contacts")
        .toolbar {
            if showsDoneButton {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task {
            await family.prepare()
            guard family.access == .granted else { return }
            await Task.yield()
            family.loadDirectory()
        }
        .confirmationDialog("Care team role", isPresented: $showRoleDialog, titleVisibility: .visible) {
            Button("Doctor") { assign(.doctor) }
            Button("Pediatrician") { assign(.pediatrician) }
            if let pendingCare, settings.role(for: pendingCare.id) != nil {
                Button("Remove from care team", role: .destructive) { assign(nil) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let pendingCare {
                Text(pendingCare.displayName)
            }
        }
    }

    private var directoryList: some View {
        List {
            if filtered.isEmpty {
                ContentUnavailableView(
                    search.isEmpty ? "No contacts" : "No matches",
                    systemImage: "person.crop.circle.badge.questionmark",
                    description: Text(search.isEmpty ? "This iPhone doesn’t have any contacts yet." : "Try a different name.")
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(filtered) { contact in
                    Button {
                        select(contact)
                    } label: {
                        HStack(spacing: 12) {
                            Avatar(contact: contact, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(contact.displayName)
                                    .foregroundStyle(.primary)
                                if let detail = rowDetail(contact) {
                                    Text(detail)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if isSelected(contact) {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .hubCanvas()
    }

    private var filtered: [FamilyContact] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return family.directory }
        return family.directory.filter {
            $0.displayName.localizedStandardContains(query)
                || $0.organization.localizedStandardContains(query)
                || $0.phoneNumbers.contains { $0.number.localizedStandardContains(query) }
        }
    }

    private func rowDetail(_ contact: FamilyContact) -> String? {
        switch mode {
        case .careTeam:
            if let role = settings.role(for: contact.id) {
                return role.title
            }
            return contact.primaryPhone?.number
        case .familyMembers:
            return contact.primaryPhone?.number ?? contact.organization.nilIfBlank
        }
    }

    private func isSelected(_ contact: FamilyContact) -> Bool {
        switch mode {
        case .familyMembers:
            settings.containsFamilyMember(contact.id)
        case .careTeam:
            settings.role(for: contact.id) != nil
        }
    }

    private func select(_ contact: FamilyContact) {
        switch mode {
        case .familyMembers:
            settings.toggleFamilyMember(contact.id)
            family.refresh()
        case .careTeam:
            pendingCare = contact
            showRoleDialog = true
        }
    }

    private func assign(_ role: CareRole?) {
        guard let contact = pendingCare else { return }
        settings.setCareRole(role, for: contact.id)
        family.refresh()
    }
}
