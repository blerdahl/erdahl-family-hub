import Foundation

/// Folds Huckleberry-imported events into BrightDoor's native log without
/// duplicating an event that already exists in both places — once when the
/// same record syncs to both (shared id), and once when the same feed,
/// sleep, or diaper gets logged by hand in both apps within a couple of
/// minutes of each other.
enum JackEventMerge {
    static let duplicateWindow: TimeInterval = 120

    /// `huckleberry` entries that don't match a `native` entry are kept
    /// alongside every `native` entry; a matching Huckleberry entry is
    /// dropped in favor of the native one.
    static func merge<Event: Identifiable>(
        huckleberry: [Event],
        native: [Event],
        start: (Event) -> Date,
        sameKind: (Event, Event) -> Bool
    ) -> [Event] {
        let imported = huckleberry.filter { candidate in
            !native.contains { existing in
                existing.id == candidate.id
                    || (sameKind(existing, candidate)
                        && abs(start(existing).timeIntervalSince(start(candidate))) <= duplicateWindow)
            }
        }
        return imported + native
    }
}
