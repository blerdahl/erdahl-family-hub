import Foundation

/// One entry in Jack's "firsts and memories" photo journal — a moment worth
/// keeping that isn't tracked as a `MilestoneEntry` (no reminders list
/// backing it). Synced through `FamilySyncStore`, one record per memory,
/// the same pattern `JackTeethStore` uses.
struct MemoryEntry: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var title: String
    var date: Date
    var note: String

    static func create(title: String, date: Date, note: String) -> MemoryEntry {
        MemoryEntry(id: UUID().uuidString, title: title, date: date, note: note)
    }

    var dateLabel: String {
        date.formatted(date: .abbreviated, time: .omitted)
    }
}

/// Memory photos reuse `MilestonePhotoStore`'s `MilestonePhoto` CloudKit
/// record type and local cache rather than a new record type — a memory's
/// photo key is just its id with a prefix that can never collide with a
/// Reminders identifier (what milestone photos are keyed by).
enum JackMemoryPhotoKey {
    private static let prefix = "memory-"

    static func make(for memoryID: String) -> String {
        "\(prefix)\(memoryID)"
    }
}
