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
    private let familyCloud: FamilyCloud
    private let defaults: UserDefaults
    private var cancellable: AnyCancellable?

    private(set) var profile: FamilyProfile?
    private(set) var needsOnboarding = false
    /// Which kid the Kids tab, Home, and related copy are showing. Per device.
    private(set) var selectedKidID: String?

    /// Whether this device is currently pulling a partner's shared
    /// `FamilyProfile` instead of running (or showing) its own onboarding —
    /// see `joinSharedFamily`.
    private enum JoinState {
        case idle
        case joining
    }
    private var joinState: JoinState = .idle

    /// True while this device is adopting a partner's shared family and
    /// doesn't have a profile of its own to show meanwhile. `RootView` shows
    /// a brief "Joining your family…" screen instead of onboarding for
    /// exactly this window; once a profile exists (adopted, or the join
    /// failed and fell back to onboarding) this goes false on its own.
    var isJoiningFamily: Bool {
        joinState == .joining && profile == nil
    }

    init(familySync: FamilySyncStore, familyCloud: FamilyCloud, defaults: UserDefaults = .standard) {
        self.familySync = familySync
        self.familyCloud = familyCloud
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
        #if DEBUG
        if DemoSeed.forceOnboarding {
            profile = nil
            selectedKidID = nil
            needsOnboarding = true
            return
        }
        #endif
        if profile == nil {
            if familyCloud.isParticipant {
                // This device already accepted a partner's invite in an
                // earlier session but never finished syncing their
                // `FamilyProfile` (killed mid-join, or the first fetch
                // failed) — join again rather than treating this launch
                // like a fresh install.
                Task { await joinSharedFamily(localProfile: nil, settings: settings) }
            } else {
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
        }
        migrateHouseholdPerson(settings)
        settings.seedHuckleberryImportIfNeeded(enabled: isSeededProfile)
    }

    /// Called once this device has accepted a partner's share invite
    /// (`FamilyCloudAppDelegate` → `FamilyCloud.acceptShare`), so the
    /// owner's shared family wins immediately: onboarding, if it's showing,
    /// is replaced by `isJoiningFamily`'s "Joining your family…" state
    /// rather than ever letting this device finish its own setup. If this
    /// device had already finished onboarding on its own before the invite
    /// arrived, that profile is captured here (before it's cleared) so
    /// `adopt` can match "who am I" by name — see `joinSharedFamily`.
    func handleShareAccepted(settings: HubSettings) async {
        let localProfile = profile
        needsOnboarding = false
        await joinSharedFamily(localProfile: localProfile, settings: settings)
    }

    /// Pulls the shared owner's `FamilyProfile` instead of this device
    /// running its own onboarding — called right after accepting an invite
    /// (`handleShareAccepted`) or, at launch, when a prior session already
    /// accepted one but never finished syncing it (`prepareForLaunch`).
    /// Falls back to onboarding if the fetch fails or times out and this
    /// device still has no profile of its own.
    private func joinSharedFamily(localProfile: FamilyProfile?, settings: HubSettings) async {
        joinState = .joining
        defer { joinState = .idle }
        guard let shared = await fetchSharedProfileWithTimeout() else {
            if profile == nil {
                needsOnboarding = true
            }
            return
        }
        adopt(sharedProfile: shared, foldingLocal: localProfile, settings: settings)
    }

    private enum JoinFetchResult {
        case profile(FamilyProfile?)
        case timedOut
    }

    /// Pulls every record in the shared zone (growth, vaccines, teeth,
    /// memories, and the rest `FamilySyncStore` carries — not just the
    /// `FamilyProfile` key) so they're already warm by the time Home and the
    /// Kids tab render, then hands back the owner's `FamilyProfile` from
    /// among them. Races against a timeout so a slow or unreachable network
    /// never leaves `joinSharedFamily` hanging indefinitely; `Task.sleep`
    /// and CloudKit's native async calls both honor cancellation, so
    /// whichever side loses the race is cut short rather than left running
    /// to completion.
    private func fetchSharedProfileWithTimeout(seconds: Double = 12) async -> FamilyProfile? {
        await withTaskGroup(of: JoinFetchResult.self) { group in
            group.addTask { @MainActor in
                await self.familySync.fetchAll()
                return .profile(Self.decode(self.familySync.records[Self.key]?.payload))
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(seconds))
                return .timedOut
            }
            let first = await group.next()
            group.cancelAll()
            guard let first, case .profile(let profile) = first else { return nil }
            return profile
        }
    }

    /// The owner's shared family always wins: adopts their kids, adults,
    /// and `huckleberryKidID` outright, dropping this device's own
    /// onboarding-only profile (if it had one) rather than merging the two
    /// and risking duplicate kids or adults. Never written back to the
    /// shared zone — `profile` is set directly rather than through `save`,
    /// so joining never pushes this device's (now-discarded) local profile
    /// over the owner's.
    ///
    /// `localProfile`'s first adult — "you" in onboarding — is matched by
    /// name (case-insensitive, trimmed) against the shared adults to set
    /// this phone's `householdPerson` automatically. No match (or no local
    /// profile to match from) leaves `householdPerson` as is, so the
    /// existing "Who uses this phone?" prompt on Home/Settings asks instead.
    private func adopt(sharedProfile: FamilyProfile, foldingLocal localProfile: FamilyProfile?, settings: HubSettings) {
        profile = sharedProfile
        let localYouName = localProfile?.adults.first?.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let localYouName, !localYouName.isEmpty, let match = sharedProfile.adults.named(localYouName) else {
            return
        }
        settings.setHouseholdPerson(HouseholdPerson(adultID: match.id))
    }

    /// Called from Settings' "Leave family" once `FamilyCloud.leaveFamily()`
    /// has handled the CloudKit side: drops this device's cached profile and
    /// selected kid and goes back to onboarding, the same state a fresh
    /// install starts in.
    func resetAfterLeavingFamily() {
        profile = nil
        selectedKidID = nil
        defaults.removeObject(forKey: Self.selectedKidKey)
        joinState = .idle
        needsOnboarding = true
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

    /// Saves first, flips `needsOnboarding` after: `RootView`'s
    /// `fullScreenCover` dismisses the instant `needsOnboarding` goes
    /// false, revealing `RootTabView`/`HomeView` for the very first time, so
    /// flipping it before `save` finishes could let that first render see a
    /// profile that isn't there yet.
    func finishOnboarding(with profile: FamilyProfile) async {
        await save(profile)
        needsOnboarding = false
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

#if DEBUG
extension FamilyProfileStore {
    /// `DemoSeed`'s synchronous entry point: sets `profile` directly (never
    /// through CloudKit) so it's correct before `prepareForLaunch` runs this
    /// same launch. Also mirrors the encoded profile into `familySync`'s
    /// local cache under the same key `save(_:)` uses, so this device's own
    /// deferred `familySync.$records` subscription (which decodes
    /// `records["familyProfile"]` on every records change, including the
    /// ones `DemoSeed`'s native log/growth/memory seeding triggers right
    /// after this) doesn't see a missing key and reset `profile` to nil.
    func applyDemoProfile(_ profile: FamilyProfile, selectedKidID: String?) {
        self.profile = profile
        self.needsOnboarding = false
        self.selectedKidID = selectedKidID
        if let payload = Self.encode(profile) {
            familySync.seedRecordForDemo(key: Self.key, payload: payload)
        }
    }

    /// Clears any leftover simulator profile so `-FreshInstall` UI tests
    /// always start at onboarding, even when a prior test wrote a profile
    /// into this simulator's container.
    func applyFreshInstall() {
        // Wipe the on-disk familySync cache first. The `$records` sink
        // would otherwise republish a leftover `familyProfile` from a
        // prior seeded test on this simulator and send the user to Home
        // instead of onboarding.
        familySync.deleteAllLocalData()
        profile = nil
        selectedKidID = nil
        needsOnboarding = true
        defaults.removeObject(forKey: Self.selectedKidKey)
    }
}
#endif
