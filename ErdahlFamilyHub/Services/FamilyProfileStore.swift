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

    private let familySync: FamilySyncStore
    private var cancellable: AnyCancellable?

    private(set) var profile: FamilyProfile?
    private(set) var needsOnboarding = false

    init(familySync: FamilySyncStore) {
        self.familySync = familySync
        profile = Self.decode(familySync.records[Self.key]?.payload)
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                self?.profile = Self.decode(records[Self.key]?.payload)
            }
    }

    func fetch() async {
        await familySync.fetch(key: Self.key)
    }

    /// Decides, once per launch, whether onboarding is needed. A no-op once
    /// a profile already exists, whether that profile came from onboarding,
    /// seeding, or the other phone.
    func prepareForLaunch(settings: HubSettings) {
        guard profile == nil else { return }
        let alreadyHasData = Self.installAlreadyHasData(
            hasHouseholdPerson: settings.householdPerson != nil,
            hasCareRoles: !settings.careRoles.isEmpty,
            hasFamilyContacts: !settings.familyContactIDs.isEmpty,
            hasSyncedRecords: !familySync.records.isEmpty
        )
        if alreadyHasData {
            Task { await save(.seededForExistingInstall) }
        } else {
            needsOnboarding = true
        }
    }

    func save(_ profile: FamilyProfile) async {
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
