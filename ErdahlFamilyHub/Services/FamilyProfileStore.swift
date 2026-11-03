import Combine
import Foundation
import Observation

/// Holds the single `FamilyProfile` record, synced through `FamilySyncStore`
/// the same way `JackSectionOrderStore` mirrors it.
///
/// `needsOnboarding` is decided once, in `prepareForLaunch`, the first time
/// the app graph is ready: an install with no profile yet either already had
/// other family data from before this feature shipped (seeded for free,
/// with Ben, Jordyn, and Jack) or gets exactly one onboarding pass.
@MainActor
@Observable
final class FamilyProfileStore {
    private static let key = "familyProfile"
    private static let selectedKidKey = "selectedKidID"

    private let familySync: FamilySyncStore
    private let defaults: UserDefaults
    private var cancellable: AnyCancellable?

    private(set) var profile: FamilyProfile?
    private(set) var needsOnboarding = false
    /// Which kid the Kids tab, Home, and related copy are showing. Per device.
    private(set) var selectedKidID: String?

    init(familySync: FamilySyncStore, defaults: UserDefaults = .standard) {
        self.familySync = familySync
        self.defaults = defaults
        profile = Self.decode(familySync.records[Self.key]?.payload)
        selectedKidID = defaults.string(forKey: Self.selectedKidKey)
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                self?.profile = Self.decode(records[Self.key]?.payload)
            }
    }

    /// The kid the rest of the app should name. Falls back to the first kid
    /// when nothing is selected or the saved id was removed.
    var selectedKid: FamilyKidProfile? {
        let kids = profile?.kids ?? []
        guard !kids.isEmpty else { return nil }
        if let selectedKidID, let match = kids.first(where: { $0.id == selectedKidID }) {
            return match
        }
        return kids[0]
    }

    var kidName: String {
        let raw = selectedKid?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return raw.isEmpty ? "Child" : raw
    }

    var kidBirthday: Date? {
        selectedKid?.birthday
    }

    /// The one kid the Huckleberry account belongs to — fixed regardless of
    /// which kid the Kids tab has selected. Falls back to the first kid (the
    /// legacy data owner) when a synced profile predates this field.
    var huckleberryKidID: String? {
        profile?.huckleberryKidID ?? profile?.kids.first?.id
    }

    var huckleberryKid: FamilyKidProfile? {
        guard let huckleberryKidID else { return nil }
        return profile?.kids.first { $0.id == huckleberryKidID }
    }

    func isHuckleberryKid(_ kidID: String?) -> Bool {
        guard let kidID else { return false }
        return kidID == huckleberryKidID
    }

    var huckleberryKidName: String {
        let raw = huckleberryKid?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return raw.isEmpty ? "Child" : raw
    }

    func selectKid(_ id: String) {
        selectedKidID = id
        defaults.set(id, forKey: Self.selectedKidKey)
    }

    func fetch() async {
        await familySync.fetch(key: Self.key)
    }

    /// Decides, once per launch, whether onboarding is needed. A no-op once
    /// a profile already exists, whether that profile came from onboarding,
    /// seeding, or the other phone.
    func prepareForLaunch(settings: HubSettings) {
        if profile == nil {
            let alreadyHasData = Self.installAlreadyHasData(
                hasHouseholdPerson: settings.householdPerson != nil,
                hasCareRoles: !settings.careRoles.isEmpty,
                hasFamilyContacts: !settings.familyContactIDs.isEmpty,
                hasSyncedRecords: !familySync.records.isEmpty
            )
            if alreadyHasData {
                let seeded = FamilyProfile.seededForExistingInstall
                profile = seeded
                Task { await save(seeded) }
            } else {
                needsOnboarding = true
            }
        }
        migrateHouseholdPerson(settings)
        settings.seedHuckleberryImportIfNeeded(enabled: isSeededProfile)
    }

    /// True when the current profile is the one auto-seeded for an install
    /// that already had family data before `FamilyProfile` existed, rather
    /// than one entered by hand in onboarding.
    private var isSeededProfile: Bool {
        guard let profile else { return false }
        return profile.kids.contains { $0.id == FamilyProfile.seededJackKidID }
            || profile.adults.contains {
                $0.id == FamilyProfile.seededBenAdultID || $0.id == FamilyProfile.seededJordynAdultID
            }
    }

    /// Rewrites a stored "Ben" / "Jordyn" (or a current display name) to that
    /// adult's id so "who am I" matches assignment filters.
    private func migrateHouseholdPerson(_ settings: HubSettings) {
        guard let stored = settings.householdPerson?.rawValue else { return }
        let adults = profile?.adults ?? []
        guard let resolved = AssigneeTag.resolvedPerson(stored: stored, adults: adults) else { return }
        guard resolved.rawValue != stored else { return }
        settings.setHouseholdPerson(resolved)
    }

    func save(_ profile: FamilyProfile) async {
        var profile = profile
        // Locks the Huckleberry account to the first kid the moment a family
        // has one, so adding a second kid later never shifts whose data is
        // whose. A no-op once this has already been set.
        if profile.huckleberryKidID == nil, let firstKid = profile.kids.first {
            profile.huckleberryKidID = firstKid.id
        }
        guard let payload = Self.encode(profile) else { return }
        self.profile = profile
        await familySync.save(key: Self.key, payload: payload)
    }

    func finishOnboarding(with profile: FamilyProfile) async {
        needsOnboarding = false
        await save(profile)
    }

    /// True when an install shows signs of family data from before
    /// `FamilyProfile` existed: this phone's identity or care team were set,
    /// family contacts were picked, or there's already something synced
    /// through `FamilySyncStore` (growth, teeth, memories, ...). Any of
    /// those means this isn't a fresh install, so onboarding is skipped.
    nonisolated static func installAlreadyHasData(
        hasHouseholdPerson: Bool,
        hasCareRoles: Bool,
        hasFamilyContacts: Bool,
        hasSyncedRecords: Bool
    ) -> Bool {
        hasHouseholdPerson || hasCareRoles || hasFamilyContacts || hasSyncedRecords
    }

    private static func encode(_ profile: FamilyProfile) -> String? {
        guard let data = try? JSONEncoder().encode(profile) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decode(_ payload: String?) -> FamilyProfile? {
        guard let payload, let data = payload.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(FamilyProfile.self, from: data)
    }
}
