import AppIntents

/// Read-only status check: "How's the baby doing" — today's feed count and
/// last feed, today's sleep total, the last diaper, and who's on duty.
/// Lives in the app target only (not `Shared/`), since it never needs to
/// run from the widget extension the way the logging intents do.
struct HowsBabyDoingIntent: AppIntent {
    static var title: LocalizedStringResource = "How's the Baby Doing"
    static var description = IntentDescription("Reads today's feeds, sleep, and last diaper for the selected child, or a chosen child, plus who's on duty.")
    static var openAppWhenRun = false

    /// Nil uses the kid selected in BrightDoor.
    @Parameter(title: "Child", requestValueDialog: IntentDialog("Which child?"))
    var child: ChildEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("How's the baby doing") {
            \.$child
        }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let message = await ShortcutActions.babyStatusMessage(childID: child?.id)
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

/// Read-only: "What's on the grocery list" — count plus the first few
/// items, from the same Groceries Reminders list the Groceries tab shows.
struct GroceryListIntent: AppIntent {
    static var title: LocalizedStringResource = "What's on the Grocery List"
    static var description = IntentDescription("Reads how many items are on the Groceries and household goods list and names the first few.")
    static var openAppWhenRun = false

    static var parameterSummary: some ParameterSummary {
        Summary("What's on the grocery list")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let message = await ShortcutActions.groceryListMessage()
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}
