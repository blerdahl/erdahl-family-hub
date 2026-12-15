import Foundation

/// Copy and counts for Home's At a Glance Groceries tile.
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
        /// The preview names on their own (r18 grocery chips) and how many
        /// more unique names aren't shown.
        var previewNames: [String] = []
        var remainingCount: Int = 0
    }

    /// Matches a leading `4 (6 ounce)` style quantity — a number followed by
    /// a parenthetical — that `PantryName.parse` leaves in place because the
    /// parenthetical itself isn't a recognized unit.
    private static let quantityParenPrefixPattern = #"^\d+(?:\.\d+)?\s*\([^)]+\)\s*"#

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

        var seenNames = Set<String>()
        var uniqueNames: [String] = []
        for item in open {
            let cleaned = previewName(for: item.displayTitle)
            let key = cleaned.lowercased()
            guard !seenNames.contains(key) else { continue }
            seenNames.insert(key)
            uniqueNames.append(cleaned)
        }

        let shownNamesText: String?
        if uniqueNames.isEmpty {
            shownNamesText = nil
        } else {
            let shown = uniqueNames.prefix(max(0, previewLimit))
            let shownJoined = shown.joined(separator: ", ")
            let remaining = uniqueNames.count - shown.count
            shownNamesText = remaining > 0 ? "\(shownJoined) + \(remaining) more" : shownJoined
        }

        let previewText = shownNamesText.map { "Need: \($0)" }

        let accessibilityLabel: String
        if let shownNamesText {
            accessibilityLabel = "Groceries and household goods, \(countLabel), \(shownNamesText)"
        } else {
            accessibilityLabel = "Groceries and household goods, \(countLabel)"
        }

        return Content(
            neededCount: neededCount,
            countLabel: countLabel,
            previewText: previewText,
            accessibilityLabel: accessibilityLabel,
            previewNames: uniqueNames.isEmpty ? [] : Array(uniqueNames.prefix(max(0, previewLimit))),
            remainingCount: max(0, uniqueNames.count - max(0, previewLimit))
        )
    }

    /// Strips a leading quantity (and, for a line like `4 (6 ounce)
    /// applesauce`, a leading number-plus-parenthetical) from `displayTitle`
    /// for the preview only — the stored title shown elsewhere is untouched.
    private static func previewName(for displayTitle: String) -> String {
        var stripped = displayTitle
        if let range = stripped.range(of: quantityParenPrefixPattern, options: .regularExpression) {
            stripped.removeSubrange(range)
        }
        stripped = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = stripped.isEmpty ? displayTitle : stripped

        let parsedName = PantryName.parse(candidate).name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleaned = parsedName.isEmpty ? candidate : parsedName
        return cleaned.isEmpty ? displayTitle : cleaned
    }
}
