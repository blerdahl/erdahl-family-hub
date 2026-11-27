import XCTest
@testable import ErdahlFamilyHub

final class ChoreBoardTests: XCTestCase {
    private let adults = FamilyProfile.testFamily.adults
    private let kids = FamilyProfile.testFamily.kids
    private var alex: HouseholdPerson { .seededBen }
    private var sam: HouseholdPerson { .seededJordyn }
    private var maxID: String { FamilyProfile.seededJackKidID }

    private func chore(
        id: String,
        title: String,
        assignee: HouseholdPerson? = nil,
        kidID: String? = nil,
        completed: Bool = false,
        due: Date? = nil,
        dueHasTime: Bool = false,
        completedAt: Date? = nil,
        alternates: Bool = false,
        starValue: Int = 1
    ) -> ReminderItem {
        var notes = "Chore-ID: \(id)"
        if alternates {
            notes += "\nRotate: alternate"
        }
        if let kidID {
            notes += "\nKid-ID: \(kidID)"
        }
        if starValue != 1 {
            notes += "\nStars: \(starValue)"
        }
        if let assignee {
            notes += "\nAssigned: \(assignee.rawValue)"
        }
        return ReminderItem(
            id: id,
            title: title,
            notes: notes,
            isCompleted: completed,
            dueDate: due,
            dueHasTime: dueHasTime,
            completionDate: completedAt,
            createdAt: Date(timeIntervalSince1970: 0),
            listID: "house",
            listName: "House",
            bucket: .house,
            hasAlarm: false,
            choreFrequency: .daily,
            assignee: assignee,
            kidID: kidID,
            starValue: starValue
        )
    }

    private func todo(title: String) -> ReminderItem {
        ReminderItem(
            id: "todo-\(title)",
            title: title,
            notes: "",
            isCompleted: false,
            dueDate: nil,
            dueHasTime: false,
            completionDate: nil,
            createdAt: Date(timeIntervalSince1970: 0),
            listID: "house",
            listName: "House",
            bucket: .house,
            hasAlarm: false,
            choreFrequency: nil,
            assignee: alex,
            kidID: nil,
            starValue: 1
        )
    }

    private func groups(_ items: [ReminderItem], search: String = "", now: Date = Date(), calendar: Calendar = .current) -> [ChoreBoardGroup] {
        ChoreBoard.groups(items: items, adults: adults, kids: kids, search: search, now: now, calendar: calendar)
    }

    private func titles(_ items: [ReminderItem]) -> [String] {
        items.map(\.title)
    }

    func testAlwaysIncludesEveryAdultKidAndAnyone() {
        let result = groups([])
        XCTAssertEqual(result.map(\.name), ["Alex", "Sam", "Max", "Anyone"])
        XCTAssertTrue(result.allSatisfy { $0.open.isEmpty && $0.completed.isEmpty })
    }

    func testAdultAssigneeLandsInThatAdultsGroup() {
        let items = [
            chore(id: "a", title: "Trash night", assignee: alex),
            chore(id: "b", title: "Laundry", assignee: sam)
        ]
        let result = groups(items)
        XCTAssertEqual(titles(result[0].open), ["Trash night"])
        XCTAssertEqual(titles(result[1].open), ["Laundry"])
        XCTAssertTrue(result[2].open.isEmpty)
        XCTAssertTrue(result[3].open.isEmpty)
    }

    func testKidOnlyChoreLandsInThatKidsGroup() {
        let item = chore(id: "c", title: "Feed the dog", kidID: maxID)
        let result = groups([item])
        XCTAssertEqual(titles(result[2].open), ["Feed the dog"])
        XCTAssertTrue(result[0].open.isEmpty)
        XCTAssertTrue(result[3].open.isEmpty)
    }

    func testAdultAssigneeWinsOverKidCredit() {
        // A parent can do the chore while a kid still earns the star — the
        // board lists it under the adult who is responsible.
        let item = chore(id: "d", title: "Wash bottles", assignee: alex, kidID: maxID)
        XCTAssertEqual(ChoreBoard.owner(of: item, adults: adults, kids: kids), .adult(alex.rawValue))
        let result = groups([item])
        XCTAssertEqual(titles(result[0].open), ["Wash bottles"])
        XCTAssertTrue(result[2].open.isEmpty)
    }

    func testAlternatingChoreSitsWithWhoeverIsUpNow() {
        let item = chore(id: "e", title: "Empty dishwasher", assignee: sam, alternates: true)
        XCTAssertEqual(ChoreBoard.owner(of: item, adults: adults, kids: kids), .adult(sam.rawValue))
        let result = groups([item])
        XCTAssertEqual(titles(result[1].open), ["Empty dishwasher"])
        XCTAssertTrue(result[0].open.isEmpty)
    }

    func testUnassignedWithNoKidGoesToAnyone() {
        let item = chore(id: "f", title: "Change crib sheets")
        XCTAssertEqual(ChoreBoard.owner(of: item, adults: adults, kids: kids), .unassigned)
        let result = groups([item])
        XCTAssertEqual(titles(result[3].open), ["Change crib sheets"])
    }

    func testUnknownAssigneeOrKidIsUnassigned() {
        let ghostAdult = chore(id: "g", title: "Ghost adult", assignee: HouseholdPerson(adultID: "removed-adult"))
        let ghostKid = chore(id: "h", title: "Ghost kid", kidID: "removed-kid")
        let result = groups([ghostAdult, ghostKid])
        XCTAssertEqual(Set(titles(result[3].open)), ["Ghost adult", "Ghost kid"])
    }

    func testRegularTodosAreIgnored() {
        let items = [
            todo(title: "Pay rent"),
            chore(id: "i", title: "Laundry", assignee: alex)
        ]
        let result = groups(items)
        XCTAssertEqual(titles(result[0].open), ["Laundry"])
        XCTAssertEqual(result.flatMap { $0.open + $0.completed }.count, 1)
    }

    func testCompletedStaysWithThePersonWhoDidIt() {
        let done = chore(id: "j", title: "Trash night", assignee: alex, completed: true, completedAt: Date())
        let next = chore(id: "k", title: "Trash night", assignee: sam, alternates: true)
        let result = groups([done, next])
        XCTAssertEqual(titles(result[0].completed), ["Trash night"])
        XCTAssertEqual(titles(result[1].open), ["Trash night"])
        XCTAssertTrue(result[0].open.isEmpty)
    }

    func testOpenSortsOverdueFirstThenDueDate() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 15))!
        let overdue = calendar.date(from: DateComponents(year: 2026, month: 11, day: 26, hour: 9))!
        let later = calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 9))!
        let sooner = calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 9))!
        let items = [
            chore(id: "later", title: "Later", assignee: alex, due: later, dueHasTime: true),
            chore(id: "overdue", title: "Overdue", assignee: alex, due: overdue, dueHasTime: true),
            chore(id: "sooner", title: "Sooner", assignee: alex, due: sooner, dueHasTime: true)
        ]
        let result = groups(items, now: now, calendar: calendar)
        XCTAssertEqual(titles(result[0].open), ["Overdue", "Sooner", "Later"])
        XCTAssertEqual(result[0].overdueCount, 1)
        XCTAssertTrue(result[0].needsAttention)
        XCTAssertFalse(result[0].allCaughtUp)
    }

    func testAllCaughtUpWhenOnlyCompletedRemain() {
        let item = chore(id: "l", title: "Laundry", assignee: alex, completed: true, completedAt: Date())
        let result = groups([item])
        XCTAssertTrue(result[0].allCaughtUp)
        XCTAssertFalse(result[0].needsAttention)
        XCTAssertFalse(result[3].allCaughtUp)
    }

    func testSearchFiltersTitlesButKeepsEverySection() {
        let items = [
            chore(id: "m", title: "Wash bottles", assignee: alex),
            chore(id: "n", title: "Trash night", assignee: sam)
        ]
        let result = groups(items, search: "bottles")
        XCTAssertEqual(result.map(\.name), ["Alex", "Sam", "Max", "Anyone"])
        XCTAssertEqual(titles(result[0].open), ["Wash bottles"])
        XCTAssertTrue(result[1].open.isEmpty)
    }

    func testPrefillDraftAimsAtTheSection() {
        let adultDraft = ChoreBoard.prefilledDraft(for: .adult(alex.rawValue))
        XCTAssertEqual(adultDraft.assignee, alex)
        XCTAssertNil(adultDraft.kidID)

        let kidDraft = ChoreBoard.prefilledDraft(for: .kid(maxID))
        XCTAssertNil(kidDraft.assignee)
        XCTAssertEqual(kidDraft.kidID, maxID)

        let anyoneDraft = ChoreBoard.prefilledDraft(for: .unassigned)
        XCTAssertNil(anyoneDraft.assignee)
        XCTAssertNil(anyoneDraft.kidID)
    }

    func testApplyingKidIDSetsAndClearsWithoutTouchingAssignment() {
        let notes = "Chore-ID: c1\nAssigned: \(alex.rawValue)\nKid-ID: old-kid"
        let updated = ChoreTag.applyingKidID(maxID, to: notes)
        XCTAssertEqual(ChoreTag.kidID(in: updated), maxID)
        XCTAssertEqual(AssigneeTag.person(in: updated, adults: adults), alex)
        XCTAssertEqual(ChoreTag.choreID(in: updated), "c1")

        let cleared = ChoreTag.applyingKidID(nil, to: updated)
        XCTAssertNil(ChoreTag.kidID(in: cleared))
        XCTAssertEqual(AssigneeTag.person(in: cleared, adults: adults), alex)
    }

    func testResponsibilityMapsOwners() {
        XCTAssertEqual(ChoreBoard.responsibility(for: .adult(alex.rawValue)), .adult(alex))
        XCTAssertEqual(ChoreBoard.responsibility(for: .kid(maxID)), .kid(id: maxID))
        XCTAssertEqual(ChoreBoard.responsibility(for: .unassigned), .unassigned)
    }

    // MARK: - Unchecking a repeating chore

    private func repeatingPair() -> (done: HouseholdListRecord, next: HouseholdListRecord) {
        let due = Date(timeIntervalSince1970: 1_800_000_000)
        let done = HouseholdListRecord(
            id: "occ-1",
            bucket: .house,
            title: "Dishes",
            notes: ChoreTag.choreNotes(id: "c1", alternates: false, rotatedFrom: nil, assignee: nil, body: "", adults: adults),
            isCompleted: true,
            dueDate: due,
            completionDate: due,
            recurrence: nil
        )
        let next = HouseholdListRecord(
            id: "occ-2",
            bucket: .house,
            title: "Dishes",
            notes: ChoreTag.choreNotes(id: "c1", alternates: false, rotatedFrom: "occ-1", assignee: nil, body: "", adults: adults),
            dueDate: due.addingTimeInterval(86_400),
            recurrence: .daily
        )
        return (done, next)
    }

    func testUncheckingARepeatingChoreRestoresTheRepeatAndDropsTheNextCopy() throws {
        let pair = repeatingPair()
        let plan = try XCTUnwrap(ChoreReopen.plan(reopening: pair.done, among: [pair.done, pair.next]))
        XCTAssertEqual(plan.removeNextID, "occ-2")
        XCTAssertFalse(plan.restored.isCompleted)
        XCTAssertNil(plan.restored.completionDate)
        XCTAssertEqual(plan.restored.recurrence, .daily)
        XCTAssertEqual(plan.restored.id, "occ-1")
    }

    func testUncheckingLeavesAlreadyCompletedNextOccurrenceAlone() {
        var pair = repeatingPair()
        pair.next.isCompleted = true
        XCTAssertNil(ChoreReopen.plan(reopening: pair.done, among: [pair.done, pair.next]))
    }

    func testUncheckingAOneOffChoreOrAPlainToDoHasNoPlan() {
        let pair = repeatingPair()
        XCTAssertNil(ChoreReopen.plan(reopening: pair.done, among: [pair.done]), "No next copy to remove")
        let todo = HouseholdListRecord(id: "t", bucket: .house, title: "Call", isCompleted: true)
        XCTAssertNil(ChoreReopen.plan(reopening: todo, among: [todo, pair.next]))
        XCTAssertNil(ChoreReopen.plan(reopening: pair.next, among: [pair.done, pair.next]), "Open item isn't being reopened")
    }
}
