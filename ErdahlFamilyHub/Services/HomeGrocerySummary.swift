import Foundation

/// Copy and counts for Home's compact Groceries summary card.
/// Pass the grocery list (completed items are ignored); the caller should
/// keep shopping order so the preview names match the Groceries tab.
enum HomeGrocerySummary {
    static let previewLimit = 3

    struct Content: Equatable {
        var neededCount: Int
        var countLabel: String
        /// First few incomplete item titles, plus a "+ N more" suffix when
        /// needed. `nil` when everything is stocked up.
        var previewText: String?
        var accessibilityLabel: String
    }

    static func make(from items: [ReminderItem], previewLimit: Int = previewLimit) -> Content {
        let open = items.filter { !$0.isCompleted }
        let neededCount = open.count
        let countLabel: String
        if neededCount == 0 {
            countLabel = "All stocked up"
        } else if neededCount == 1 {
            countLabel = "1 item needed"
        } else {
            countLabel = "\(neededCount) items needed"
        }

        let previewText: String?
        if neededCount == 0 {
            previewText = nil
        } else {
            let names = open.prefix(previewLimit).map(\.displayTitle)
            let shown = names.joined(separator: ", ")
            let remaining = neededCount - names.count
            if remaining > 0 {
                previewText = "\(shown) + \(remaining) more"
            } else {
                previewText = shown
            }
        }

        let accessibilityLabel: String
        if let previewText {
            accessibilityLabel = "Groceries, \(countLabel), \(previewText)"
        } else {
            accessibilityLabel = "Groceries, \(countLabel)"
        }

        return Content(
            neededCount: neededCount,
            countLabel: countLabel,
            previewText: previewText,
            accessibilityLabel: accessibilityLabel
        )
    }
}
