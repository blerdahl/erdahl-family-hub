import XCTest
@testable import ErdahlFamilyHub

final class AskDailyBriefTests: XCTestCase {
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
    }

    private func chicago(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var parts = DateComponents()
        parts.calendar = calendar
        parts.timeZone = calendar.timeZone
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        parts.minute = minute
        return parts.date!
    }

    // MARK: - Greeting boundaries

    func testGreetingMorning() {
        XCTAssertEqual(AskDailyBrief.greeting(for: chicago(2026, 11, 18, 9), calendar: calendar), "Good morning!")
    }

    func testGreetingAfternoon() {
        XCTAssertEqual(AskDailyBrief.greeting(for: chicago(2026, 11, 18, 14), calendar: calendar), "Good afternoon!")
    }

    func testGreetingEvening() {
        XCTAssertEqual(AskDailyBrief.greeting(for: chicago(2026, 11, 18, 18), calendar: calendar), "Good evening!")
    }

    func testGreetingNight() {
        XCTAssertEqual(AskDailyBrief.greeting(for: chicago(2026, 11, 18, 23), calendar: calendar), "Hi there!")
        XCTAssertEqual(AskDailyBrief.greeting(for: chicago(2026, 11, 18, 3), calendar: calendar), "Hi there!")
    }

    func testGreetingHourBoundaries() {
        XCTAssertEqual(AskDailyBrief.greeting(for: chicago(2026, 11, 18, 5), calendar: calendar), "Good morning!")
        XCTAssertEqual(AskDailyBrief.greeting(for: chicago(2026, 11, 18, 4, 59), calendar: calendar), "Hi there!")
        XCTAssertEqual(AskDailyBrief.greeting(for: chicago(2026, 11, 18, 12), calendar: calendar), "Good afternoon!")
        XCTAssertEqual(AskDailyBrief.greeting(for: chicago(2026, 11, 18, 11, 59), calendar: calendar), "Good morning!")
        XCTAssertEqual(AskDailyBrief.greeting(for: chicago(2026, 11, 18, 17), calendar: calendar), "Good evening!")
        XCTAssertEqual(AskDailyBrief.greeting(for: chicago(2026, 11, 18, 16, 59), calendar: calendar), "Good afternoon!")
        XCTAssertEqual(AskDailyBrief.greeting(for: chicago(2026, 11, 18, 21), calendar: calendar), "Hi there!")
        XCTAssertEqual(AskDailyBrief.greeting(for: chicago(2026, 11, 18, 20, 59), calendar: calendar), "Good evening!")
    }

    func testGreetingIncludesNameWhenProvided() {
        XCTAssertEqual(
            AskDailyBrief.greeting(for: chicago(2026, 11, 18, 14), calendar: calendar, name: "Jordyn"),
            "Good afternoon, Jordyn!"
        )
    }

    func testGreetingOmitsNameWhenNilOrBlank() {
        XCTAssertEqual(AskDailyBrief.greeting(for: chicago(2026, 11, 18, 14), calendar: calendar, name: nil), "Good afternoon!")
        XCTAssertEqual(AskDailyBrief.greeting(for: chicago(2026, 11, 18, 14), calendar: calendar, name: "   "), "Good afternoon!")
    }

    // MARK: - Brief: missing data

    func testBriefWithNoDataIsEmpty() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar)
        XCTAssertTrue(AskDailyBrief.brief(input).isEmpty)
    }

    func testBriefOmitsFeedSentenceWithNoKidOrFeeds() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, kidName: nil, lastFeedDate: nil)
        XCTAssertFalse(AskDailyBrief.brief(input).contains { $0.contains("ate") })
    }

    // MARK: - Brief: feed sentence

    func testFeedSentenceUsesKidNameAndTime() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(now: now, calendar: calendar, kidName: "Jack", lastFeedDate: chicago(2026, 11, 18, 12))
        XCTAssertEqual(AskDailyBrief.brief(input).first, "Jack last ate 2 hr ago.")
    }

    func testFeedSentenceFallsBackToTheBabyWithoutKidName() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(now: now, calendar: calendar, kidName: nil, lastFeedDate: chicago(2026, 11, 18, 12))
        XCTAssertEqual(AskDailyBrief.brief(input).first, "The baby last ate 2 hr ago.")
    }

    func testFeedSentenceFallsBackWithBlankKidName() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(now: now, calendar: calendar, kidName: "   ", lastFeedDate: chicago(2026, 11, 18, 12))
        XCTAssertEqual(AskDailyBrief.brief(input).first, "The baby last ate 2 hr ago.")
    }

    func testFeedSentenceIncludesTypicalIntervalAndNextFeed() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(
            now: now,
            calendar: calendar,
            kidName: "Jack",
            lastFeedDate: chicago(2026, 11, 18, 12),
            typicalFeedInterval: 2.5 * 3600,
            nextFeedDate: chicago(2026, 11, 18, 14, 30),
            feedsToday: 3
        )
        XCTAssertEqual(
            AskDailyBrief.brief(input).first,
            "Jack last ate 2 hr ago, 3 feeds today, usually every ~2 hr 30 min, next feed around 2:30 PM."
        )
    }

    func testFeedSentenceOmitsPastNextFeedEstimate() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(
            now: now,
            calendar: calendar,
            kidName: "Jack",
            lastFeedDate: chicago(2026, 11, 18, 12),
            nextFeedDate: chicago(2026, 11, 18, 13)
        )
        XCTAssertEqual(AskDailyBrief.brief(input).first, "Jack last ate 2 hr ago.")
    }

    func testFeedSentenceSingularFeedCount() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(now: now, calendar: calendar, kidName: "Jack", lastFeedDate: chicago(2026, 11, 18, 12), feedsToday: 1)
        XCTAssertEqual(AskDailyBrief.brief(input).first, "Jack last ate 2 hr ago, 1 feed today.")
    }

    // MARK: - Brief: sleep sentence

    func testSleepSentenceWhileAsleep() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(now: now, calendar: calendar, kidName: "Jack", isAsleep: true, sleepSince: chicago(2026, 11, 18, 13))
        XCTAssertEqual(AskDailyBrief.brief(input).first, "Jack has been asleep for 1 hr.")
    }

    func testSleepSentenceWhileAwake() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(now: now, calendar: calendar, kidName: "Jack", isAsleep: false, sleepSince: chicago(2026, 11, 18, 9))
        XCTAssertEqual(AskDailyBrief.brief(input).first, "Jack has been awake since 9:00 AM.")
    }

    func testSleepSentenceOmittedWithoutData() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(now: now, calendar: calendar, kidName: "Jack")
        XCTAssertTrue(AskDailyBrief.brief(input).isEmpty)
    }

    // MARK: - Brief: diaper pluralization

    func testDiaperSentenceSingular() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, kidName: "Jack", wetDiapersToday: 1)
        XCTAssertEqual(AskDailyBrief.brief(input).first, "Jack has had 1 wet diaper today.")
    }

    func testDiaperSentencePlural() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, kidName: "Jack", wetDiapersToday: 2, dirtyDiapersToday: 1)
        XCTAssertEqual(AskDailyBrief.brief(input).first, "Jack has had 2 wet diapers and 1 dirty diaper today.")
    }

    func testDiaperSentenceOmittedWhenZero() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, kidName: "Jack")
        XCTAssertTrue(AskDailyBrief.brief(input).isEmpty)
    }

    // MARK: - Brief: to-dos pluralization

    func testTodosSentenceSingularDueToday() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, todosDueToday: 1)
        XCTAssertEqual(AskDailyBrief.brief(input).first, "You have 1 to-do due today.")
    }

    func testTodosSentencePluralOverdueAndDueToday() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, todosDueToday: 3, todosOverdue: 2)
        XCTAssertEqual(AskDailyBrief.brief(input).first, "You have 2 to-dos overdue and 3 to-dos due today.")
    }

    // MARK: - Brief: groceries pluralization

    func testGroceriesSentenceSingular() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, groceryCount: 1)
        XCTAssertEqual(AskDailyBrief.brief(input).first, "The store list has 1 item waiting.")
    }

    func testGroceriesSentencePlural() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, groceryCount: 5)
        XCTAssertEqual(AskDailyBrief.brief(input).first, "The store list has 5 items waiting.")
    }

    func testGroceriesSentenceOmittedWhenZero() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar)
        XCTAssertTrue(AskDailyBrief.brief(input).isEmpty)
    }

    // MARK: - Brief: next event

    func testEventSentenceIncludesTitleAndTime() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, nextEventTitle: "Pediatrician", nextEventDate: chicago(2026, 11, 18, 15, 30))
        XCTAssertEqual(AskDailyBrief.brief(input).first, "Next up: Pediatrician at 3:30 PM.")
    }

    func testEventSentenceOmittedWithBlankTitle() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, nextEventTitle: "   ", nextEventDate: chicago(2026, 11, 18, 15, 30))
        XCTAssertTrue(AskDailyBrief.brief(input).isEmpty)
    }

    // MARK: - Brief: sentence order and combination

    func testBriefOrdersSentencesFeedSleepDiaperTodosEventGroceries() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(
            now: now,
            calendar: calendar,
            kidName: "Jack",
            lastFeedDate: chicago(2026, 11, 18, 12),
            isAsleep: false,
            sleepSince: chicago(2026, 11, 18, 9),
            wetDiapersToday: 1,
            todosDueToday: 1,
            nextEventTitle: "Pediatrician",
            nextEventDate: chicago(2026, 11, 18, 15, 30),
            groceryCount: 2
        )
        let sentences = AskDailyBrief.brief(input)
        XCTAssertEqual(sentences.count, 6)
        XCTAssertTrue(sentences[0].contains("ate"))
        XCTAssertTrue(sentences[1].contains("awake"))
        XCTAssertTrue(sentences[2].contains("wet diaper"))
        XCTAssertTrue(sentences[3].contains("to-do"))
        XCTAssertTrue(sentences[4].contains("Pediatrician"))
        XCTAssertTrue(sentences[5].contains("item"))
    }
}
