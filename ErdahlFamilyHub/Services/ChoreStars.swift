import Foundation

/// One completed, kid-credited chore occurrence, read straight off the
/// house list's `ReminderItem`s. There is no separate ledger: a star exists
/// exactly as long as its `ReminderItem` is completed and tagged with a
/// `Kid-ID`, so un-completing (or deleting) a chore removes its star the
/// next time this is recomputed, with no extra bookkeeping.
struct ChoreStarEntry: Equatable {
    var kidID: String
    var date: Date
    var stars: Int
}

/// Pure tally logic over the house list's chores — see `ChoreStarEntry`.
enum ChoreStars {
    /// One entry per completed chore credited to a kid. A chore with no
    /// `Kid-ID`, or one that isn't completed, contributes nothing.
    static func entries(from items: [ReminderItem]) -> [ChoreStarEntry] {
        items.compactMap { item in
            guard item.isCompleted, let kidID = item.kidID, ChoreTag.choreID(in: item.notes) != nil else {
                return nil
            }
            let date = item.completionDate ?? item.dueDate ?? item.createdAt
            return ChoreStarEntry(kidID: kidID, date: date, stars: item.starValue)
        }
    }

    /// Stars `kidID` earned in the week containing `now`.
    static func weekTotal(_ entries: [ChoreStarEntry], kidID: String, now: Date = Date(), calendar: Calendar = .current) -> Int {
        let interval = WeekCalendar.interval(containing: now, calendar: calendar)
        return entries
            .filter { $0.kidID == kidID && interval.contains($0.date) }
            .reduce(0) { $0 + $1.stars }
    }

    /// Stars `kidID` earned after `redeemedAt`, or ever, when `redeemedAt`
    /// is `nil` — "Redeem" sets it to now so the running total starts over
    /// without deleting any chore history.
    static func allTimeTotal(_ entries: [ChoreStarEntry], kidID: String, since redeemedAt: Date? = nil) -> Int {
        entries
            .filter { entry in
                guard entry.kidID == kidID else { return false }
                guard let redeemedAt else { return true }
                return entry.date > redeemedAt
            }
            .reduce(0) { $0 + $1.stars }
    }
}

/// A parent-set reward goal for one kid ("10 stars = ice cream"), synced
/// through `FamilySyncStore` the same way `FormulaSupplyState` is — see
/// `ChoreStarsStore`. Optional fields decode with defaults so a record
/// synced before a field existed still reads back cleanly.
struct KidStarGoal: Codable, Equatable {
    var rewardText: String?
    var starsNeeded: Int?
    var redeemedAt: Date?

    static let empty = KidStarGoal(rewardText: nil, starsNeeded: nil, redeemedAt: nil)
}
