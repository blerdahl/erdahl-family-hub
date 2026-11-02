import Foundation

/// One line in the "Tonight" plan: an open chore/to-do and who's proposed to
/// do it. `isDropped` keeps a declined suggestion in the editable list
/// instead of removing it, so the user can bring it back before confirming.
struct TonightAssignment: Identifiable, Equatable {
    var item: ReminderItem
    var assignee: HouseholdPerson?
    var isDropped: Bool

    var id: String { item.id }
}

/// Each adult's load going into the greedy assignment: how many items they
/// finished in the last 7 days, and how many minutes of attributable
/// calendar events they have tonight.
struct TonightAdultLoad: Equatable {
    var adultID: String
    var completedLast7Days: Int
    var busyMinutesTonight: Int
}

/// The proposed "who does what tonight" plan. Nothing in here is written to
/// Reminders until the user confirms it.
struct TonightPlanSnapshot: Equatable {
    var assignments: [TonightAssignment]
    var loadByAdult: [String: TonightAdultLoad]

    static let empty = TonightPlanSnapshot(assignments: [], loadByAdult: [:])

    var isEmpty: Bool { assignments.isEmpty }
}
