import Contacts
import Observation

@MainActor
@Observable
final class FamilyStore: HubErrorReporting {
    private let contactStore = CNContactStore()
    private let settings: HubSettings

    private(set) var authorization: CNAuthorizationStatus
    private(set) var groups: [ContactGroupInfo] = []
    private(set) var familyMembers: [FamilyContact] = []
    private(set) var careTeam: [FamilyContact] = []
    private(set) var directory: [FamilyContact] = []
    private(set) var hasLoaded = false
    private(set) var directoryLoaded = false
    private(set) var isLoadingDirectory = false
    var errorMessage: String?

    private var isRequestingAccess = false

    static let keys: [CNKeyDescriptor] = [
        CNContactGivenNameKey as CNKeyDescriptor,
        CNContactFamilyNameKey as CNKeyDescriptor,
        CNContactOrganizationNameKey as CNKeyDescriptor,
        CNContactPhoneNumbersKey as CNKeyDescriptor,
        CNContactThumbnailImageDataKey as CNKeyDescriptor
    ]

    init(settings: HubSettings) {
        self.settings = settings
        authorization = CNContactStore.authorizationStatus(for: .contacts)
    }

    var access: HubAccess {
        AccessMapping.contacts(authorization)
    }

    var selectedGroupName: String? {
        guard let id = settings.familyGroupID else { return nil }
        return groups.first { $0.id == id }?.name
    }

    var isGroupMissing: Bool {
        guard hasLoaded, settings.familySource == .group, let id = settings.familyGroupID else { return false }
        return !groups.contains { $0.id == id }
    }

    func prepare() async {
        authorization = CNContactStore.authorizationStatus(for: .contacts)
        if access == .notDetermined {
            guard !isRequestingAccess else { return }
            isRequestingAccess = true
            do {
                _ = try await contactStore.requestAccess(for: .contacts)
            } catch {
                errorMessage = error.localizedDescription
            }
            isRequestingAccess = false
            authorization = CNContactStore.authorizationStatus(for: .contacts)
        }
        if access == .granted {
            refresh()
        }
    }

    func refresh() {
        authorization = CNContactStore.authorizationStatus(for: .contacts)
        guard access == .granted else {
            if access != .notDetermined {
                groups = []
                familyMembers = []
                careTeam = []
                hasLoaded = true
            }
            return
        }

        do {
            groups = try contactStore.groups(matching: nil)
                .map { ContactGroupInfo(id: $0.identifier, name: $0.name) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

            switch settings.familySource {
            case .group:
                if let groupID = settings.familyGroupID {
                    let predicate = CNContact.predicateForContactsInGroup(withIdentifier: groupID)
                    familyMembers = try fetch(matching: predicate)
                } else {
                    familyMembers = []
                }
            case .people:
                familyMembers = try contacts(withIdentifiers: settings.familyContactIDs)
            }

            careTeam = try contacts(withIdentifiers: Array(settings.careRoles.keys))
            hasLoaded = true
        } catch {
            errorMessage = error.localizedDescription
            hasLoaded = true
        }
    }

    func loadDirectory() {
        authorization = CNContactStore.authorizationStatus(for: .contacts)
        guard access == .granted else { return }
        if !directoryLoaded {
            isLoadingDirectory = true
        }
        defer { isLoadingDirectory = false }

        let request = CNContactFetchRequest(keysToFetch: Self.keys)
        request.sortOrder = .userDefault
        var fetched: [FamilyContact] = []
        do {
            try contactStore.enumerateContacts(with: request) { contact, _ in
                fetched.append(FamilyContact(contact: contact))
            }
            directory = fetched
            directoryLoaded = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func doctors(role: CareRole) -> [FamilyContact] {
        careTeam
            .filter { settings.role(for: $0.id) == role }
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    private func contacts(withIdentifiers identifiers: [String]) throws -> [FamilyContact] {
        guard !identifiers.isEmpty else { return [] }
        let predicate = CNContact.predicateForContacts(withIdentifiers: identifiers)
        return try fetch(matching: predicate)
    }

    private func fetch(matching predicate: NSPredicate) throws -> [FamilyContact] {
        try contactStore.unifiedContacts(matching: predicate, keysToFetch: Self.keys)
            .map { FamilyContact(contact: $0) }
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }
}

extension FamilyContact {
    init(contact: CNContact) {
        id = contact.identifier
        givenName = contact.givenName
        familyName = contact.familyName
        organization = contact.organizationName
        thumbnail = contact.thumbnailImageData
        phoneNumbers = contact.phoneNumbers.map { labeled in
            let rawLabel = labeled.label ?? ""
            let label = rawLabel.isEmpty
                ? "Phone"
                : CNLabeledValue<CNPhoneNumber>.localizedString(forLabel: rawLabel)
            return LabeledPhone(id: labeled.identifier, label: label, number: labeled.value.stringValue)
        }
    }
}
