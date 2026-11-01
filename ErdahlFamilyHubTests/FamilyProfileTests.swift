import XCTest
@testable import ErdahlFamilyHub

final class FamilyProfileTests: XCTestCase {
    func testSeededProfileForExistingInstallHasBenJordynAndJack() {
        let profile = FamilyProfile.seededForExistingInstall
        XCTAssertEqual(profile.adults.map(\.name), ["Ben", "Jordyn"])
        XCTAssertEqual(profile.adults.map(\.id), [FamilyProfile.seededBenAdultID, FamilyProfile.seededJordynAdultID])
        XCTAssertEqual(profile.kids.map(\.name), ["Jack"])
        XCTAssertEqual(profile.kids.map(\.id), [FamilyProfile.seededJackKidID])

        let components = Calendar(identifier: .gregorian).dateComponents(
            [.year, .month, .day],
            from: profile.kids[0].birthday
        )
        XCTAssertEqual(components.year, 2026)
        XCTAssertEqual(components.month, 10)
        XCTAssertEqual(components.day, 23)
    }

    func testProfileRoundTripsThroughJSON() throws {
        let profile = FamilyProfile(
            familyName: "The Erdahls",
            adults: [FamilyAdultProfile.create(name: "Ben", color: .blue)],
            kids: [FamilyKidProfile.create(name: "Jack", birthday: Date())]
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
