import Foundation

/// A smart-add line split into a title and when it happens.
struct EventQuickEntry: Equatable {
    var title: String
    var start: Date
    /// Whether the text named a specific time ("tomorrow at 3pm") rather
    /// than just a day ("tomorrow"), so the Schedule smart-add preview can
    /// show a time only when one was actually said.
    var hasTime: Bool
}

/// Parses one free-text line for Schedule's smart-add ("Dentist tomorrow at
/// 3pm") into a title and a start date/time, reusing the same on-device,
/// no-network date detector Ask already uses (`AskDateParser`) so a date
/// phrase resolves the same way in both places.
enum EventQuickEntryParser {
    static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> EventQuickEntry? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let match = AskDateParser.firstDate(in: trimmed) else {
            // No date phrase found: keep the whole line as the title and
            // default to an hour from now, the same fallback `EventDraft.create`
            // uses for a same-day event, so smart-add never blocks the user.
            let start = calendar.date(byAdding: .hour, value: 1, to: now) ?? now
            return EventQuickEntry(title: trimmed, start: start, hasTime: false)
        }
        let title = AskDateParser.title(removing: match, from: trimmed)
        return EventQuickEntry(title: title.isEmpty ? trimmed : title, start: match.date, hasTime: match.hasTime)
    }
}
