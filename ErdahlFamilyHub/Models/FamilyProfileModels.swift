import Foundation

/// A fixed palette so an adult's color survives `FamilyProfile`'s JSON
/// encoding, since `Color` itself isn't `Codable`.
enum FamilyMemberColor: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case red, orange, yellow, green, teal, blue, indigo, purple, pink

    var id: String { rawValue }

    var label: String { rawValue.capitalized }
}

struct FamilyAdultProfile: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var color: FamilyMemberColor

    static func create(name: String, color: FamilyMemberColor) -> FamilyAdultProfile {
        FamilyAdultProfile(id: UUID().uuidString, name: name, color: color)
    }
}

struct FamilyKidProfile: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var birthday: Date

    static func create(name: String, birthday: Date) -> FamilyKidProfile {
        FamilyKidProfile(id: UUID().uuidString, name: name, birthday: birthday)
    }
}

/// The whole-family profile set up in onboarding (or auto-seeded for an
/// install that already had data before onboarding existed), persisted as a
/// single `FamilySyncStore` record so either phone sees the same family
/// name, adults, and kids. A kid's optional photo is not stored here — it
/// reuses `MilestonePhotoStore` the same way a Jack memory photo does, via
/// `FamilyKidPhotoKey`.
struct FamilyProfile: Codable, Equatable, Sendable {
    var familyName: String
    var adults: [FamilyAdultProfile]
    var kids: [FamilyKidProfile]

    static let empty = FamilyProfile(familyName: "", adults: [], kids: [])

    /// What an install that already had family data before this feature
    /// shipped gets auto-seeded with, so it skips onboarding but still has a
    /// profile to see and edit in Settings.
    static let seededForExistingInstall = FamilyProfile(
        familyName: "",
        adults: [
            FamilyAdultProfile.create(name: "Ben", color: .blue),
            FamilyAdultProfile.create(name: "Jordyn", color: .pink)
        ],
        kids: [
            FamilyKidProfile.create(name: "Jack", birthday: FamilyProfile.date(year: 2026, month: 10, day: 23))
        ]
    )

    static func date(year: Int, month: Int, day: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
    }
}

/// A kid's optional photo reuses `MilestonePhotoStore`'s local cache (and
/// best-effort CloudKit mirror) the same way `JackMemoryPhotoKey` does,
/// rather than embedding image data in the `FamilyProfile` JSON payload.
enum FamilyKidPhotoKey {
    private static let prefix = "familykid-"

    static func make(for kidID: String) -> String {
        "\(prefix)\(kidID)"
    }
}
