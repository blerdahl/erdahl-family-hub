import Foundation

/// One of the Kids tab's loggable sections, shown as a tile/link rather than
/// inline, so the tab stays short as more tracking features get added.
enum JackSectionKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case growth
    case sleep
    case solids
    case vaccines
    case medicine
    case teeth
    case memories

    var id: String { rawValue }

    var title: String {
        switch self {
        case .growth: "Growth"
        case .sleep: "Sleep"
        case .solids: "Solids"
        case .vaccines: "Vaccines"
        case .medicine: "Medicine"
        case .teeth: "Teeth"
        case .memories: "Memories"
        }
    }

    /// Whether this section becomes relevant purely by the child's age, so it
    /// surfaces even without recent logs once they reach that age.
    func isAgeRelevant(ageInMonths: Double) -> Bool {
        switch self {
        case .solids, .teeth: ageInMonths >= 4
        case .growth, .sleep, .vaccines, .medicine, .memories: false
        }
    }
}

/// Where each section lands on the Kids tab: the visible tile grid (`top`,
/// in display order) or the collapsed `more` list underneath it.
struct JackKidsSectionPlan: Equatable {
    var top: [JackSectionKind]
    var more: [JackSectionKind]
}

/// Orders the Kids tab's section tiles by recent activity.
///
/// Rules, in priority order:
/// 1. Pinned sections always lead, in their declared order.
/// 2. Among the rest, sections logged in the last 7 days come next, most
///    recent first.
/// 3. Everything else keeps the declared order, except a section with no
///    activity in 14+ days (or ever) drops into `more` — unless it's
///    currently age-relevant, in which case it stays visible.
enum JackKidsSectionPlanner {
    static let recentWindowDays = 7
    static let staleWindowDays = 14

    static func plan(
        lastActivity: [JackSectionKind: Date?],
        pinned: Set<JackSectionKind>,
        ageInMonths: Double,
        now: Date,
        calendar: Calendar
    ) -> JackKidsSectionPlan {
        let recentCutoff = calendar.date(byAdding: .day, value: -recentWindowDays, to: now) ?? now
        let staleCutoff = calendar.date(byAdding: .day, value: -staleWindowDays, to: now) ?? now

        func activity(for kind: JackSectionKind) -> Date? {
            (lastActivity[kind] ?? nil)
        }

        let pinnedOrdered = JackSectionKind.allCases.filter { pinned.contains($0) }
        let unpinned = JackSectionKind.allCases.filter { !pinned.contains($0) }

        let recent = unpinned
            .filter { kind in
                guard let date = activity(for: kind) else { return false }
                return date >= recentCutoff
            }
            .sorted { (activity(for: $0) ?? .distantPast) > (activity(for: $1) ?? .distantPast) }

        let recentSet = Set(recent)
        var defaultOrder: [JackSectionKind] = []
        var more: [JackSectionKind] = []

        for kind in unpinned where !recentSet.contains(kind) {
            let lastDate = activity(for: kind)
            let isStale = lastDate == nil || lastDate! < staleCutoff
            if isStale && !kind.isAgeRelevant(ageInMonths: ageInMonths) {
                more.append(kind)
            } else {
                defaultOrder.append(kind)
            }
        }

        return JackKidsSectionPlan(top: pinnedOrdered + recent + defaultOrder, more: more)
    }
}
