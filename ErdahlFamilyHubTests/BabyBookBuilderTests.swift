import XCTest
@testable import ErdahlFamilyHub

final class BabyBookBuilderTests: XCTestCase {
    private let birthdate = Date(timeIntervalSince1970: 1_700_000_000)

    private func milestone(_ id: String, date: Date, kind: MilestoneKind = .first, value: String = "First smile", note: String = "") -> MilestoneEntry {
        MilestoneEntry(id: id, kind: kind, date: date, includesTime: false, value: value, note: note, eventID: nil, weightPounds: nil)
    }

    private func memory(_ id: String, date: Date, title: String = "Beach trip", note: String = "") -> MemoryEntry {
        MemoryEntry(id: id, kidID: "kid-1", title: title, date: date, note: note)
    }

    func testEmptyWithNoMilestonesOrMemories() {
        let book = BabyBookBuilder.make(
            kidName: "Jack",
            birthday: birthdate,
            milestones: [],
            memories: [],
            hasPhoto: { _ in false },
            now: birthdate,
            calendar: .current
        )
        XCTAssertTrue(book.isEmpty)
        XCTAssertEqual(book.milestoneCount, 0)
        XCTAssertEqual(book.memoryCount, 0)
    }

    func testEntriesAreSortedOldestFirstAcrossBothSources() {
        let book = BabyBookBuilder.make(
            kidName: "Jack",
            birthday: birthdate,
            milestones: [milestone("m1", date: birthdate.addingTimeInterval(3 * 86400))],
            memories: [memory("mem1", date: birthdate.addingTimeInterval(1 * 86400))],
            hasPhoto: { _ in false },
            now: birthdate,
            calendar: .current
        )
        XCTAssertEqual(book.entries.map(\.id), ["memory-mem1", "milestone-m1"])
        XCTAssertEqual(book.milestoneCount, 1)
        XCTAssertEqual(book.memoryCount, 1)
    }

    func testMilestonePhotoKeyIsItsOwnIDAndMemoryPhotoKeyUsesPrefix() {
        let book = BabyBookBuilder.make(
            kidName: "Jack",
            birthday: birthdate,
            milestones: [milestone("m1", date: birthdate)],
            memories: [memory("mem1", date: birthdate.addingTimeInterval(60))],
            hasPhoto: { key in key == "m1" || key == JackMemoryPhotoKey.make(for: "mem1") },
            now: birthdate,
            calendar: .current
        )
        let milestoneEntry = book.entries.first { $0.id == "milestone-m1" }
        let memoryEntry = book.entries.first { $0.id == "memory-mem1" }
        XCTAssertEqual(milestoneEntry?.photoKey, "m1")
        XCTAssertEqual(memoryEntry?.photoKey, JackMemoryPhotoKey.make(for: "mem1"))
    }

    func testNoPhotoLeavesPhotoKeyNil() {
        let book = BabyBookBuilder.make(
            kidName: "Jack",
            birthday: birthdate,
            milestones: [milestone("m1", date: birthdate)],
            memories: [],
            hasPhoto: { _ in false },
            now: birthdate,
            calendar: .current
        )
        XCTAssertNil(book.entries.first?.photoKey)
    }

    func testAgeLabelIsComputedFromBirthdayWhenAvailable() {
        let calendar = Calendar(identifier: .gregorian)
        let book = BabyBookBuilder.make(
            kidName: "Jack",
            birthday: birthdate,
            milestones: [milestone("m1", date: calendar.date(byAdding: .day, value: 14, to: birthdate)!)],
            memories: [],
            hasPhoto: { _ in false },
            now: birthdate,
            calendar: calendar
        )
        XCTAssertEqual(book.entries.first?.ageLabel, "2 wks")
    }

    func testAgeLabelShowsDaysUnderOneWeekInsteadOfRoundingUpToAWeek() {
        let calendar = Calendar(identifier: .gregorian)
        XCTAssertEqual(MilestoneNote.ageLabel(from: birthdate, to: birthdate, calendar: calendar), "Birth")
        XCTAssertEqual(
            MilestoneNote.ageLabel(from: birthdate, to: calendar.date(byAdding: .day, value: 1, to: birthdate)!, calendar: calendar),
            "1 day"
        )
        XCTAssertEqual(
            MilestoneNote.ageLabel(from: birthdate, to: calendar.date(byAdding: .day, value: 3, to: birthdate)!, calendar: calendar),
            "3 days"
        )
        XCTAssertEqual(
            MilestoneNote.ageLabel(from: birthdate, to: calendar.date(byAdding: .day, value: 7, to: birthdate)!, calendar: calendar),
            "1 wk"
        )
    }

    func testAgeLabelIsNilWithoutABirthday() {
        let book = BabyBookBuilder.make(
            kidName: "Jack",
            birthday: nil,
            milestones: [milestone("m1", date: birthdate)],
            memories: [],
            hasPhoto: { _ in false },
            now: birthdate,
            calendar: .current
        )
        XCTAssertNil(book.entries.first?.ageLabel)
    }

    func testMilestoneValueFallsBackToKindTitleWhenBlank() {
        let book = BabyBookBuilder.make(
            kidName: "Jack",
            birthday: birthdate,
            milestones: [milestone("m1", date: birthdate, kind: .first, value: "")],
            memories: [],
            hasPhoto: { _ in false },
            now: birthdate,
            calendar: .current
        )
        XCTAssertEqual(book.entries.first?.value, "First")
    }
}
