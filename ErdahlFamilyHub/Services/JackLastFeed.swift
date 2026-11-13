import Foundation

enum JackLastFeedSpeech {
    /// Spoken last-feed answer from the snapshot the Kids tab's widgets
    /// already store, built from the native log for every kid.
    static func message(snapshot: BrightDoorWidgetSnapshot?, now: Date) -> String {
        guard let snapshot else {
            return "Open BrightDoor once so it can read the last feed."
        }
        let name = snapshot.childName.nilIfBlank ?? "Your child"
        guard let at = snapshot.lastFeedAt else {
            return "\(name) doesn’t have a feed logged yet."
        }
        let when = spoken(JackSummary.timeSince(from: at, to: now))
        if let detail = detail(snapshot) {
            return "\(name) last ate \(when): \(detail)."
        }
        return "\(name) last ate \(when)."
    }

    static func detail(_ snapshot: BrightDoorWidgetSnapshot) -> String? {
        switch snapshot.lastFeedKindRaw {
        case "bottle":
            if let amount = snapshot.lastFeedAmountText?.nilIfBlank {
                return "\(amount) bottle"
            }
            return "a bottle"
        case "breast":
            if let amount = snapshot.lastFeedAmountText?.nilIfBlank {
                return "nursing, \(amount)"
            }
            return "nursing"
        case "solids":
            return "solids"
        default:
            return snapshot.lastFeedAmountText?.nilIfBlank
        }
    }

    private static func spoken(_ ago: String) -> String {
        if ago == "Just now" {
            return "just now"
        }
        if ago == "Yesterday" {
            return "yesterday"
        }
        return ago
    }
}
