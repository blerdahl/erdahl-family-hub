import AppIntents

enum ShortcutPerson: String, AppEnum {
    case ben
    case jordyn

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Person")

    static var caseDisplayRepresentations: [ShortcutPerson: DisplayRepresentation] = [
        .ben: DisplayRepresentation(title: "Ben"),
        .jordyn: DisplayRepresentation(title: "Jordyn")
    ]

    var person: HouseholdPerson {
        switch self {
        case .ben:
            return .ben
        case .jordyn:
            return .jordyn
        }
    }
}

struct AddGroceryIntent: AppIntent {
    static var title: LocalizedStringResource = "Add to Groceries"
    static var description = IntentDescription("Adds an item to the Groceries list and skips duplicates.")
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

struct WhatsOverdueIntent: AppIntent {
    static var title: LocalizedStringResource = "What's Overdue"
    static var description = IntentDescription("Reads overdue Erdahl House tasks. Turn on Only Mine to limit them to Who am I.")
    static var openAppWhenRun = false

    @Parameter(title: "Only Mine", default: false)
    var onlyMine: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("What's overdue")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let message = try await ShortcutActions.overdueMessage(onlyMine: onlyMine)
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

struct MyOverdueIntent: AppIntent {
    static var title: LocalizedStringResource = "What's Overdue for Me"
    static var description = IntentDescription("Reads overdue Erdahl House tasks assigned to the person chosen under Who am I.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let message = try await ShortcutActions.overdueMessage(onlyMine: true)
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

struct AddTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Add a Task"
    static var description = IntentDescription("Adds a task to the Erdahl House list. Assignee is optional.")
    static var openAppWhenRun = false

    @Parameter(
        title: "Task",
        requestValueDialog: IntentDialog("What's the task?")
    )
    var task: String

    @Parameter(title: "Assignee")
    var assignee: ShortcutPerson?

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$task)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let message = try await ShortcutActions.addTask(title: task, assignee: assignee?.person)
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

struct LastFeedIntent: AppIntent {
    static var title: LocalizedStringResource = "When Did Jack Last Eat"
    static var description = IntentDescription("Reads Jack’s last feed from the latest Huckleberry summary on this iPhone.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let message = await ShortcutActions.lastFeedMessage()
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

struct ErdahlShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddGroceryIntent(),
            phrases: [
                "Add to groceries in \(.applicationName)",
                "Add to groceries with \(.applicationName)",
                "Add to the grocery list in \(.applicationName)"
            ],
            shortTitle: "Add to Groceries",
            systemImageName: "cart.badge.plus"
        )
        AppShortcut(
            intent: WhatsOverdueIntent(),
            phrases: [
                "What's overdue in \(.applicationName)",
                "What is overdue in \(.applicationName)",
                "What's overdue with \(.applicationName)"
            ],
            shortTitle: "What's Overdue",
            systemImageName: "exclamationmark.circle"
        )
        AppShortcut(
            intent: MyOverdueIntent(),
            phrases: [
                "What's overdue for me in \(.applicationName)",
                "What is overdue for me in \(.applicationName)"
            ],
            shortTitle: "What's Overdue for Me",
            systemImageName: "person.crop.circle.badge.exclamationmark"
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
            intent: AddTaskIntent(),
            phrases: [
                "Add a task for \(\.$assignee) in \(.applicationName)",
                "Add a house task for \(\.$assignee) in \(.applicationName)"
            ],
            shortTitle: "Add a Task for Someone",
            systemImageName: "person.badge.plus"
        )
        AppShortcut(
            intent: LastFeedIntent(),
            phrases: [
                "When did Jack last eat in \(.applicationName)",
                "When did Jack last eat with \(.applicationName)"
            ],
            shortTitle: "When Did Jack Last Eat",
            systemImageName: "fork.knife"
        )
    }
}
