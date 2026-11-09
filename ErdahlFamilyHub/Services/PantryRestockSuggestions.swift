import Foundation

#if canImport(FoundationModels)
import FoundationModels
#endif

/// One suggested restock: the pantry item and why it was surfaced.
struct PantryRestockSuggestion: Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var reason: String
}

/// Why a pantry item was suggested for restocking. The on-device model only
/// ever reorders candidates found this way — it never invents a reason —
/// so a guardrail violation or a missing model can't surface something
/// that isn't actually low or expiring.
enum PantryRestockReason: Equatable, Sendable {
    case expired
    case expiring
    case low

    var label: String {
        switch self {
        case .expired: return "Expired"
        case .expiring: return "Use soon"
        case .low: return "Running low"
        }
    }
}

/// Where a batch of restock suggestions came from, shown as a small caption
/// the same way `MealIdeaSource` is for meal ideas.
enum PantryRestockSource: Equatable, Sendable {
    case onDeviceModel
    case builtIn
}

/// Builds "Restock soon" suggestions for the Pantry tab: Apple's on-device
/// model orders them when it's ready, otherwise a deterministic ranking by
/// urgency. Nothing here uses the network.
@MainActor
enum PantryRestockSuggestions {
    static let suggestionCount = 6

    /// How long the on-device model gets before falling back, so a hang in
    /// `session.respond` (a known early-FoundationModels failure mode) can't
    /// leave the caller's loading flag stuck forever and suppress the
    /// deterministic ranking that would otherwise have shown something.
    static let modelTimeoutSeconds: UInt64 = 4

    static func make(pantryItems: [ReminderItem], limit: Int = suggestionCount) async -> (suggestions: [PantryRestockSuggestion], source: PantryRestockSource) {
        let candidates = PantryRestockBook.candidates(from: pantryItems)
        guard !candidates.isEmpty else { return ([], .builtIn) }

        if let ordered = await orderWithTimeout(candidates: candidates, limit: limit) {
            return (ordered, .onDeviceModel)
        }
        return (PantryRestockBook.rank(candidates, limit: limit), .builtIn)
    }

    /// Races the on-device model against a timeout. Unlike a `TaskGroup`
    /// race (which still waits for a stuck child task to finish before
    /// returning), this resumes as soon as whichever finishes first, and
    /// simply abandons a still-hanging model call rather than waiting on it.
    private static func orderWithTimeout(candidates: [PantryRestockBook.Candidate], limit: Int) async -> [PantryRestockSuggestion]? {
        await withCheckedContinuation { (continuation: CheckedContinuation<[PantryRestockSuggestion]?, Never>) in
            let resumer = RestockTimeoutResumer(continuation: continuation)
            let modelTask = Task {
                let result = await PantryRestockModel.order(candidates: candidates, limit: limit)
                resumer.resume(with: result)
            }
            Task {
                try? await Task.sleep(nanoseconds: modelTimeoutSeconds * 1_000_000_000)
                modelTask.cancel()
                resumer.resume(with: nil)
            }
        }
    }
}

/// Guards a `orderWithTimeout` continuation so it's resumed exactly once,
/// since the model call and the timeout timer can each finish first.
private final class RestockTimeoutResumer: @unchecked Sendable {
    private let lock = NSLock()
    private var didResume = false
    private let continuation: CheckedContinuation<[PantryRestockSuggestion]?, Never>

    init(continuation: CheckedContinuation<[PantryRestockSuggestion]?, Never>) {
        self.continuation = continuation
    }

    func resume(with value: [PantryRestockSuggestion]?) {
        lock.lock()
        defer { lock.unlock() }
        guard !didResume else { return }
        didResume = true
        continuation.resume(returning: value)
    }
}

/// Deterministic fallback: expired items first, then soon-to-expire (soonest
/// use-by first), then everything else marked low, in pantry order within
/// each group. Used when the on-device model is off, unready, or errors.
enum PantryRestockBook {
    struct Candidate: Equatable, Sendable {
        var name: String
        var dueDate: Date?
        var reason: PantryRestockReason
    }

    static func candidates(from items: [ReminderItem]) -> [Candidate] {
        items.filter { !$0.isCompleted }.compactMap { item in
            if let due = item.dueDate {
                switch UseByStatus.evaluate(due) {
                case .expired:
                    return Candidate(name: item.displayTitle, dueDate: due, reason: .expired)
                case .soon:
                    return Candidate(name: item.displayTitle, dueDate: due, reason: .expiring)
                case .ok:
                    break
                }
            }
            if PantryTag.isLow(in: item.notes) {
                return Candidate(name: item.displayTitle, dueDate: item.dueDate, reason: .low)
            }
            return nil
        }
    }

    static func rank(_ candidates: [Candidate], limit: Int) -> [PantryRestockSuggestion] {
        let ordered = candidates.sorted { lhs, rhs in
            let lhsRank = priority(of: lhs.reason)
            let rhsRank = priority(of: rhs.reason)
            if lhsRank != rhsRank { return lhsRank < rhsRank }
            return (lhs.dueDate ?? .distantFuture) < (rhs.dueDate ?? .distantFuture)
        }
        return ordered.prefix(limit).map {
            PantryRestockSuggestion(name: $0.name, reason: $0.reason.label)
        }
    }

    private static func priority(of reason: PantryRestockReason) -> Int {
        switch reason {
        case .expired: return 0
        case .expiring: return 1
        case .low: return 2
        }
    }
}

/// Wraps Apple's FoundationModels framework. Returns nil whenever the model
/// isn't usable so the caller falls back to the built-in ranking.
@MainActor
enum PantryRestockModel {
    static func order(candidates: [PantryRestockBook.Candidate], limit: Int) async -> [PantryRestockSuggestion]? {
        #if canImport(FoundationModels)
        guard #available(iOS 26, *) else { return nil }
        return await PantryRestockModelSession.order(candidates: candidates, limit: limit)
        #else
        return nil
        #endif
    }
}

#if canImport(FoundationModels)
@available(iOS 26, *)
@Generable
struct GeneratedRestockOrder: Equatable, Sendable {
    @Guide(description: "Item names from the provided list, most important to restock first. Only use the names given.")
    var orderedNames: [String]
}

@available(iOS 26, *)
@MainActor
enum PantryRestockModelSession {
    static func order(candidates: [PantryRestockBook.Candidate], limit: Int) async -> [PantryRestockSuggestion]? {
        guard SystemLanguageModel.default.availability == .available else { return nil }
        guard !candidates.isEmpty else { return nil }
        let byName = Dictionary(candidates.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let lines = candidates.map { "\($0.name) (\($0.reason.label))" }
        let session = LanguageModelSession(instructions: """
            Order this family's pantry restock list, most urgent first.
            Expired items are most urgent, then items expiring soon, then items just marked low.
            Only use the exact item names given. Do not add or remove items.
            """)
        do {
            let response = try await session.respond(
                to: lines.joined(separator: "\n"),
                generating: GeneratedRestockOrder.self
            )
            let ordered = response.content.orderedNames.compactMap { byName[$0] }
            guard !ordered.isEmpty else { return nil }
            return ordered.prefix(limit).map {
                PantryRestockSuggestion(name: $0.name, reason: $0.reason.label)
            }
        } catch {
            return nil
        }
    }
}
#endif
