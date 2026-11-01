import Foundation

/// Identifies one of the family's adults, by `FamilyAdultProfile.id`. Stored
/// on this iPhone for "who am I", and written into a shared reminder as
/// `Assigned: <adult id>` so a rename does not detach the assignment.
/// Older notes and sync payloads that still say `Ben` or `Jordyn` resolve to
/// the seeded adult ids, then get rewritten to those ids.
struct HouseholdPerson: RawRepresentable, Hashable, Identifiable, Sendable {
    /// The matching `FamilyAdultProfile.id`.
    var rawValue: String
    var id: String { rawValue }

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    init(adultID: String) {
        self.rawValue = adultID
    }
}

extension HouseholdPerson {
    static let seededBen = HouseholdPerson(adultID: FamilyProfile.seededBenAdultID)
    static let seededJordyn = HouseholdPerson(adultID: FamilyProfile.seededJordynAdultID)

    /// This adult's current display name, or a neutral fallback if they are
    /// no longer in the family profile (removed, or from a stale payload).
    func name(in adults: [FamilyAdultProfile]) -> String {
        adults.first(where: { $0.id == rawValue })?.name ?? "Someone"
    }
}

/// Which open reminders to show: everyone, one adult, or unassigned.
/// Built from the live adults list rather than a fixed pair of cases, so any
/// number of configured adults gets its own filter segment.
enum AssigneeFilter: Hashable, Identifiable {
    case all
    case person(HouseholdPerson)
    case unassigned

    var id: String {
        switch self {
        case .all: return "all"
        case .unassigned: return "unassigned"
        case .person(let person): return person.rawValue
        }
    }

    func matches(_ item: ReminderItem) -> Bool {
        switch self {
        case .all:
            return true
        case .person(let person):
            return item.assignee == person
        case .unassigned:
            return item.assignee == nil
        }
    }
}

/// Assignment lives on its own line in the reminder notes, for example
/// `Assigned: <adult id>`. EventKit cannot read or write Reminders’ shared-list
/// assignee, and the notes field syncs through iCloud with the list.
/// The reminder title is never changed. A legacy `Assigned: Ben` or
/// `Assigned: Jordyn` line still resolves, to the seeded adult when that
/// id is in the profile, otherwise to an adult who currently has that name.
enum AssigneeTag {
    static func resolvedPerson(stored: String, adults: [FamilyAdultProfile]) -> HouseholdPerson? {
        let value = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if value.caseInsensitiveCompare("Ben") == .orderedSame,
           let adult = adults.first(where: { $0.id == FamilyProfile.seededBenAdultID }) {
            return HouseholdPerson(adultID: adult.id)
        }
        if value.caseInsensitiveCompare("Jordyn") == .orderedSame,
           let adult = adults.first(where: { $0.id == FamilyProfile.seededJordynAdultID }) {
            return HouseholdPerson(adultID: adult.id)
        }
        guard let adult = adults.first(matchingID: value, orLegacyName: value) else { return nil }
        return HouseholdPerson(adultID: adult.id)
    }

    /// The raw text after the first `Assigned:` line, before it is resolved to an id.
    static func assignmentToken(in notes: String) -> String? {
        for line in lines(in: notes) {
            guard let value = assignmentValue(on: line) else { continue }
            return value
        }
        return nil
    }

    static func person(in notes: String, adults: [FamilyAdultProfile]) -> HouseholdPerson? {
        for line in lines(in: notes) {
            if let person = person(on: line, adults: adults) {
                return person
            }
        }
        return nil
    }

    /// Notes with every assignment line removed.
    static func body(in notes: String) -> String {
        joined(lines(in: notes).filter { isAssignmentLine($0) == false })
    }

    /// Puts `person` on a single `Assigned:` line and leaves every other line
    /// in place. Passing nil removes the assignment.
    static func notes(applying person: HouseholdPerson?, to notes: String, adults: [FamilyAdultProfile]) -> String {
        var kept = lines(in: notes).filter { isAssignmentLine($0) == false }
        while kept.first?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            kept.removeFirst()
        }
        while kept.last?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            kept.removeLast()
        }
        if let person {
            let token = resolvedPerson(stored: person.rawValue, adults: adults)?.rawValue ?? person.rawValue
            kept.append("Assigned: \(token)")
        }
        return kept.joined(separator: "\n")
    }

    private static func person(on line: String, adults: [FamilyAdultProfile]) -> HouseholdPerson? {
        guard let value = assignmentValue(on: line) else { return nil }
        return resolvedPerson(stored: value, adults: adults)
    }

    private static func assignmentValue(on line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let prefix = "assigned:"
        guard trimmed.lowercased().hasPrefix(prefix) else { return nil }
        let value = trimmed.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : String(value)
    }

    private static func isAssignmentLine(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("assigned:")
    }

    private static func lines(in notes: String) -> [String] {
        notes
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
    }

    private static func joined(_ lines: [String]) -> String {
        var kept = lines
        while kept.first?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            kept.removeFirst()
        }
        while kept.last?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            kept.removeLast()
        }
        return kept.joined(separator: "\n")
    }
}
