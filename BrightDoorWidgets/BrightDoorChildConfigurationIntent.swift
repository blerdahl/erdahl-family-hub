import AppIntents
import WidgetKit

/// Configures which kid a BrightDoor widget (status, Sleep/Feed/Diaper
/// circular, or Quick Log) shows and logs for. Left unconfigured
/// (`child == nil`), the widget falls back to whichever kid is currently
/// selected in the app — see `BrightDoorWidgetStore.defaultChildID()` — so a
/// single-kid family never has to configure anything, and adding a widget
/// before picking a kid still shows something useful.
struct SelectChildIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Child"
    static var description = IntentDescription("Choose which child this widget shows and logs for.")

    @Parameter(title: "Child")
    var child: ChildEntity?

    init() {}

    init(child: ChildEntity?) {
        self.child = child
    }
}
