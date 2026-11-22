import Foundation

/// One entry in a child's "firsts and memories" photo journal — a moment worth
/// keeping that isn't tracked as a `MilestoneEntry` (no reminders list
/// backing it). Synced through `FamilySyncStore`, one record per memory,
/// the same pattern `JackTeethStore` uses.
struct MemoryEntry: Codable, Equatable, Identifiable, Sendable {
    var id: String
    /// Which kid this memory belongs to. Optional only so a memory logged
    /// before multi-kid support existed still decodes; `JackMemoryStore`
    /// migrates those to the family's first kid on load.
    var kidID: String?
    var title: String
    var date: Date
    var note: String

    static func create(kidID: String?, title: String, date: Date, note: String) -> MemoryEntry {
        MemoryEntry(id: UUID().uuidString, kidID: kidID, title: title, date: date, note: note)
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
