import Foundation

/// One stop in a baby book's chronological timeline — a milestone or a
/// memory, normalized to the same shape so `DataExportService.writeBabyBookPDF`
/// can lay both out as one combined, date-sorted list.
struct BabyBookEntry: Identifiable, Equatable, Sendable {
    enum Source: Equatable, Sendable { case milestone, memory }

    var id: String
    var source: Source
    var title: String
    var dateLabel: String
    var ageLabel: String?
    var value: String
    var note: String
    /// `MilestonePhotoStore` key for this entry's photo, if it has one —
    /// a milestone's own id, or `JackMemoryPhotoKey.make(for:)` for a memory.
    var photoKey: String?
    var date: Date
}

/// A kid's keepsake baby book: name, birthday, and every milestone/memory
/// logged for them, oldest first so it reads like a storybook. Built purely
/// from data the app already collects — no new data model, upload, or
/// subscription gate.
struct BabyBook: Equatable, Sendable {
    var kidName: String
    var birthday: Date?
    var generatedAt: Date
    var entries: [BabyBookEntry]

    var isEmpty: Bool { entries.isEmpty }
    var milestoneCount: Int { entries.filter { $0.source == .milestone }.count }
    var memoryCount: Int { entries.filter { $0.source == .memory }.count }
}

enum BabyBookBuilder {
    static func make(
        kidName: String,
        birthday: Date?,
        milestones: [MilestoneEntry],
        memories: [MemoryEntry],
        hasPhoto: (String) -> Bool,
        now: Date,
        calendar: Calendar
    ) -> BabyBook {
        var entries: [BabyBookEntry] = milestones.map { milestone in
            BabyBookEntry(
                id: "milestone-\(milestone.id)",
                source: .milestone,
                title: milestone.kind.title,
                dateLabel: milestone.dateLabel,
                ageLabel: birthday.flatMap { MilestoneNote.ageLabel(from: $0, to: milestone.date, calendar: calendar) },
                value: milestone.value.isEmpty ? milestone.kind.title : milestone.value,
                note: milestone.note,
                photoKey: hasPhoto(milestone.id) ? milestone.id : nil,
                date: milestone.date
            )
        }
        entries += memories.map { memory in
            let photoKey = JackMemoryPhotoKey.make(for: memory.id)
            return BabyBookEntry(
                id: "memory-\(memory.id)",
                source: .memory,
                title: memory.title.isEmpty ? "Memory" : memory.title,
                dateLabel: memory.dateLabel,
                ageLabel: birthday.flatMap { MilestoneNote.ageLabel(from: $0, to: memory.date, calendar: calendar) },
                value: "",
                note: memory.note,
                photoKey: hasPhoto(photoKey) ? photoKey : nil,
                date: memory.date
            )
        }
        entries.sort { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date < rhs.date }
            return lhs.id < rhs.id
        }
        return BabyBook(kidName: kidName, birthday: birthday, generatedAt: now, entries: entries)
    }
}
