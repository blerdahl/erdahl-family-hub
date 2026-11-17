import Foundation
import FoundationModels

/// Availability for the on-device model. Older systems, and phones with the
/// model turned off, stay on the command parser.
@MainActor
enum AskAvailability {
    static var modelIsReady: Bool {
        guard #available(iOS 26, *) else { return false }
        return SystemLanguageModel.default.availability == .available
    }

    static var fallbackReason: String {
        guard #available(iOS 26, *) else {
            return "Turn on Apple Intelligence for full chat."
        }
        return AskModelSupport.fallbackReason
    }
}

@available(iOS 26, *)
@MainActor
enum AskModelSupport {
    static var fallbackReason: String {
        switch SystemLanguageModel.default.availability {
        case .available:
            return ""
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Turn on Apple Intelligence for full chat."
        case .unavailable(.deviceNotEligible):
            return "This phone can’t run full chat."
        case .unavailable(.modelNotReady):
            return "Full chat isn’t ready yet."
        @unknown default:
            return "Turn on Apple Intelligence for full chat."
        }
    }
}

/// Cleans package text into item names. Returns nil when the model isn’t used,
/// so the caller keeps the on-device text guess.
enum PantryTextCleanup {
    static func names(from lines: [String]) async -> [String]? {
        let text = lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        guard !text.isEmpty else { return nil }
        guard #available(iOS 26, *) else { return nil }
        return await PantryModelCleanup.names(from: text)
    }
}

@available(iOS 26, *)
@MainActor
enum PantryModelCleanup {
    static func names(from text: String) async -> [String]? {
        guard SystemLanguageModel.default.availability == .available else { return nil }
        let clipped = String(text.prefix(4000))
        let session = LanguageModelSession(instructions: """
            Turn package and shelf text into grocery item names.
            Reply with one item name per line.
            No bullets, quantities, or extra words.
            Skip nutrition facts, barcodes, and slogans.
            If nothing is a grocery item, reply with none.
            """)
        do {
            let response = try await session.respond(to: clipped)
            let names = parse(response.content)
            if names.isEmpty {
                return nil
            }
            return names
        } catch {
            return nil
        }
    }

    static func parse(_ reply: String) -> [String] {
        let folded = reply.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        if folded == "none" {
            return []
        }
        var names: [String] = []
        for raw in reply.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            while let first = line.first, "-•*0123456789.)".contains(first) {
                line.removeFirst()
                line = line.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if line.lowercased().hasPrefix("none") && line.count <= 5 {
                continue
            }
            guard line.count >= 2, line.count <= 80 else { continue }
            names.append(line)
            if names.count == 40 {
                break
            }
        }
        return names
    }
}

/// Chat session. Tools read the household through `AskToolHost` on the main actor.
///
/// Xcode 26.3 / iOS 26 SDK assumptions, isolated in this file:
/// - `SystemLanguageModel` is the on-device model. `.default.availability == .available` is the gate.
/// - `LanguageModelSession(tools:instructions:)` takes a string literal for instructions.
/// - `Tool.call` returns `String` (`Output: PromptRepresentable`).
/// - `streamResponse(to:)` yields values with a `content: String`.
/// - Failures are `LanguageModelSession.GenerationError`, including
///   `.guardrailViolation` and `.exceededContextWindowSize`.
@available(iOS 26, *)
@MainActor
final class AskModelChat {
    static let shared = AskModelChat()

    private var session: LanguageModelSession?
    private var sessionFamily: AskFamilyContext?

    func respond(to prompt: String, family: AskFamilyContext, update: @escaping @MainActor (String) -> Void) async {
        let session: LanguageModelSession
        if let existing = self.session, sessionFamily == family {
            session = existing
        } else {
            session = makeSession(family: family)
            self.session = session
            sessionFamily = family
        }
        do {
            let stream = session.streamResponse(to: prompt)
            var latest = ""
            for try await partial in stream {
                latest = partial.content
                update(latest)
            }
            if latest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                update("I don’t have an answer.")
            }
        } catch {
            let outcome = describe(error)
            if outcome.reset {
                self.session = nil
            }
            if outcome.tryCommand, let host = AskToolHost.current {
                let command = AskCommandParser.parse(prompt, family: family)
                if command != .unrecognized {
                    let text = await host.reply(to: command)
                    update(text)
                    return
                }
            }
            update(outcome.text)
        }
    }

    private func makeSession(family: AskFamilyContext) -> LanguageModelSession {
        let adultNames = family.adults.map(\.name).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let kidName = family.kidNames.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return LanguageModelSession(
            tools: [
                OpenTasksTool(adultNames: adultNames),
                AddTaskTool(adultNames: adultNames),
                AddGroceryTool(),
                ListGroceriesTool(),
                CheckPantryTool(),
                ScheduleTool(),
                JackSummaryTool(kidName: kidName),
                LogFeedTool(),
                LogDiaperTool(),
                StartSleepTool(),
                StopSleepTool(),
                AddReminderTool(),
                AddEventTool()
            ],
            instructions: """
                You help this family. Be brief and warm.
                Only state facts the tools return. If a tool has no data, say so.
                Do not invent tasks, groceries, pantry items, events, or a child's care.
                Use the adult and child names the tools mention.
                Use a tool for tasks, groceries, the pantry, the schedule, and the child.
                Also use a tool to log a feed, a diaper, or sleep, and to add a
                reminder or a calendar event — do these right away rather than
                just describing how to do them.
                Don't give medical, dosing, feeding-amount, or diagnosis
                advice; suggest contacting the pediatrician, or 911 for
                emergencies.
                Keep the answer to a few short sentences.
                """
        )
    }

    private func describe(_ error: Error) -> (text: String, reset: Bool, tryCommand: Bool) {
        guard let generation = error as? LanguageModelSession.GenerationError else {
            return ("Full chat isn’t available right now.", true, true)
        }
        switch generation {
        case .guardrailViolation:
            return ("I can’t help with that.", true, false)
        case .exceededContextWindowSize:
            return ("That chat got too long. Ask again.", true, true)
        default:
            return ("Full chat isn’t available right now.", true, true)
        }
    }
}

@available(iOS 26, *)
private struct OpenTasksTool: Tool {
    let name = "open_tasks"
    let description: String
    let includesSchemaInInstructions = true

    init(adultNames: [String]) {
        if adultNames.isEmpty {
            description = "Overdue and open household tasks. Person can be an adult's name, me, or empty."
        } else {
            description = "Overdue and open household tasks. Person can be \(adultNames.joined(separator: ", ")), me, or empty."
        }
    }

    @Generable
    struct Arguments {
        @Guide(description: "An adult's name, me, or empty for everyone")
        var person: String?
    }

    func call(arguments: Arguments) async throws -> String {
        let person = arguments.person
        guard let host = await AskToolHost.current else {
            return "Household data isn’t loaded."
        }
        return await host.openTasks(person: person)
    }
}

@available(iOS 26, *)
private struct AddTaskTool: Tool {
    let name = "add_task"
    let description: String
    let includesSchemaInInstructions = true

    init(adultNames: [String]) {
        if adultNames.isEmpty {
            description = "Add a household task. Assignee is optional: an adult's name, me, or empty."
        } else {
            description = "Add a household task. Assignee is optional: \(adultNames.joined(separator: ", ")), me, or empty."
        }
    }

    @Generable
    struct Arguments {
        @Guide(description: "The task title")
        var title: String
        @Guide(description: "An adult's name, me, or empty")
        var person: String?
    }

    func call(arguments: Arguments) async throws -> String {
        let title = arguments.title
        let person = arguments.person
        guard let host = await AskToolHost.current else {
            return "Household data isn’t loaded."
        }
        return await host.addTask(title: title, person: person)
    }
}

@available(iOS 26, *)
private struct AddGroceryTool: Tool {
    let name = "add_grocery"
    let description = "Add one grocery item. Skip it when the open list already has that item."
    let includesSchemaInInstructions = true

    @Generable
    struct Arguments {
        @Guide(description: "The grocery item")
        var title: String
    }

    func call(arguments: Arguments) async throws -> String {
        let title = arguments.title
        guard let host = await AskToolHost.current else {
            return "Household data isn’t loaded."
        }
        return await host.addGrocery(title: title)
    }
}

@available(iOS 26, *)
private struct ListGroceriesTool: Tool {
    let name = "list_groceries"
    let description = "List open grocery items."
    let includesSchemaInInstructions = true

    @Generable
    struct Arguments {
        @Guide(description: "Unused. Leave empty.")
        var note: String?
    }

    func call(arguments: Arguments) async throws -> String {
        _ = arguments.note
        guard let host = await AskToolHost.current else {
            return "Household data isn’t loaded."
        }
        return await host.listGroceries()
    }
}

@available(iOS 26, *)
private struct CheckPantryTool: Tool {
    let name = "check_pantry"
    let description = "Check the pantry. An empty query lists what is there."
    let includesSchemaInInstructions = true

    @Generable
    struct Arguments {
        @Guide(description: "Item to look up, or empty to list the pantry")
        var query: String?
    }

    func call(arguments: Arguments) async throws -> String {
        let query = arguments.query
        guard let host = await AskToolHost.current else {
            return "Household data isn’t loaded."
        }
        return await host.checkPantry(query: query)
    }
}

@available(iOS 26, *)
private struct ScheduleTool: Tool {
    let name = "get_schedule"
    let description = "Today’s events, or this week when scope is week."
    let includesSchemaInInstructions = true

    @Generable
    struct Arguments {
        @Guide(description: "today or week")
        var scope: String?
    }

    func call(arguments: Arguments) async throws -> String {
        let scope = arguments.scope
        guard let host = await AskToolHost.current else {
            return "Household data isn’t loaded."
        }
        return await host.scheduleReply(scope: scope)
    }
}

@available(iOS 26, *)
private struct JackSummaryTool: Tool {
    let name = "child_summary"
    let description: String
    let includesSchemaInInstructions = true

    init(kidName: String) {
        let name = kidName.isEmpty ? "The child" : kidName
        description = "\(name)’s latest summary: last feed, last diaper, and today’s counts."
    }

    @Generable
    struct Arguments {
        @Guide(description: "Unused. Leave empty.")
        var note: String?
    }

    func call(arguments: Arguments) async throws -> String {
        _ = arguments.note
        guard let host = await AskToolHost.current else {
            return "Household data isn’t loaded."
        }
        return await host.jackSummary()
    }
}

@available(iOS 26, *)
private struct LogFeedTool: Tool {
    let name = "log_feed"
    let description = "Log a feed for the child right now. Amount in ounces is optional."
    let includesSchemaInInstructions = true

    @Generable
    struct Arguments {
        @Guide(description: "Amount in ounces, if known")
        var amountOz: Double?
        @Guide(description: "The child's name, or empty for the currently selected child")
        var childName: String?
    }

    func call(arguments: Arguments) async throws -> String {
        guard let host = await AskToolHost.current else {
            return "Household data isn’t loaded."
        }
        return await host.logFeed(amountOz: arguments.amountOz, kidName: arguments.childName)
    }
}

@available(iOS 26, *)
private struct LogDiaperTool: Tool {
    let name = "log_diaper"
    let description = "Log a diaper change for the child right now. Kind is wet, dirty, or both."
    let includesSchemaInInstructions = true

    @Generable
    struct Arguments {
        @Guide(description: "wet, dirty, or both")
        var kind: String?
        @Guide(description: "The child's name, or empty for the currently selected child")
        var childName: String?
    }

    func call(arguments: Arguments) async throws -> String {
        guard let host = await AskToolHost.current else {
            return "Household data isn’t loaded."
        }
        return await host.logDiaper(kindText: arguments.kind, kidName: arguments.childName)
    }
}

@available(iOS 26, *)
private struct StartSleepTool: Tool {
    let name = "start_sleep"
    let description = "Start a sleep or nap timer for the child right now."
    let includesSchemaInInstructions = true

    @Generable
    struct Arguments {
        @Guide(description: "The child's name, or empty for the currently selected child")
        var childName: String?
    }

    func call(arguments: Arguments) async throws -> String {
        guard let host = await AskToolHost.current else {
            return "Household data isn’t loaded."
        }
        return await host.startSleep(kidName: arguments.childName)
    }
}

@available(iOS 26, *)
private struct StopSleepTool: Tool {
    let name = "stop_sleep"
    let description = "Stop or end the child's current sleep, if one is running."
    let includesSchemaInInstructions = true

    @Generable
    struct Arguments {
        @Guide(description: "The child's name, or empty for the currently selected child")
        var childName: String?
    }

    func call(arguments: Arguments) async throws -> String {
        guard let host = await AskToolHost.current else {
            return "Household data isn’t loaded."
        }
        return await host.stopSleep(kidName: arguments.childName)
    }
}

@available(iOS 26, *)
private struct AddReminderTool: Tool {
    let name = "add_reminder"
    let description = "Add a reminder with an optional due date and time, like \"pump at 3pm\" or \"call the pediatrician tomorrow\"."
    let includesSchemaInInstructions = true

    @Generable
    struct Arguments {
        @Guide(description: "What to be reminded about")
        var title: String
        @Guide(description: "When it's due, in plain English (e.g. \"tomorrow at 3pm\"), or empty for no due date")
        var when: String?
    }

    func call(arguments: Arguments) async throws -> String {
        guard let host = await AskToolHost.current else {
            return "Household data isn’t loaded."
        }
        let due = arguments.when.flatMap { AskDateParser.firstDate(in: $0)?.date }
        return await host.addReminder(title: arguments.title, due: due)
    }
}

@available(iOS 26, *)
private struct AddEventTool: Tool {
    let name = "add_event"
    let description = "Add a calendar event with a title and when it happens, like \"pediatrician tomorrow at 10am\"."
    let includesSchemaInInstructions = true

    @Generable
    struct Arguments {
        @Guide(description: "Event title")
        var title: String
        @Guide(description: "When it happens, in plain English (e.g. \"tomorrow at 3pm\", \"Thursday 10am\")")
        var when: String
    }

    func call(arguments: Arguments) async throws -> String {
        guard let host = await AskToolHost.current else {
            return "Household data isn’t loaded."
        }
        guard let match = AskDateParser.firstDate(in: arguments.when) else {
            return "Say when, like “tomorrow at 3pm.”"
        }
        return await host.addEvent(title: arguments.title, start: match.date)
    }
}
