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

    /// Resetting after a handful of turns keeps the session's context (and
    /// the facts block repeated on every prompt) from growing without limit.
    private static let maxTurnsPerSession = 6

    private var session: LanguageModelSession?
    private var sessionFamily: AskFamilyContext?
    private var turnCount = 0

    /// Creates (or reuses) the session and warms it up as soon as Ask
    /// appears, so the first real question doesn't pay the model's load
    /// time on top of generation.
    func prewarm(family: AskFamilyContext) {
        activeSession(for: family).prewarm()
    }

    /// `facts` is a short block of real household data the caller already
    /// gathered (see `AskDailyBrief.modelFacts`) — sent ahead of the raw
    /// question so most read-only questions don't need a tool-call round
    /// trip. `prompt` stays available on its own for the command-parser
    /// fallback in `catch`.
    func respond(to prompt: String, family: AskFamilyContext, facts: String, update: @escaping @MainActor (String) -> Void) async {
        let session = activeSession(for: family)
        AskToolHost.current?.currentQuestion = prompt
        turnCount += 1
        do {
            let options = GenerationOptions(maximumResponseTokens: 120)
            let stream = session.streamResponse(to: "\(facts)\n\nQuestion: \(prompt)", options: options)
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
                turnCount = 0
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

    private func activeSession(for family: AskFamilyContext) -> LanguageModelSession {
        if let existing = session, sessionFamily == family, turnCount < Self.maxTurnsPerSession {
            return existing
        }
        let next = makeSession(family: family)
        session = next
        sessionFamily = family
        turnCount = 0
        return next
    }

    private func makeSession(family: AskFamilyContext) -> LanguageModelSession {
        let adultNames = family.adults.map(\.name).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return LanguageModelSession(
            tools: [
                AddTaskTool(adultNames: adultNames),
                AddGroceryTool(),
                LogFeedTool(),
                LogDiaperTool(),
                StartSleepTool(),
                StopSleepTool(),
                AddReminderTool(),
                AddEventTool()
            ],
            instructions: """
                You help this family. Be brief and warm.
                Answer in 1-2 short sentences, using only the facts given
                with the question — say you don't know rather than guessing.
                The facts list every child in the family, one "Kid" line
                each. Use the child the question names. When it names none,
                answer for every child, one short clause each.
                Use a tool only to log or add something (a task, a grocery,
                a feed, a diaper, sleep, a reminder, or an event); never to
                look things up.
                Don't give medical, dosing, feeding-amount, or diagnosis
                advice; suggest the pediatrician, or 911 for emergencies.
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
private struct LogFeedTool: Tool {
    let name = "log_feed"
    let description = "Log a feed for one child right now. Amount in ounces is optional. If the user didn't name the child, leave the name empty; the app asks which child when there are several."
    let includesSchemaInInstructions = true

    @Generable
    struct Arguments {
        @Guide(description: "Amount in ounces, if known")
        var amountOz: Double?
        @Guide(description: "The child's name exactly as the user said it, or empty if they didn't name a child")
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
    let description = "Log a diaper change for one child right now. Kind is wet, dirty, or both. If the user didn't name the child, leave the name empty; the app asks which child when there are several."
    let includesSchemaInInstructions = true

    @Generable
    struct Arguments {
        @Guide(description: "wet, dirty, or both")
        var kind: String?
        @Guide(description: "The child's name exactly as the user said it, or empty if they didn't name a child")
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
    let description = "Start a sleep or nap timer for one child right now. If the user didn't name the child, leave the name empty; the app asks which child when there are several."
    let includesSchemaInInstructions = true

    @Generable
    struct Arguments {
        @Guide(description: "The child's name exactly as the user said it, or empty if they didn't name a child")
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
    let description = "Stop or end one child's current sleep, if one is running. If the user didn't name the child, leave the name empty; the app asks which child when there are several."
    let includesSchemaInInstructions = true

    @Generable
    struct Arguments {
        @Guide(description: "The child's name exactly as the user said it, or empty if they didn't name a child")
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
