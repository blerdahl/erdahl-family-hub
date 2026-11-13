import Foundation
import Observation

enum HubTab: Hashable {
    case home
    case groceries
    case todos
    case schedule
    case kids
}

/// Which tab is showing. Dashboard cards set this so a tap opens that part of the app.
@MainActor
@Observable
final class HubNavigation {
    var tab: HubTab = .home
    var showWeeklyReview = false
    /// Set by the `brightdoor://diaper` deep link (the accessory Diaper
    /// widget); `JackView` opens the Kids tab's quick diaper picker when
    /// this flips to true, then flips it back.
    var openDiaperPicker = false
    /// First-run and Settings replay of the how-to tour (`AppTourView`).
    var showAppTour = false
    /// Consumed once by Home/Kids after a DEBUG `-SeedOpenScreen` launch.
    var pendingOpenScreen: SeedOpenScreen?
}

/// Screens a DEBUG UI test can open directly with `-SeedOpenScreen <name>`,
/// skipping fragile in-test swipes to rows that live below the fold.
enum SeedOpenScreen: String {
    case growth
    case milestones
    case memories
    case logFeed = "log-feed"
    case logSleep = "log-sleep"
    case logDiaper = "log-diaper"
    case settings
    case familyEdit = "family-edit"
    case paywall
    case pdfExport = "pdf-export"
    case tour
}
