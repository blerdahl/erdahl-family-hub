import XCTest
@testable import ErdahlFamilyHub

final class FamilyProfileTests: XCTestCase {
    func testSeededProfileForExistingInstallHasGenericNames() {
        let profile = FamilyProfile.seededForExistingInstall
        XCTAssertEqual(profile.adults.map(\.name), ["Parent 1", "Parent 2"])
        XCTAssertEqual(profile.adults.map(\.id), [FamilyProfile.seededBenAdultID, FamilyProfile.seededJordynAdultID])
        XCTAssertEqual(profile.kids.map(\.name), ["Baby"])
        XCTAssertEqual(profile.kids.map(\.id), [FamilyProfile.seededJackKidID])

        // No real birth date is kept in source, and no stand-in date is
        // substituted either — the seeded kid has no birthday until a
        // parent sets a real one.
        XCTAssertNil(profile.kids[0].birthday)
    }

    func testMigratingPlaceholderBirthdaysClearsTheOldJanFirstSeed() {
        let profile = FamilyProfile(
            familyName: "",
            adults: [],
            kids: [FamilyKidProfile(id: "k1", name: "Max", birthday: FamilyProfile.placeholderBirthday)]
        )
        let migrated = profile.migratingPlaceholderBirthdays()
        XCTAssertNil(migrated.kids[0].birthday)
    }

    func testMigratingPlaceholderBirthdaysKeepsADeliberateRealBirthday() {
        let realBirthday = FamilyProfile.date(year: 2024, month: 5, day: 3)
        let profile = FamilyProfile(
            familyName: "",
            adults: [],
            kids: [FamilyKidProfile(id: "k1", name: "Max", birthday: realBirthday)]
        )
        let migrated = profile.migratingPlaceholderBirthdays()
        XCTAssertEqual(migrated.kids[0].birthday, realBirthday)
    }

    func testProfileRoundTripsThroughJSON() throws {
        let profile = FamilyProfile(
            familyName: "The Rivera Family",
            adults: [FamilyAdultProfile.create(name: "Alex", color: .blue)],
            kids: [FamilyKidProfile.create(name: "Max", birthday: Date())]
        )
        let data = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(FamilyProfile.self, from: data)
        XCTAssertEqual(decoded, profile)
    }

    func testFreshInstallNeedsOnboarding() {
        XCTAssertFalse(FamilyProfileStore.installAlreadyHasData(
            hasHouseholdPerson: false,
            hasCareRoles: false,
            hasFamilyContacts: false,
            hasSyncedRecords: false
        ))
    }

    func testInstallWithPriorDataSkipsOnboarding() {
        XCTAssertTrue(FamilyProfileStore.installAlreadyHasData(
            hasHouseholdPerson: true,
            hasCareRoles: false,
            hasFamilyContacts: false,
            hasSyncedRecords: false
        ))
        XCTAssertTrue(FamilyProfileStore.installAlreadyHasData(
            hasHouseholdPerson: false,
            hasCareRoles: false,
            hasFamilyContacts: false,
            hasSyncedRecords: true
        ))
    }
}
