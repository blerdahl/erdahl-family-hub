import Foundation

/// Trailing window for the Mental-load balance view.
enum MentalLoadWindow: String, CaseIterable, Identifiable, Sendable {
    case sevenDays
    case thirtyDays

    var id: String { rawValue }

    var days: Int {
        switch self {
        case .sevenDays: return 7
        case .thirtyDays: return 30
        }
    }

    var title: String {
        switch self {
        case .sevenDays: return "7 days"
        case .thirtyDays: return "30 days"
        }
    }
}

/// One adult's counts for the selected window: to-dos/chores they noticed
/// and planned (created) versus finished. Neither count is a score — both
/// are shown side by side with no ranking implied.
struct MentalLoadAdultTally: Identifiable, Equatable, Sendable {
    var adultID: String
    var name: String
    var added: Int
    var completed: Int

    var id: String { adultID }
}

struct MentalLoadSnapshot: Equatable, Sendable {
    var window: MentalLoadWindow
    var tallies: [MentalLoadAdultTally]

    static func empty(window: MentalLoadWindow) -> MentalLoadSnapshot {
        MentalLoadSnapshot(window: window, tallies: [])
    }

    var isEmpty: Bool {
        tallies.allSatisfy { $0.added == 0 && $0.completed == 0 }
    }
}
