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

extension Array where Element == FamilyAdultProfile {
    /// Looks an adult up by id, then falls back to matching `legacyName`
    /// case-insensitively. This is how a legacy name token like
    /// `Assigned: <name>` keeps resolving to whichever adult is currently
    /// named that (the seeded adult, for an install that predates this
    /// feature).
    func first(matchingID id: String, orLegacyName legacyName: String? = nil) -> FamilyAdultProfile? {
        if let match = first(where: { $0.id == id }) {
            return match
        }
        guard let legacyName else { return nil }
        return first { $0.name.caseInsensitiveCompare(legacyName) == .orderedSame }
    }

    func named(_ name: String) -> FamilyAdultProfile? {
        first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
}

/// A kid's sex, for WHO growth percentiles (`WHOGrowthStandards`), which
/// publishes separate reference tables for boys and girls.
enum ChildSex: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case male
    case female

    var id: String { rawValue }

    var label: String {
        switch self {
        case .male: "Boy"
        case .female: "Girl"
        }
    }
}

struct FamilyKidProfile: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    /// `nil` until a parent sets a real birthday in Settings > Family.
    /// Every age-based number in the app (Growth, Vaccines, Health, Solids,
    /// Milestones, Looking ahead, PDFs) hides itself and shows a prompt to
    /// add this instead of guessing — see `MissingBirthdayPrompt`.
    var birthday: Date?
    /// Optional only so a profile synced before this field existed decodes;
    /// `GrowthSection` prompts to set it until it's filled in.
    var sex: ChildSex? = nil

    static func create(name: String, birthday: Date?) -> FamilyKidProfile {
        FamilyKidProfile(id: UUID().uuidString, name: name, birthday: birthday)
    }
}

/// An expected baby, tracked by due date before birth — see
/// `PregnancyTracker` for the week/trimester math. "Baby's here" converts
/// this into a normal `FamilyKidProfile` and clears `FamilyProfile
/// .expectedBaby`, so nothing duplicates.
struct FamilyPregnancy: Codable, Equatable, Sendable {
    var id: String
    /// Optional name or nickname ("Bean"), shown instead of "the baby" once set.
    var name: String
    var dueDate: Date

    static func create(dueDate: Date, name: String = "") -> FamilyPregnancy {
        FamilyPregnancy(id: UUID().uuidString, name: name, dueDate: dueDate)
    }
}

/// The whole-family profile set up in onboarding (or auto-seeded for an
/// install that already had data before onboarding existed), persisted as a
/// single `FamilySyncStore` record so either phone sees the same family
/// name, adults, and kids. A kid's optional photo is not stored here — it
/// reuses `MilestonePhotoStore` the same way a kid memory photo does, via
/// `FamilyKidPhotoKey`.
struct FamilyProfile: Codable, Equatable, Sendable {
    var familyName: String
    var adults: [FamilyAdultProfile]
    var kids: [FamilyKidProfile]
    /// Optional only so a profile synced before this field existed decodes;
    /// `nil` once there's no pregnancy being tracked (none yet, or "Baby's
    /// here" already converted it into a kid).
    var expectedBaby: FamilyPregnancy? = nil

    static let empty = FamilyProfile(familyName: "", adults: [], kids: [])

    /// Stable ids for the auto-seeded family. Pre-profile legacy name tokens
    /// migrate to these ids, so a later rename does not detach old reminders.
    /// The string values and constant names are intentionally left unchanged
    /// so existing CloudKit / Reminders data keeps resolving.
    static let seededBenAdultID = "seeded-adult-ben"
    static let seededJordynAdultID = "seeded-adult-jordyn"
    static let seededJackKidID = "seeded-kid-jack"

    /// What an install that already had family data before this feature
    /// shipped gets auto-seeded with, so it skips onboarding but still has a
    /// profile to see and edit in Settings. Names are generic placeholders —
    /// a parent renames them in Settings > Family.
    ///
    /// The kid's birthday is left unset (no real birth date is kept in
    /// source, and no stand-in date is substituted either) — every
    /// age-based number stays hidden behind a "Add birthday" prompt
    /// (`MissingBirthdayPrompt`) until a parent sets the real one in
    /// Settings > Family.
    static let seededForExistingInstall = FamilyProfile(
        familyName: "",
        adults: [
            FamilyAdultProfile(id: seededBenAdultID, name: "Parent 1", color: .blue),
            FamilyAdultProfile(id: seededJordynAdultID, name: "Parent 2", color: .pink)
        ],
        kids: [
            FamilyKidProfile(id: seededJackKidID, name: "Baby", birthday: nil)
        ]
    )

    static func date(year: Int, month: Int, day: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
    }

    /// The exact neutral placeholder a kid's birthday used to be seeded
    /// with (before `FamilyKidProfile.birthday` became optional). Decoded
    /// data still carrying this exact date is a leftover placeholder, not a
    /// real birth date — `migratingPlaceholderBirthdays()` clears it.
    static let placeholderBirthday = FamilyProfile.date(year: 2026, month: 1, day: 1)

    /// Migrates any kid still carrying the old Jan 1, 2026 placeholder
    /// birthday to `nil`, so the "Add birthday" prompt appears until a
    /// parent saves a real date. A parent who deliberately picks Jan 1,
    /// 2026 afterward is saving a real birthday, not re-triggering this —
    /// this migration only ever runs once, on load.
    func migratingPlaceholderBirthdays() -> FamilyProfile {
        var copy = self
        copy.kids = kids.map { kid in
            var kid = kid
            if kid.birthday == FamilyProfile.placeholderBirthday {
                kid.birthday = nil
            }
            return kid
        }
        return copy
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
