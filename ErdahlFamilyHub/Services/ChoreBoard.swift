import Foundation

/// Who a chore sits under on the Chores board: one adult, one kid, or
/// Anyone (no one is assigned). Alternating chores use the person who is
/// up now — the current `ReminderItem.assignee` — not the next turn.
enum ChoreBoardOwner: Equatable, Hashable, Sendable {
    case adult(String)
    case kid(String)
    case unassigned

    var id: String {
        switch self {
        case .adult(let id): return "adult:\(id)"
        case .kid(let id): return "kid:\(id)"
        case .unassigned: return "unassigned"
        }
    }
}

/// One family-member (or Anyone) section on the Chores board.
struct ChoreBoardGroup: Equatable, Identifiable, Sendable {
    var owner: ChoreBoardOwner
    var name: String
    var open: [ReminderItem]
    var completed: [ReminderItem]
    /// Open chores that are overdue, counted against the same clock the
    /// board was built with (so sorting and the badge always agree).
    var overdueCount: Int = 0

    var id: String { owner.id }

    var openCount: Int { open.count }

    /// Amber on the section when something is overdue.
    var needsAttention: Bool { overdueCount > 0 }

    /// Sage on the section when this person has chores and none are left open.
    var allCaughtUp: Bool { open.isEmpty && !completed.isEmpty }
}

/// Target for a quick assign/reassign on the Chores board. Reuses the
/// existing `Assigned:` and `Kid-ID:` note lines — no new storage.
enum ChoreResponsibility: Equatable, Hashable, Sendable {
    case adult(HouseholdPerson)
    case kid(id: String)
    case unassigned
}

/// Pure grouping for the Chores board. Only items tagged with a `Chore-ID`
/// are considered; regular to-dos stay on the To-Dos pane.
enum ChoreBoard {
    /// Groups `items` into one section per adult (profile order), then each
    /// kid, then Anyone. Empty sections are kept so a parent can add a
    /// chore already aimed at that person. A chore with an adult assignee
    /// stays under that adult even if a kid also earns stars; a chore with
    /// no adult assignee and a `Kid-ID` sits under that kid.
    static func groups(
        items: [ReminderItem],
        adults: [FamilyAdultProfile],
        kids: [FamilyKidProfile],
        search: String = "",
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [ChoreBoardGroup] {
        let chores = items.filter { ChoreTag.choreID(in: $0.notes) != nil }
        let needle = normalized(search)
        let visible = needle.isEmpty
            ? chores
            : chores.filter { normalized($0.displayTitle).contains(needle) }

        var openByOwner: [ChoreBoardOwner: [ReminderItem]] = [:]
        var completedByOwner: [ChoreBoardOwner: [ReminderItem]] = [:]
        let completedCutoff = completedWindowStart(now: now, calendar: calendar)
        for item in visible {
            let owner = owner(of: item, adults: adults, kids: kids)
            if item.isCompleted {
                // Every finished occurrence of a repeating chore is kept for
                // stars; the board only lists the last week's.
                if let done = item.completionDate, done < completedCutoff { continue }
                completedByOwner[owner, default: []].append(item)
            } else {
                openByOwner[owner, default: []].append(item)
            }
        }

        var result: [ChoreBoardGroup] = []
        for adult in adults {
            let owner = ChoreBoardOwner.adult(adult.id)
            result.append(
                ChoreBoardGroup(
                    owner: owner,
                    name: adult.name,
                    open: sortedOpen(openByOwner[owner] ?? [], now: now, calendar: calendar),
                    completed: sortedCompleted(completedByOwner[owner] ?? []),
                    overdueCount: overdueCount(openByOwner[owner] ?? [], now: now, calendar: calendar)
                )
            )
        }
        for kid in kids {
            let owner = ChoreBoardOwner.kid(kid.id)
            result.append(
                ChoreBoardGroup(
                    owner: owner,
                    name: kid.name,
                    open: sortedOpen(openByOwner[owner] ?? [], now: now, calendar: calendar),
                    completed: sortedCompleted(completedByOwner[owner] ?? []),
                    overdueCount: overdueCount(openByOwner[owner] ?? [], now: now, calendar: calendar)
                )
            )
        }
        let unassignedOwner = ChoreBoardOwner.unassigned
        result.append(
            ChoreBoardGroup(
                owner: unassignedOwner,
                name: Self.unassignedTitle,
                open: sortedOpen(openByOwner[unassignedOwner] ?? [], now: now, calendar: calendar),
                completed: sortedCompleted(completedByOwner[unassignedOwner] ?? []),
                overdueCount: overdueCount(openByOwner[unassignedOwner] ?? [], now: now, calendar: calendar)
            )
        )
        return result
    }

    static let unassignedTitle = "Anyone"

    /// How many days of finished chores the board lists under "Completed"
    /// (today plus the six before it).
    static let completedWindowDays = 7

    static func completedWindowStart(now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -(completedWindowDays - 1), to: today) ?? today
    }

    /// Who this chore is listed under. An unknown adult or kid id is treated
    /// as unassigned so a leftover tag does not invent a section.
    static func owner(
        of item: ReminderItem,
        adults: [FamilyAdultProfile],
        kids: [FamilyKidProfile]
    ) -> ChoreBoardOwner {
        if let assignee = item.assignee, adults.contains(where: { $0.id == assignee.rawValue }) {
            return .adult(assignee.rawValue)
        }
        if let kidID = item.kidID, kids.contains(where: { $0.id == kidID }) {
            return .kid(kidID)
        }
        return .unassigned
    }

    /// A new-chore draft already aimed at this section's person.
    static func prefilledDraft(for owner: ChoreBoardOwner, on day: Date = Date()) -> ChoreDraft {
        switch owner {
        case .adult(let id):
            return .create(on: day, assignee: HouseholdPerson(adultID: id))
        case .kid(let id):
            return .create(on: day, kidID: id)
        case .unassigned:
            return .create(on: day)
        }
    }

    static func responsibility(for owner: ChoreBoardOwner) -> ChoreResponsibility {
        switch owner {
        case .adult(let id):
            return .adult(HouseholdPerson(adultID: id))
        case .kid(let id):
            return .kid(id: id)
        case .unassigned:
            return .unassigned
        }
    }

    private static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func overdueCount(_ items: [ReminderItem], now: Date, calendar: Calendar) -> Int {
        items.filter { $0.isOverdue(at: now, calendar: calendar) }.count
    }

    private static func sortedOpen(_ items: [ReminderItem], now: Date, calendar: Calendar) -> [ReminderItem] {
        items.sorted { lhs, rhs in
            let leftOverdue = lhs.isOverdue(at: now, calendar: calendar)
            let rightOverdue = rhs.isOverdue(at: now, calendar: calendar)
            if leftOverdue != rightOverdue {
                return leftOverdue && !rightOverdue
            }
            switch (lhs.dueDate, rhs.dueDate) {
            case let (left?, right?) where left != right:
                return left < right
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                return lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle) == .orderedAscending
            }
        }
    }

    private static func sortedCompleted(_ items: [ReminderItem]) -> [ReminderItem] {
        items.sorted { lhs, rhs in
            let left = lhs.completionDate ?? lhs.dueDate ?? lhs.createdAt
            let right = rhs.completionDate ?? rhs.dueDate ?? rhs.createdAt
            if left != right {
                return left > right
            }
            return lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle) == .orderedAscending
        }
    }
}

/// Unchecking a repeating chore. Completing one closes this occurrence
/// (dropping its repeat) and saves the next occurrence as a new record that
/// points back with `rotated-from`. Unchecking it must undo both halves, or
/// the family ends up with the reopened copy plus the next one.
enum ChoreReopen {
    struct Plan: Equatable {
        var restored: HouseholdListRecord
        var removeNextID: String
    }

    /// True when `record` is a finished occurrence of a repeating chore
    /// whose series already has a different open occurrence that this one
    /// didn't create (the series moved on, or this is older history).
    /// Reopening it would leave a non-repeating duplicate next to the real
    /// open chore, so it stays checked off.
    static func wouldDuplicate(reopening record: HouseholdListRecord, among records: [HouseholdListRecord]) -> Bool {
        guard record.isCompleted,
              record.recurrence == nil,
              let choreID = ChoreTag.choreID(in: record.notes) else { return false }
        guard plan(reopening: record, among: records) == nil else { return false }
        return records.contains {
            $0.id != record.id && !$0.isCompleted && ChoreTag.choreID(in: $0.notes) == choreID
        }
    }

    /// The restore for `record`, or nil when it isn't a completed occurrence
    /// of a repeating chore whose next occurrence is still open.
    static func plan(reopening record: HouseholdListRecord, among records: [HouseholdListRecord]) -> Plan? {
        guard record.isCompleted,
              record.recurrence == nil,
              let choreID = ChoreTag.choreID(in: record.notes) else { return nil }
        guard let next = records.first(where: {
            $0.id != record.id
                && !$0.isCompleted
                && $0.recurrence != nil
                && ChoreTag.choreID(in: $0.notes) == choreID
                && ChoreTag.rotatedFrom(in: $0.notes) == record.id
        }) else { return nil }
        var restored = record
        restored.isCompleted = false
        restored.completionDate = nil
        restored.recurrence = next.recurrence
        return Plan(restored: restored, removeNextID: next.id)
    }
}
