import ActivityKit
import AppIntents

struct AddGroceryIntent: AppIntent {
    static var title: LocalizedStringResource = "Add to Groceries and Household Goods"
    static var description = IntentDescription("Adds an item to the Groceries and household goods list and skips duplicates.")
    static var openAppWhenRun = false

    @Parameter(
        title: "Item",
        requestValueDialog: IntentDialog("What do you want to add to groceries?")
    )
    var item: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$item) to groceries")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let message = try await ShortcutActions.addGrocery(title: item)
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

/// Whose overdue tasks to read. An `AppEnum` so one App Shortcut phrase
/// ("What's overdue for me in BrightDoor") can carry it — App Shortcut
/// phrases may only use a single AppEnum/AppEntity parameter.
enum OverdueScope: String, AppEnum {
    case everyone
    case me

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Whose Tasks"
    static var caseDisplayRepresentations: [OverdueScope: DisplayRepresentation] = [
        .everyone: DisplayRepresentation(title: "Everyone", synonyms: ["Everybody", "The family", "Us"]),
        .me: DisplayRepresentation(title: "Me", synonyms: ["Mine", "Myself"])
    ]
}

/// One App Shortcut covers both "What's overdue" and "What's overdue for
/// me" (via `scope`), which keeps the app at Apple's 10-App-Shortcut limit.
/// `onlyMine` stays so Shortcuts the family already built keep working.
struct WhatsOverdueIntent: AppIntent {
    static var title: LocalizedStringResource = "What's Overdue"
    static var description = IntentDescription("Reads overdue house tasks. Choose Me (or turn on Only Mine) to limit them to Who am I.")
    static var openAppWhenRun = false

    @Parameter(title: "For", default: .everyone)
    var scope: OverdueScope

    @Parameter(title: "Only Mine", default: false)
    var onlyMine: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("What's overdue for \(\.$scope)") {
            \.$onlyMine
        }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let message = try await ShortcutActions.overdueMessage(onlyMine: onlyMine || scope == .me)
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

/// Kept as a regular intent (Shortcuts app, Action Button) for anything
/// already built on it; its spoken phrase now lives on `WhatsOverdueIntent`.
struct MyOverdueIntent: AppIntent {
    static var title: LocalizedStringResource = "What's Overdue for Me"
    static var description = IntentDescription("Reads overdue house tasks assigned to the person chosen under Who am I.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let message = try await ShortcutActions.overdueMessage(onlyMine: true)
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

struct AddTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Add a Task"
    static var description = IntentDescription("Adds a task to the house list.")
    static var openAppWhenRun = false

    @Parameter(
        title: "Task",
        requestValueDialog: IntentDialog("What's the task?")
    )
    var task: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$task)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let message = try await ShortcutActions.addTask(title: task, assignee: nil)
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

/// "Add to Costco in BrightDoor" — targets a user-created list by name (see
/// `FamilyListEntity`/`FamilyListEntityQuery`), distinct from
/// `AddGroceryIntent`'s fixed Groceries bucket. App Shortcut phrases may
/// only carry one parameter, so the spoken phrase names the list and Siri
/// then asks for the item.
struct AddToListIntent: AppIntent {
    static var title: LocalizedStringResource = "Add to a List"
    static var description = IntentDescription("Adds an item to one of your BrightDoor lists and skips obvious duplicates.")
    static var openAppWhenRun = false

    @Parameter(
        title: "List",
        requestValueDialog: IntentDialog("Which list?")
    )
    var list: FamilyListEntity

    @Parameter(
        title: "Item",
        requestValueDialog: IntentDialog("What should I add?")
    )
    var item: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$item) to \(\.$list)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let message = try await ShortcutActions.addToCustomList(title: item, listName: list.name)
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

struct LastFeedIntent: AppIntent {
    static var title: LocalizedStringResource = "When Was the Last Feed"
    static var description = IntentDescription("Reads the latest feed for the selected child, or a chosen child. Uses the same feeds the Kids tab shows.")
    static var openAppWhenRun = false

    /// Nil uses the kid selected in BrightDoor.
    @Parameter(title: "Child", requestValueDialog: IntentDialog("Which child?"))
    var child: ChildEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("When was the last feed") {
            \.$child
        }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let message = await ShortcutActions.lastFeedMessage(childID: child?.id)
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

/// Starts sleep. Separate from the widget's toggle so saying "start sleep"
/// never wakes a child who is already asleep.
struct StartSleepIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Sleep"
    static var description = IntentDescription("Starts sleep for the selected child, or a chosen child. If that child is already asleep, says so and does not log another start.")
    static var openAppWhenRun = false

    @Parameter(title: "Child", requestValueDialog: IntentDialog("Which child?"))
    var child: ChildEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Start sleep") {
            \.$child
        }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = await BrightDoorSleepLogging.perform(child: child, command: .start)
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

/// Ends sleep. Separate from the widget's toggle so saying "wake" or
/// "stop sleep" never starts a nap.
struct StopSleepIntent: AppIntent {
    static var title: LocalizedStringResource = "Stop Sleep"
    static var description = IntentDescription("Ends sleep for the selected child, or a chosen child. If that child is not asleep, says so and does not start sleep.")
    static var openAppWhenRun = false

    @Parameter(title: "Child", requestValueDialog: IntentDialog("Which child?"))
    var child: ChildEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Stop sleep") {
            \.$child
        }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = await BrightDoorSleepLogging.perform(child: child, command: .stop)
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

struct ErdahlShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddGroceryIntent(),
            phrases: [
                "Add to groceries in \(.applicationName)",
                "Add to groceries with \(.applicationName)",
                "Add to the grocery list in \(.applicationName)",
                "Add to groceries and household goods in \(.applicationName)"
            ],
            shortTitle: "Add to Groceries & Home",
            systemImageName: "cart.badge.plus"
        )
        AppShortcut(
            intent: WhatsOverdueIntent(),
            phrases: [
                "What's overdue in \(.applicationName)",
                "What is overdue in \(.applicationName)",
                "What's overdue with \(.applicationName)",
                "What's overdue for \(\.$scope) in \(.applicationName)",
                "What is overdue for \(\.$scope) in \(.applicationName)"
            ],
            shortTitle: "What's Overdue",
            systemImageName: "exclamationmark.circle"
        )
        AppShortcut(
            intent: AddToListIntent(),
            phrases: [
                "Add to a list in \(.applicationName)",
                "Add to a list with \(.applicationName)",
                "Add to \(\.$list) in \(.applicationName)",
                "Add to my \(\.$list) list in \(.applicationName)",
                "Add something to \(\.$list) in \(.applicationName)"
            ],
            shortTitle: "Add to a List",
            systemImageName: "list.bullet"
        )
        AppShortcut(
            intent: AddTaskIntent(),
            phrases: [
                "Add a task in \(.applicationName)",
                "Add a task to the house list in \(.applicationName)"
            ],
            shortTitle: "Add a Task",
            systemImageName: "checklist"
        )
        AppShortcut(
            intent: LastFeedIntent(),
            phrases: [
                "When did the baby last eat in \(.applicationName)",
                "When was the last feed in \(.applicationName)"
            ],
            shortTitle: "Last Feed",
            systemImageName: "fork.knife"
        )
        AppShortcut(
            intent: LogFeedIntent(),
            phrases: [
                "Log a feed in \(.applicationName)"
            ],
            shortTitle: "Log a Feed",
            systemImageName: "fork.knife"
        )
        AppShortcut(
            intent: LogDiaperIntent(),
            phrases: [
                "Log a diaper in \(.applicationName)",
                "Log a \(\.$kind) diaper in \(.applicationName)"
            ],
            shortTitle: "Log a Diaper",
            systemImageName: "drop.fill"
        )
        AppShortcut(
            intent: StartSleepIntent(),
            phrases: [
                "Start sleep in \(.applicationName)",
                "Start a nap in \(.applicationName)"
            ],
            shortTitle: "Start Sleep",
            systemImageName: "moon.zzz.fill"
        )
        AppShortcut(
            intent: StopSleepIntent(),
            phrases: [
                "Stop sleep in \(.applicationName)",
                "Wake the baby in \(.applicationName)",
                "End sleep in \(.applicationName)"
            ],
            shortTitle: "Stop Sleep",
            systemImageName: "sun.max.fill"
        )
        AppShortcut(
            intent: StartStopSleepIntent(),
            phrases: [
                "Start or stop sleep in \(.applicationName)",
                "Toggle sleep in \(.applicationName)"
            ],
            shortTitle: "Start or Stop Sleep",
            systemImageName: "moon.zzz"
        )
    }
}

@available(iOS 17.2, *)
extension StartSleepIntent: LiveActivityIntent {}

@available(iOS 17.2, *)
extension StopSleepIntent: LiveActivityIntent {}

