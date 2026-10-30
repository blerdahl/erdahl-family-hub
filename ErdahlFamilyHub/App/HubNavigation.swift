import Foundation
import Observation

enum HubTab: Hashable {
    case home
    case groceries
    case todos
    case schedule
    case jack
    case family
    case wifi
    case ask
}

/// Which tab is showing. Dashboard cards set this so a tap opens that part of the app.
@MainActor
@Observable
final class HubNavigation {
    var tab: HubTab = .home
    /// Groceries pushes Pantry when this is true. Home sets it, then switches tabs.
    var showPantry = false
}
