import Foundation

/// Counts and aisle breakdown for the compact Groceries tab summary.
/// Completed items count toward trip progress but not toward "items to get"
/// or the aisle bar.
enum GroceryTripSummary {
    struct Slice: Equatable {
        var aisle: GroceryAisle
        var count: Int
        var fraction: Double
    }

    struct Content: Equatable {
        var remainingCount: Int
        var checkedCount: Int
        var totalCount: Int
        var remainingLabel: String
        var progressLabel: String?
        var progress: Double
        var slices: [Slice]
    }

    static func make(from items: [ReminderItem]) -> Content {
        let remaining = items.filter { !$0.isCompleted }
        let checkedCount = items.filter(\.isCompleted).count
        let remainingCount = remaining.count
        let totalCount = items.count

        let remainingLabel: String
        if totalCount == 0 {
            remainingLabel = "Nothing on the list"
        } else if remainingCount == 0 {
            remainingLabel = "All stocked up"
        } else if remainingCount == 1 {
            remainingLabel = "1 item to get"
        } else {
            remainingLabel = "\(remainingCount) items to get"
        }

        let progress = totalCount == 0 ? 0 : Double(checkedCount) / Double(totalCount)
        let progressLabel: String?
        if totalCount == 0 {
            progressLabel = nil
        } else if checkedCount == 1 {
            progressLabel = "1 of \(totalCount) checked"
        } else {
            progressLabel = "\(checkedCount) of \(totalCount) checked"
        }

        let grouped = Dictionary(grouping: remaining, by: \.aisle)
        let slices: [Slice] = GroceryAisle.allCases.compactMap { aisle in
            let count = grouped[aisle]?.count ?? 0
            guard count > 0 else { return nil }
            let fraction = remainingCount == 0 ? 0 : Double(count) / Double(remainingCount)
            return Slice(aisle: aisle, count: count, fraction: fraction)
        }

        return Content(
            remainingCount: remainingCount,
            checkedCount: checkedCount,
            totalCount: totalCount,
            remainingLabel: remainingLabel,
            progressLabel: progressLabel,
            progress: progress,
            slices: slices
        )
    }
}
