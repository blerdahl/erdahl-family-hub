import Foundation

/// Counts for the compact Pantry tab summary: how many items are stocked,
/// running low, or expiring soon. An item can be both low and expiring;
/// those counts are independent so each stays easy to read.
enum PantryGlanceSummary {
    struct Content: Equatable {
        var totalCount: Int
        var lowCount: Int
        var expiringSoonCount: Int
        var headline: String
        var statusLabel: String
        /// Disjoint bar segments: expiring soon first, then low-but-not-expiring, then the rest.
        var bar: [BarSegment]
    }

    struct BarSegment: Equatable {
        enum Kind: String, Equatable {
            case expiring
            case low
            case ok
        }
        var kind: Kind
        var count: Int
        var fraction: Double
        var title: String
    }

    static func make(from items: [ReminderItem], now: Date = Date(), calendar: Calendar = .current) -> Content {
        let open = items.filter { !$0.isCompleted }
        let totalCount = open.count
        var lowCount = 0
        var expiringSoonCount = 0
        var expiringOnly = 0
        var lowOnly = 0
        var okCount = 0

        for item in open {
            let isLow = PantryTag.isLow(in: item.notes)
            let isExpiring = item.dueDate.map { UseByStatus.evaluate($0, now: now, calendar: calendar) != .ok } ?? false
            if isLow { lowCount += 1 }
            if isExpiring { expiringSoonCount += 1 }
            if isExpiring {
                expiringOnly += 1
            } else if isLow {
                lowOnly += 1
            } else {
                okCount += 1
            }
        }

        let headline: String
        if totalCount == 0 {
            headline = "Nothing stocked"
        } else if totalCount == 1 {
            headline = "1 item"
        } else {
            headline = "\(totalCount) items"
        }

        let statusLabel: String
        if totalCount == 0 {
            statusLabel = "Add something to start tracking"
        } else if expiringSoonCount == 0 && lowCount == 0 {
            statusLabel = "Pantry looking good"
        } else {
            var parts: [String] = []
            if lowCount == 1 { parts.append("1 running low") }
            else if lowCount > 1 { parts.append("\(lowCount) running low") }
            if expiringSoonCount == 1 { parts.append("1 to use soon") }
            else if expiringSoonCount > 1 { parts.append("\(expiringSoonCount) to use soon") }
            statusLabel = parts.joined(separator: " · ")
        }

        func segment(_ kind: BarSegment.Kind, count: Int, title: String) -> BarSegment? {
            guard totalCount > 0, count > 0 else { return nil }
            return BarSegment(
                kind: kind,
                count: count,
                fraction: Double(count) / Double(totalCount),
                title: title
            )
        }

        let bar = [
            segment(.expiring, count: expiringOnly, title: "Use soon"),
            segment(.low, count: lowOnly, title: "Running low"),
            segment(.ok, count: okCount, title: "Stocked")
        ].compactMap { $0 }

        return Content(
            totalCount: totalCount,
            lowCount: lowCount,
            expiringSoonCount: expiringSoonCount,
            headline: headline,
            statusLabel: statusLabel,
            bar: bar
        )
    }
}
