import XCTest
@testable import ErdahlFamilyHub

final class AisleClassifierTests: XCTestCase {
    func testClassifiesCommonGroceries() {
        XCTAssertEqual(AisleClassifier.classify("baby spinach"), .produce)
        XCTAssertEqual(AisleClassifier.classify("2 cups whole milk"), .dairy)
        XCTAssertEqual(AisleClassifier.classify("1 lb salmon"), .meat)
        XCTAssertEqual(AisleClassifier.classify("sourdough bread"), .bakery)
        XCTAssertEqual(AisleClassifier.classify("spaghetti"), .pantry)
        XCTAssertEqual(AisleClassifier.classify("frozen broccoli"), .frozen)
        XCTAssertEqual(AisleClassifier.classify("orange juice"), .beverages)
        XCTAssertEqual(AisleClassifier.classify("paper towels"), .household)
        XCTAssertEqual(AisleClassifier.classify("diapers"), .baby)
        XCTAssertEqual(AisleClassifier.classify("birthday candles"), .other)
    }

    func testClassifierPrefersTheMoreSpecificAisle() {
        XCTAssertEqual(AisleClassifier.classify("chicken broth"), .pantry)
        XCTAssertEqual(AisleClassifier.classify("ice cream"), .frozen)
        XCTAssertEqual(AisleClassifier.classify("potato chips"), .pantry)
        XCTAssertEqual(AisleClassifier.classify("coconut milk"), .pantry)
        XCTAssertEqual(AisleClassifier.classify("eggplant"), .produce)
        XCTAssertEqual(AisleClassifier.classify("eggs"), .dairy)
        XCTAssertEqual(AisleClassifier.classify("hamburger buns"), .bakery)
        XCTAssertEqual(AisleClassifier.classify("baby formula"), .baby)
        XCTAssertEqual(AisleClassifier.classify("baby carrots"), .produce)
    }

    func testOverrideWinsOverTheClassifier() {
        XCTAssertEqual(GroceryAisleResolver.aisle(title: "spinach", notes: "Aisle: Frozen"), .frozen)
        XCTAssertEqual(GroceryAisleResolver.aisle(title: "spinach", notes: "For: salad"), .produce)
        XCTAssertEqual(GroceryAisleResolver.aisle(title: "2 cups baby spinach", notes: ""), .produce)
    }
}

final class AisleTagTests: XCTestCase {
    func testReadsAnAisleLine() {
        XCTAssertEqual(AisleTag.aisle(in: "Aisle: Produce"), .produce)
        XCTAssertEqual(AisleTag.aisle(in: "For: soup\nAisle: Meat & Seafood"), .meat)
        XCTAssertEqual(AisleTag.aisle(in: "  aisle: dairy & eggs  "), .dairy)
        XCTAssertEqual(AisleTag.aisle(in: "Aisle: other"), .other)
    }

    func testIgnoresLinesThatAreNotAnExactAisle() {
        XCTAssertNil(AisleTag.aisle(in: "Aisle: Produce extra"))
        XCTAssertNil(AisleTag.aisle(in: "See Aisle: Produce"))
        XCTAssertNil(AisleTag.aisle(in: "Aisle:"))
        XCTAssertNil(AisleTag.aisle(in: "Aisle: Snacks"))
        XCTAssertNil(AisleTag.aisle(in: ""))
    }

    func testFirstAisleWinsUntilItIsRewritten() {
        XCTAssertEqual(AisleTag.aisle(in: "Aisle: Produce\nAisle: Frozen"), .produce)
    }

    func testApplyingAnAisleLeavesAssignmentIntact() {
        let notes = AisleTag.notes(applying: .produce, to: "For: soup\nAssigned: Alex")
        XCTAssertEqual(notes, "For: soup\nAssigned: Alex\nAisle: Produce")
        XCTAssertEqual(AisleTag.aisle(in: notes), .produce)
        XCTAssertEqual(AssigneeTag.person(in: notes, adults: FamilyProfile.testFamily.adults), .seededBen)

        let rewritten = AssigneeTag.notes(applying: .seededJordyn, to: notes, adults: FamilyProfile.testFamily.adults)
        XCTAssertEqual(rewritten, "For: soup\nAisle: Produce\nAssigned: seeded-adult-jordyn")
        XCTAssertEqual(AisleTag.aisle(in: rewritten), .produce)
        XCTAssertEqual(AssigneeTag.person(in: rewritten, adults: FamilyProfile.testFamily.adults), .seededJordyn)
        XCTAssertEqual(AssigneeTag.body(in: AisleTag.body(in: rewritten)), "For: soup")
    }

    func testClearingTheAisleRemovesOnlyThatLine() {
        XCTAssertEqual(
            AisleTag.notes(applying: nil, to: "For: soup\nAisle: Pantry\nAssigned: Alex"),
            "For: soup\nAssigned: Alex"
        )
        XCTAssertEqual(AisleTag.notes(applying: .frozen, to: "Milk"), "Milk\nAisle: Frozen")
        XCTAssertEqual(AisleTag.notes(applying: nil, to: "Aisle: Baby"), "")
    }
}

final class ChoreRotationTests: XCTestCase {
    func testNextAssigneeSwapsOnlyWhenAlternating() {
        XCTAssertEqual(ChoreRotation.nextAssignee(current: .seededBen, alternates: true, adults: FamilyProfile.testFamily.adults), .seededJordyn)
        XCTAssertEqual(ChoreRotation.nextAssignee(current: .seededJordyn, alternates: true, adults: FamilyProfile.testFamily.adults), .seededBen)
        XCTAssertEqual(ChoreRotation.nextAssignee(current: .seededBen, alternates: false, adults: FamilyProfile.testFamily.adults), .seededBen)
        XCTAssertEqual(ChoreRotation.nextAssignee(current: .seededJordyn, alternates: false, adults: FamilyProfile.testFamily.adults), .seededJordyn)
        XCTAssertNil(ChoreRotation.nextAssignee(current: nil, alternates: true, adults: FamilyProfile.testFamily.adults))
        XCTAssertNil(ChoreRotation.nextAssignee(current: nil, alternates: false, adults: FamilyProfile.testFamily.adults))
    }

    func testOpenChoreRotatesOnceAfterTheLatestCompletion() {
        let completed = snapshot("done", chore: "bottles", assignee: .seededBen, alternates: true, completed: true, at: date(1), rotatedFrom: nil)
        let open = snapshot("open", chore: "bottles", assignee: .seededBen, alternates: true, completed: false, at: nil, rotatedFrom: nil)
        XCTAssertEqual(
            ChoreRotation.updates(for: [completed, open], adults: FamilyProfile.testFamily.adults),
            [ChoreAssigneeUpdate(id: "open", assignee: .seededJordyn, rotatedFrom: "done")]
        )
    }

    func testAlreadyRotatedChoreIsLeftAlone() {
        let completed = snapshot("done", chore: "bottles", assignee: .seededBen, alternates: true, completed: true, at: date(1), rotatedFrom: nil)
        let open = snapshot("open", chore: "bottles", assignee: .seededJordyn, alternates: true, completed: false, at: nil, rotatedFrom: "done")
        XCTAssertEqual(ChoreRotation.updates(for: [open, completed], adults: FamilyProfile.testFamily.adults), [])
    }

    func testAManualChangeAfterRotationIsKept() {
        let completed = snapshot("done", chore: "bottles", assignee: .seededBen, alternates: true, completed: true, at: date(1), rotatedFrom: nil)
        let open = snapshot("open", chore: "bottles", assignee: .seededBen, alternates: true, completed: false, at: nil, rotatedFrom: "done")
        XCTAssertEqual(ChoreRotation.updates(for: [completed, open], adults: FamilyProfile.testFamily.adults), [])
    }

    func testNewestCompletionWins() {
        let older = snapshot("old", chore: "trash", assignee: .seededJordyn, alternates: true, completed: true, at: date(1), rotatedFrom: nil)
        let newer = snapshot("new", chore: "trash", assignee: .seededBen, alternates: true, completed: true, at: date(2), rotatedFrom: nil)
        let open = snapshot("open", chore: "trash", assignee: .seededBen, alternates: true, completed: false, at: nil, rotatedFrom: "old")
        XCTAssertEqual(
            ChoreRotation.updates(for: [older, open, newer], adults: FamilyProfile.testFamily.adults),
            [ChoreAssigneeUpdate(id: "open", assignee: .seededJordyn, rotatedFrom: "new")]
        )
    }

    func testNonAlternatingAndUnassignedChoresDoNotMove() {
        let completed = snapshot("done", chore: "laundry", assignee: .seededBen, alternates: false, completed: true, at: date(1), rotatedFrom: nil)
        let open = snapshot("open", chore: "laundry", assignee: .seededBen, alternates: false, completed: false, at: nil, rotatedFrom: nil)
        XCTAssertEqual(ChoreRotation.updates(for: [completed, open], adults: FamilyProfile.testFamily.adults), [])

        let unassignedDone = snapshot("done-2", chore: "crib", assignee: nil, alternates: true, completed: true, at: date(1), rotatedFrom: nil)
        let unassignedOpen = snapshot("open-2", chore: "crib", assignee: nil, alternates: true, completed: false, at: nil, rotatedFrom: nil)
        XCTAssertEqual(ChoreRotation.updates(for: [unassignedDone, unassignedOpen], adults: FamilyProfile.testFamily.adults), [])
    }

    func testSeparateChoresDoNotInterfere() {
        let bottlesDone = snapshot("b-done", chore: "bottles", assignee: .seededBen, alternates: true, completed: true, at: date(1), rotatedFrom: nil)
        let bottlesOpen = snapshot("b-open", chore: "bottles", assignee: .seededJordyn, alternates: true, completed: false, at: nil, rotatedFrom: "b-done")
        let trashDone = snapshot("t-done", chore: "trash", assignee: .seededJordyn, alternates: true, completed: true, at: date(1), rotatedFrom: nil)
        let trashOpen = snapshot("t-open", chore: "trash", assignee: .seededJordyn, alternates: true, completed: false, at: nil, rotatedFrom: nil)
        XCTAssertEqual(
            ChoreRotation.updates(for: [bottlesDone, trashOpen, bottlesOpen, trashDone], adults: FamilyProfile.testFamily.adults),
            [ChoreAssigneeUpdate(id: "t-open", assignee: .seededBen, rotatedFrom: "t-done")]
        )
    }

    func testTwoOpenRemindersAreNotGuessed() {
        let completed = snapshot("done", chore: "bottles", assignee: .seededBen, alternates: true, completed: true, at: date(1), rotatedFrom: nil)
        let first = snapshot("one", chore: "bottles", assignee: .seededBen, alternates: true, completed: false, at: nil, rotatedFrom: nil)
        let second = snapshot("two", chore: "bottles", assignee: .seededBen, alternates: true, completed: false, at: nil, rotatedFrom: nil)
        XCTAssertEqual(ChoreRotation.updates(for: [completed, first, second], adults: FamilyProfile.testFamily.adults), [])
    }

    func testNextDateMovesPastTheCompletedDay() {
        let thursdayEvening = chicagoDate(day: 29, hour: 19)
        let daily = ChoreSchedule.nextDate(after: thursdayEvening, frequency: .daily, calendar: chicago)
        XCTAssertEqual(parts(daily), [2026, 10, 30, 19, 0])

        let nextThursday = ChoreSchedule.nextDate(after: thursdayEvening, frequency: .weekly(weekday: 5), calendar: chicago)
        XCTAssertEqual(parts(nextThursday), [2026, 11, 5, 19, 0])

        let friday = ChoreSchedule.nextDate(after: thursdayEvening, frequency: .weekly(weekday: 6), calendar: chicago)
        XCTAssertEqual(parts(friday), [2026, 10, 30, 19, 0])
    }

    private func snapshot(
        _ id: String,
        chore: String,
        assignee: HouseholdPerson?,
        alternates: Bool,
        completed: Bool,
        at: Date?,
        rotatedFrom: String?
    ) -> ChoreSnapshot {
        ChoreSnapshot(
            id: id,
            choreID: chore,
            assignee: assignee,
            alternates: alternates,
            isCompleted: completed,
            completedAt: at,
            rotatedFrom: rotatedFrom
        )
    }

    private func date(_ day: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval(day) * 86_400)
    }

    private var chicago: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private func chicagoDate(day: Int, hour: Int) -> Date {
        var parts = DateComponents()
        parts.calendar = chicago
        parts.timeZone = chicago.timeZone
        parts.year = 2026
        parts.month = 10
        parts.day = day
        parts.hour = hour
        parts.minute = 0
        return parts.date!
    }

    private func parts(_ date: Date) -> [Int] {
        let values = chicago.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return [values.year ?? 0, values.month ?? 0, values.day ?? 0, values.hour ?? 0, values.minute ?? 0]
    }
}

final class MilestoneNoteTests: XCTestCase {
    func testParsesAWeightWithPoundsAndOunces() {
        let notes = """
        Milestone: weight
        Date: 2026-10-29
        Value: 8 lb 6 oz
        Note: checkup
        """
        let parsed = MilestoneNote.parse(notes: notes, calendar: chicago)
        XCTAssertEqual(parsed?.kind, .weight)
        XCTAssertEqual(parsed?.value, "8 lb 6 oz")
        XCTAssertEqual(parsed?.note, "checkup")
        XCTAssertEqual(parsed?.includesTime, false)
        XCTAssertNil(parsed?.eventID)
        XCTAssertEqual(parsed?.weightPounds ?? -1, 8.375, accuracy: 0.001)
        XCTAssertEqual(dayParts(parsed?.date), [2026, 10, 29])
    }

    func testParsesKilogramsGramsAndABareNumberAsPounds() {
        XCTAssertEqual(MilestoneNote.pounds(from: "3.8 kg") ?? -1, 3.8 * MilestoneNote.poundsPerKilogram, accuracy: 0.001)
        XCTAssertEqual(MilestoneNote.pounds(from: "3800 g") ?? -1, 3.8 * MilestoneNote.poundsPerKilogram, accuracy: 0.02)
        XCTAssertEqual(MilestoneNote.pounds(from: "8.5") ?? -1, 8.5, accuracy: 0.001)
        XCTAssertEqual(MilestoneNote.pounds(from: "8lb6oz") ?? -1, 8.375, accuracy: 0.001)
        XCTAssertNil(MilestoneNote.pounds(from: "smiled"))
    }

    func testParsesAFirstAndADoctorVisit() {
        let first = """
        Milestone: first
        Date: 2026-11-02
        Value: smiled
        Note: at grandma's
        """
        let parsedFirst = MilestoneNote.parse(notes: first, calendar: chicago)
        XCTAssertEqual(parsedFirst?.kind, .first)
        XCTAssertEqual(parsedFirst?.value, "smiled")
        XCTAssertEqual(parsedFirst?.note, "at grandma's")
        XCTAssertNil(parsedFirst?.weightPounds)
        XCTAssertEqual(parsedFirst?.includesTime, false)

        let doctor = """
        Milestone: doctor
        Date: 2026-11-20 09:00
        Value: 2-week checkup
        Note: bring questions
        Event-ID: abc-123
        """
        let parsedDoctor = MilestoneNote.parse(notes: doctor, calendar: chicago)
        XCTAssertEqual(parsedDoctor?.kind, .doctor)
        XCTAssertEqual(parsedDoctor?.value, "2-week checkup")
        XCTAssertEqual(parsedDoctor?.note, "bring questions")
        XCTAssertEqual(parsedDoctor?.eventID, "abc-123")
        XCTAssertEqual(parsedDoctor?.includesTime, true)
        XCTAssertEqual(clockParts(parsedDoctor?.date), [2026, 11, 20, 9, 0])
        XCTAssertFalse(parsedDoctor?.note.contains("Event-ID") == true)
    }

    func testRoundTripKeepsTheStructuredLines() {
        let original = ParsedMilestone(
            kind: .vaccine,
            date: chicagoDate(year: 2026, month: 12, day: 1, hour: 0, minute: 0),
            includesTime: false,
            value: "Hepatitis B",
            note: "left thigh",
            eventID: nil,
            weightPounds: nil
        )
        let notes = MilestoneNote.notes(for: original, calendar: chicago)
        let parsed = MilestoneNote.parse(notes: notes, calendar: chicago)
        XCTAssertEqual(parsed?.kind, .vaccine)
        XCTAssertEqual(parsed?.value, "Hepatitis B")
        XCTAssertEqual(parsed?.note, "left thigh")
        XCTAssertEqual(parsed?.includesTime, false)
        XCTAssertNil(parsed?.eventID)
        XCTAssertTrue(notes.contains("Milestone: vaccine"))
        XCTAssertTrue(notes.contains("Date: 2026-12-01"))
        XCTAssertTrue(notes.contains("Value: Hepatitis B"))
        XCTAssertEqual(MilestoneNote.reminderTitle(kind: .vaccine, value: "Hepatitis B"), "Vaccine · Hepatitis B")
    }

    func testMalformedNotesAreRejected() {
        XCTAssertNil(MilestoneNote.parse(notes: "Milestone: mood\nDate: 2026-10-29\nValue: happy", calendar: chicago))
        XCTAssertNil(MilestoneNote.parse(notes: "Milestone: weight\nValue: 8 lb", calendar: chicago))
        XCTAssertNil(MilestoneNote.parse(notes: "Date: 2026-10-29\nValue: 8 lb", calendar: chicago))
        XCTAssertNil(MilestoneNote.parse(notes: "", calendar: chicago))
    }

    func testLengthHeadAndDoctorKindsRoundTripTheirValues() {
        for kind in [MilestoneKind.length, MilestoneKind.head, MilestoneKind.doctor] {
            let includesTime = kind == .doctor
            let original = ParsedMilestone(
                kind: kind,
                date: chicagoDate(year: 2026, month: 11, day: 20, hour: 9, minute: 30),
                includesTime: includesTime,
                value: kind == .doctor ? "2-week checkup" : "14 in",
                note: "",
                eventID: kind == .doctor ? "event-1" : nil,
                weightPounds: nil
            )
            let notes = MilestoneNote.notes(for: original, calendar: chicago)
            let parsed = MilestoneNote.parse(notes: notes, calendar: chicago)
            XCTAssertEqual(parsed?.kind, kind)
            XCTAssertEqual(parsed?.value, original.value)
            XCTAssertEqual(parsed?.note, "")
            XCTAssertEqual(parsed?.eventID, original.eventID)
            XCTAssertEqual(parsed?.includesTime, includesTime)
        }
    }

    /// A milestone saved for one kid must not show up under a second kid —
    /// the bug reported after adding a second kid was exactly this: a new
    /// kid's tab showing the first kid's logged data. A milestone saved
    /// before multiple kids existed (no `Kid-ID` line) is the first kid's,
    /// not every kid's.
    func testMilestonesAreScopedPerKidWithFirstKidFallbackForLegacyEntries() {
        let firstKidID = "kid-first"
        let secondKidID = "kid-second"

        let firstKidMilestone = reminderItem(id: "r1", notes: """
        Milestone: first
        Date: 2026-10-01
        Value: smiled
        Kid-ID: \(firstKidID)
        """)
        let secondKidMilestone = reminderItem(id: "r2", notes: """
        Milestone: first
        Date: 2026-10-15
        Value: rolled over
        Kid-ID: \(secondKidID)
        """)
        let legacyMilestone = reminderItem(id: "r3", notes: """
        Milestone: weight
        Date: 2026-09-01
        Value: 8 lb
        """)
        let items = [firstKidMilestone, secondKidMilestone, legacyMilestone]

        let firstKidEntries = MilestoneNote.entries(from: items, forKidID: firstKidID, firstKidID: firstKidID)
        XCTAssertEqual(Set(firstKidEntries.map(\.id)), ["r1", "r3"])

        let secondKidEntries = MilestoneNote.entries(from: items, forKidID: secondKidID, firstKidID: firstKidID)
        XCTAssertEqual(secondKidEntries.map(\.id), ["r2"])
    }

    private func reminderItem(id: String, notes: String) -> ReminderItem {
        ReminderItem(
            id: id,
            title: "Milestone",
            notes: notes,
            isCompleted: true,
            dueDate: nil,
            dueHasTime: false,
            completionDate: Date(),
            createdAt: .distantPast,
            listID: "milestones",
            listName: "Max Milestones",
            bucket: .milestones,
            hasAlarm: false,
            choreFrequency: nil,
            assignee: nil
        )
    }

    private var chicago: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private func chicagoDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
        var parts = DateComponents()
        parts.calendar = chicago
        parts.timeZone = chicago.timeZone
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        parts.minute = minute
        return parts.date!
    }

    private func dayParts(_ date: Date?) -> [Int] {
        guard let date else { return [] }
        let values = chicago.dateComponents([.year, .month, .day], from: date)
        return [values.year ?? 0, values.month ?? 0, values.day ?? 0]
    }

    private func clockParts(_ date: Date?) -> [Int] {
        guard let date else { return [] }
        let values = chicago.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return [values.year ?? 0, values.month ?? 0, values.day ?? 0, values.hour ?? 0, values.minute ?? 0]
    }
}

extension FamilyProfile {
    /// Neutral test family: the same stable seeded ids as
    /// `seededForExistingInstall`, with fixture names, so tests can parse
    /// and assert on names without depending on the app's generic
    /// placeholder names.
    static let testFamily = FamilyProfile(
        familyName: "",
        adults: [
            FamilyAdultProfile(id: seededBenAdultID, name: "Alex", color: .blue),
            FamilyAdultProfile(id: seededJordynAdultID, name: "Sam", color: .pink)
        ],
        kids: [
            FamilyKidProfile(id: seededJackKidID, name: "Max", birthday: nil)
        ]
    )
}
