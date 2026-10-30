import Foundation

/// Ben or Jordyn. Stored on this iPhone for “who am I”, and written into a
/// shared reminder as a notes line so the other phone sees the same assignment.
enum HouseholdPerson: String, CaseIterable, Identifiable, Hashable {
    case ben = "Ben"
    case jordyn = "Jordyn"

    var id: String { rawValue }
}

/// Which open reminders to show. `mine` uses the person chosen on this phone.
enum AssigneeFilter: String, CaseIterable, Identifiable, Equatable {
    case all = "All"
    case mine = "Mine"
    case ben = "Ben"
    case jordyn = "Jordyn"
    case unassigned = "Unassigned"

    var id: String { rawValue }

    func matches(_ item: ReminderItem, identity: HouseholdPerson?) -> Bool {
        switch self {
        case .all:
            return true
        case .mine:
            guard let identity else { return false }
            return item.assignee == identity
        case .ben:
            return item.assignee == .ben
        case .jordyn:
            return item.assignee == .jordyn
        case .unassigned:
            return item.assignee == nil
        }
    }
}

/// Assignment lives on its own line in the reminder notes, for example
/// `Assigned: Ben`. EventKit cannot read or write Reminders’ shared-list
/// assignee, and the notes field syncs through iCloud with the list.
/// The reminder title is never changed.
enum AssigneeTag {
    static func person(in notes: String) -> HouseholdPerson? {
        for line in lines(in: notes) {
            if let person = person(on: line) {
                return person
            }
        }
        return nil
    }

    /// Notes with every assignment line removed.
    static func body(in notes: String) -> String {
        joined(lines(in: notes).filter { person(on: $0) == nil })
    }

    /// Puts `person` on a single `Assigned:` line and leaves every other line
    /// in place. Passing nil removes the assignment.
    static func notes(applying person: HouseholdPerson?, to notes: String) -> String {
        var kept = lines(in: notes).filter { self.person(on: $0) == nil }
        while kept.first?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            kept.removeFirst()
        }
        while kept.last?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            kept.removeLast()
        }
        if let person {
            kept.append("Assigned: \(person.rawValue)")
        }
        return kept.joined(separator: "\n")
    }

    private static func person(on line: String) -> HouseholdPerson? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let prefix = "assigned:"
        guard trimmed.lowercased().hasPrefix(prefix) else { return nil }
        let name = trimmed.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
        switch name.lowercased() {
        case "ben":
            return .ben
        case "jordyn":
            return .jordyn
        default:
            return nil
        }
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
