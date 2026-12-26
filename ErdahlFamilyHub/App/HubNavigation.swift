import Foundation
import CoreGraphics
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
    /// Opens the guided `SundayResetView` (Sunday reset notification, Home
    /// prompt, or Settings).
    var showSundayReset = false
    /// Set by the `brightdoor://diaper` deep link (the accessory Diaper
    /// widget); `JackView` opens the Kids tab's quick diaper picker when
    /// this flips to true, then flips it back.
    var openDiaperPicker = false
    /// Recipe link or text handed off by the Share Extension (or deep link).
    /// `GroceriesView` / `GroceryListView` consumes it and opens `RecipeImportSheet`.
    var pendingSharedRecipe: PendingSharedRecipe?
    /// First-run and Settings replay of the how-to tour (`AppTourView`).
    var showAppTour = false
    /// Set by Home's mic button: opens Ask already listening. Ask consumes
    /// it (sets it back to false) once it has started voice mode.
    var requestAskListening = false
    /// Opens Ask sheet directly (e.g. from Home Hero's Ask card).
    var showAsk = false
    /// Set once by `CoachMarksOverlay.finish()` the first time the tab
    /// coach marks finish, so `RootTabView` presents `TrialOfferView`.
    var showTrialOffer = false
    /// Consumed once by Home/Kids after a DEBUG `-SeedOpenScreen` launch.
    var pendingOpenScreen: SeedOpenScreen?
    /// Index into `CoachStep.all` while the tab-by-tab coach marks overlay
    /// (`CoachMarksOverlay`, shown by `RootTabView`) is active; `nil` the
    /// rest of the time. Set by `startCoachMarks()` once `AppTourView`'s
    /// "Why BrightDoor" cards finish.
    var coachStep: Int?
    /// Global (window) frames reported by `.coachAnchor(_:)` targets while
    /// the coach marks are showing, keyed by `CoachStep.id`.
    var coachFrames: [String: CGRect] = [:]

    /// Starts the tab-by-tab coach marks at the first step, switching to
    /// that step's tab right away so its spotlighted element has time to
    /// lay out before `CoachMarksOverlay` reveals its cutout.
    func startCoachMarks() {
        guard let first = CoachStep.all.first else { return }
        tab = first.tab
        coachStep = 0
    }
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
    case handoff
    case pdfExport = "pdf-export"
    case tour
}
