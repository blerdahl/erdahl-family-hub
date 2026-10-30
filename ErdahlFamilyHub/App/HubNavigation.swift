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
}

/// Which tab is showing. Dashboard cards set this so a tap opens that part of the app.
@MainActor
@Observable
final class HubNavigation {
    var tab: HubTab = .home
}
