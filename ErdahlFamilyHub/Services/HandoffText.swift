import Foundation
import FoundationModels

/// Turns a `HandoffSnapshot` into a friendly 3-line summary for the "Hand
/// off" card: on-device Foundation Models when available, the same guard
/// `AskAvailability` uses for Ask, else a plain-text template.
@MainActor
enum HandoffSummaryText {
    static func generate(for snapshot: HandoffSnapshot) async -> String {
        if #available(iOS 26, *), AskAvailability.modelIsReady,
           let generated = await generateWithTimeout(for: snapshot) {
            return generated
        }
        return template(for: snapshot)
    }

    /// Same guard as `MealIdeas`/`PantryRestockSuggestions`: a slow or stuck
    /// on-device model can't leave the Hand off card spinning — after this
    /// long the plain template shows instead.
    static let modelTimeoutSeconds: UInt64 = 8

    @available(iOS 26, *)
    private static func generateWithTimeout(for snapshot: HandoffSnapshot) async -> String? {
        await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            let resumer = HandoffTimeoutResumer(continuation: continuation)
            let modelTask = Task {
                let result = await HandoffModelText.generate(for: snapshot)
                resumer.resume(with: result)
            }
            Task {
                try? await Task.sleep(nanoseconds: modelTimeoutSeconds * 1_000_000_000)
                modelTask.cancel()
                resumer.resume(with: nil)
            }
        }
    }

    /// Plain-language facts, newline-separated, with no invented numbers —
    /// fed to the model as the prompt, and reused to build the template.
    static func facts(for snapshot: HandoffSnapshot) -> [String] {
        var lines: [String] = []
        let hours = Int(snapshot.windowHours.rounded())

        if let feed = snapshot.lastFeed {
            lines.append("Last feed: \(feed.title) at \(feed.timeLabel) (\(feed.ago)).")
        } else {
            lines.append("No feed logged in the last \(hours)h.")
        }

        if let sleep = snapshot.lastSleep {
            lines.append("Last sleep: \(sleep.title), started \(sleep.timeLabel) (\(sleep.ago)).")
        } else {
            lines.append("No sleep logged in the last \(hours)h.")
        }

        if let diaper = snapshot.lastDiaper {
            lines.append("Last diaper: \(diaper.title) at \(diaper.timeLabel) (\(diaper.ago)).")
        } else {
            lines.append("No diaper logged in the last \(hours)h.")
        }

        if let nextFeed = snapshot.nextFeed {
            lines.append("Next feed estimated around \(nextFeed.timeText).")
        }

        if let nextNap = snapshot.nextNap {
            lines.append("Next nap estimated around \(nextNap.rangeText).")
        }

        if snapshot.dosesGiven.isEmpty {
            lines.append("No medicine given in the last \(hours)h.")
        } else {
            for dose in snapshot.dosesGiven {
                lines.append("Gave \(dose.name) (\(dose.amount)) at \(dose.timeLabel).")
            }
        }
        for next in snapshot.nextDoses {
            lines.append("Next \(next.name) dose is OK at \(next.timeLabel)\(next.isReady ? " (already OK)" : "").")
        }

        if snapshot.todosDueToday.isEmpty {
            lines.append("Nothing due today.")
        } else {
            let titles = snapshot.todosDueToday.prefix(6).map(\.displayTitle).joined(separator: ", ")
            lines.append("Due today: \(titles).")
        }

        return lines
    }

    /// Deterministic 3-line fallback used when the on-device model isn't
    /// available, or declines to answer.
    static func template(for snapshot: HandoffSnapshot) -> String {
        let hours = Int(snapshot.windowHours.rounded())
        let name = snapshot.childName.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank ?? "Baby"

        var line1 = "\(name), last \(hours)h: "
        var care: [String] = []
        if let feed = snapshot.lastFeed {
            care.append("fed \(feed.ago.lowercased())")
        }
        if let sleep = snapshot.lastSleep {
            care.append("slept \(sleep.ago.lowercased())")
        }
        if let diaper = snapshot.lastDiaper {
            care.append("diaper \(diaper.ago.lowercased())")
        }
        line1 += care.isEmpty ? "nothing logged yet." : care.joined(separator: ", ") + "."

        var line2 = ""
        if let nextFeed = snapshot.nextFeed {
            line2 += "Next feed ~\(nextFeed.timeText). "
        }
        if let nextNap = snapshot.nextNap {
            line2 += "Next nap ~\(nextNap.rangeText). "
        }
        if snapshot.dosesGiven.isEmpty {
            line2 += "No meds given."
        } else {
            let doseText = snapshot.dosesGiven.map { "\($0.name) at \($0.timeLabel)" }.joined(separator: ", ")
            line2 += "Gave \(doseText)."
            if let next = snapshot.nextDoses.first {
                line2 += " Next dose OK at \(next.timeLabel)."
            }
        }
        if line2.isEmpty {
            line2 = "Nothing else to report."
        }

        let line3: String
        if snapshot.todosDueToday.isEmpty {
            line3 = "Nothing due today 🎉"
        } else {
            let titles = snapshot.todosDueToday.prefix(4).map(\.displayTitle).joined(separator: ", ")
            line3 = "Due today: \(titles)."
        }

        return [line1, line2, line3].joined(separator: "\n")
    }
}

@available(iOS 26, *)
@MainActor
private enum HandoffModelText {
    static func generate(for snapshot: HandoffSnapshot) async -> String? {
        guard SystemLanguageModel.default.availability == .available else { return nil }
        let facts = HandoffSummaryText.facts(for: snapshot).joined(separator: "\n")
        let session = LanguageModelSession(instructions: """
            Write a friendly handoff note for a parent taking over childcare.
            Use only the facts given below. Never invent a time, amount, or task.
            Reply with exactly 3 short lines, no greeting, no bullets, no headings.
            """)
        do {
            let response = try await session.respond(to: facts)
            let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        } catch {
            return nil
        }
    }
}

/// Resumes `generateWithTimeout`'s continuation exactly once, whichever of
/// the model call and the timer finishes first.
private final class HandoffTimeoutResumer: @unchecked Sendable {
    private let lock = NSLock()
    private var didResume = false
    private let continuation: CheckedContinuation<String?, Never>

    init(continuation: CheckedContinuation<String?, Never>) {
        self.continuation = continuation
    }

    func resume(with value: String?) {
        lock.lock()
        defer { lock.unlock() }
        guard !didResume else { return }
        didResume = true
        continuation.resume(returning: value)
    }
}
