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

    // MARK: - Headline

    func testHeadlineDefaultsToHeresYourDay() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar)
        XCTAssertEqual(AskDailyBrief.headline(input), "Good afternoon! Here's your day.")
    }

    func testHeadlineIncludesNameOnlyWhenProvided() {
        let named = AskDailyBriefInput(now: chicago(2026, 11, 18, 9), calendar: calendar, userFirstName: "Jordyn")
        XCTAssertEqual(AskDailyBrief.headline(named), "Good morning, Jordyn! Here's your day.")
        let blank = AskDailyBriefInput(now: chicago(2026, 11, 18, 9), calendar: calendar, userFirstName: "  ")
        XCTAssertEqual(AskDailyBrief.headline(blank), "Good morning! Here's your day.")
    }

    func testHeadlineOverdueBeatsEverything() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(
            now: now,
            calendar: calendar,
            todosDueToday: 2,
            todosOverdue: 1,
            nextEventTitle: "Swim lesson",
            nextEventDate: now.addingTimeInterval(20 * 60)
        )
        XCTAssertEqual(AskDailyBrief.nudge(input), "1 to-do is overdue.")
        XCTAssertEqual(
            AskDailyBrief.nudge(AskDailyBriefInput(now: now, calendar: calendar, todosOverdue: 3)),
            "3 to-dos are overdue."
        )
    }

    func testHeadlineSoonEventBeatsDueToday() {
        let input = AskDailyBriefInput(
            now: chicago(2026, 11, 18, 14),
            calendar: calendar,
            todosDueToday: 2,
            nextEventTitle: "Swim lesson",
            nextEventDate: chicago(2026, 11, 18, 14, 30)
        )
        XCTAssertEqual(AskDailyBrief.nudge(input), "Swim lesson starts at 2:30 PM.")
    }

    func testHeadlineFarEventFallsBackToDueToday() {
        let input = AskDailyBriefInput(
            now: chicago(2026, 11, 18, 14),
            calendar: calendar,
            todosDueToday: 1,
            nextEventTitle: "Dinner",
            nextEventDate: chicago(2026, 11, 18, 18)
        )
        XCTAssertEqual(AskDailyBrief.nudge(input), "1 to-do is due today.")
    }

    func testHeadlineIsShort() {
        let input = AskDailyBriefInput(
            now: chicago(2026, 11, 18, 14),
            calendar: calendar,
            userFirstName: "Jordyn",
            kidName: "Sam",
            lastFeedDate: chicago(2026, 11, 18, 13),
            feedsToday: 5,
            diapersToday: 4,
            todosDueToday: 2,
            nextEventTitle: "Dinner",
            nextEventDate: chicago(2026, 11, 18, 18),
            groceryCount: 12
        )
        let headline = AskDailyBrief.headline(input)
        XCTAssertEqual(headline, "Good afternoon, Jordyn! 2 to-dos are due today.")
        XCTAssertFalse(headline.contains("Sam"))
    }

    // MARK: - Tiles

    func testTilesOrderWithoutKid() {
        let tiles = AskDayTiles.make(AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar))
        XCTAssertEqual(tiles.map(\.kind), [.schedule, .todos, .groceries])
    }

    func testTilesOrderWithKid() {
        let tiles = AskDayTiles.make(AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, kidName: "Sam"))
        XCTAssertEqual(tiles.map(\.kind), [.schedule, .todos, .kid, .groceries])
    }

    func testScheduleTileEmptyState() {
        let tile = AskDayTiles.schedule(AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar))
        XCTAssertEqual(tile.primary, "Free")
        XCTAssertEqual(tile.secondary, "Nothing else on the calendar today")
        XCTAssertEqual(tile.tone, .calm)
    }

    func testScheduleTileShowsNextEventAndMoreCount() {
        let input = AskDailyBriefInput(
            now: chicago(2026, 11, 18, 14),
            calendar: calendar,
            nextEventTitle: "Swim lesson",
            nextEventDate: chicago(2026, 11, 18, 16, 30),
            eventsRemainingToday: 3
        )
        let tile = AskDayTiles.schedule(input)
        XCTAssertEqual(tile.primary, "4:30 PM")
        XCTAssertEqual(tile.secondary, "Swim lesson · 2 more today")
    }

    func testScheduleTileSingleEventHasNoMoreCount() {
        let input = AskDailyBriefInput(
            now: chicago(2026, 11, 18, 14),
            calendar: calendar,
            nextEventTitle: "Swim lesson",
            nextEventDate: chicago(2026, 11, 18, 16, 30),
            eventsRemainingToday: 1
        )
        XCTAssertEqual(AskDayTiles.schedule(input).secondary, "Swim lesson")
    }

    func testTodosTileAllClear() {
        let tile = AskDayTiles.todos(AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar))
        XCTAssertEqual(tile.primary, "All clear")
        XCTAssertEqual(tile.tone, .calm)
    }

    func testTodosTileOverdueUsesAttentionAndTitles() {
        let input = AskDailyBriefInput(
            now: chicago(2026, 11, 18, 14),
            calendar: calendar,
            todosDueToday: 2,
            todosOverdue: 1,
            topTodoTitles: ["Call dentist", "Pay water bill", "Return library books"]
        )
        let tile = AskDayTiles.todos(input)
        XCTAssertEqual(tile.primary, "1 overdue · 2 today")
        XCTAssertEqual(tile.secondary, "Call dentist, Pay water bill")
        XCTAssertEqual(tile.tone, .attention)
    }

    func testTodosTileDueTodayOnly() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, todosDueToday: 1)
        let tile = AskDayTiles.todos(input)
        XCTAssertEqual(tile.primary, "1 due today")
        XCTAssertEqual(tile.secondary, "1 to-do to go")
        XCTAssertEqual(tile.tone, .neutral)
    }

    func testKidTileAbsentWithoutKid() {
        XCTAssertNil(AskDayTiles.kid(AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, kidName: "  ")))
    }

    func testKidTileShowsFeedsLastFedAndDiapers() {
        let input = AskDailyBriefInput(
            now: chicago(2026, 11, 18, 14),
            calendar: calendar,
            kidName: "Sam",
            lastFeedDate: chicago(2026, 11, 18, 12, 50),
            feedsToday: 1,
            diapersToday: 4
        )
        let tile = AskDayTiles.kid(input)
        XCTAssertEqual(tile?.title, "Sam")
        XCTAssertEqual(tile?.primary, "1 feed today")
        XCTAssertEqual(tile?.secondary, "Fed 1h ago · 4 diapers")
    }

    func testKidTileWhileAsleep() {
        let input = AskDailyBriefInput(
            now: chicago(2026, 11, 18, 14),
            calendar: calendar,
            kidName: "Sam",
            lastFeedDate: chicago(2026, 11, 18, 12),
            feedsToday: 3,
            isAsleep: true,
            diapersToday: 1
        )
        XCTAssertEqual(AskDayTiles.kid(input)?.primary, "3 feeds today")
        XCTAssertEqual(AskDayTiles.kid(input)?.secondary, "Asleep now · 1 diaper")
    }

    func testGroceriesTilePluralization() {
        let now = chicago(2026, 11, 18, 14)
        XCTAssertEqual(AskDayTiles.groceries(AskDailyBriefInput(now: now, calendar: calendar, groceryCount: 1)).primary, "1 item")
        XCTAssertEqual(AskDayTiles.groceries(AskDailyBriefInput(now: now, calendar: calendar, groceryCount: 12)).primary, "12 items")
        let empty = AskDayTiles.groceries(AskDailyBriefInput(now: now, calendar: calendar))
        XCTAssertEqual(empty.primary, "All set")
        XCTAssertEqual(empty.secondary, "List is empty")
    }

    // MARK: - Suggestions

    func testSuggestionsWithNoDataStayFamilyWide() {
        let chips = AskDailyBrief.suggestions(AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar))
        XCTAssertEqual(chips, ["What's on today?"])
    }

    func testSuggestionsAreContextAware() {
        let input = AskDailyBriefInput(
            now: chicago(2026, 11, 18, 14),
            calendar: calendar,
            kidName: "Sam",
            todosOverdue: 2,
            groceryCount: 5
        )
        let chips = AskDailyBrief.suggestions(input, limit: 4)
        XCTAssertEqual(chips, [
            "What's on today?",
            "What's overdue?",
            "What's on the grocery list?",
            "When's Sam's next feed?"
        ])
    }

    func testSuggestionsDefaultLimitIsThree() {
        let input = AskDailyBriefInput(
            now: chicago(2026, 11, 18, 14),
            calendar: calendar,
            kidName: "Sam",
            todosOverdue: 2,
            groceryCount: 5
        )
        XCTAssertEqual(AskDailyBrief.suggestions(input), [
            "What's on today?",
            "What's overdue?",
            "What's on the grocery list?"
        ])
    }

    func testSuggestionsFallBackToDueTodayWithoutOverdue() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, todosDueToday: 1)
        let chips = AskDailyBrief.suggestions(input, limit: 4)
        XCTAssertTrue(chips.contains("What's due today?"))
        XCTAssertFalse(chips.contains("What's overdue?"))
    }

    func testSuggestionsOmitOverdueAndStoreWhenNothingThere() {
        let chips = AskDailyBrief.suggestions(AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, kidName: "Sam"), limit: 4)
        XCTAssertFalse(chips.contains("What's overdue?"))
        XCTAssertFalse(chips.contains("What's on the grocery list?"))
        XCTAssertTrue(chips.contains("When's Sam's next feed?"))
    }

    func testSuggestionsRespectLimit() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, kidName: "Sam", todosOverdue: 1, groceryCount: 3)
        XCTAssertEqual(AskDailyBrief.suggestions(input, limit: 3).count, 3)
    }

    func testWeekSuggestionParsesInFallback() {
        XCTAssertEqual(AskCommandParser.parse("What's on this week?"), .weekSchedule)
        XCTAssertEqual(AskCommandParser.parse("What's on today?"), .todaySchedule)
    }

    // MARK: - Feed stats sanity

    func testTypicalIntervalNilForSparseData() {
        let now = chicago(2026, 11, 18, 14)
        let feeds = [chicago(2026, 11, 16, 19), chicago(2026, 11, 18, 13, 51)]
        XCTAssertNil(AskFeedStats.typicalInterval(feedDates: feeds, now: now, calendar: calendar))
    }

    func testTypicalIntervalMedianOfRegularCadence() {
        let now = chicago(2026, 11, 18, 18)
        let feeds = [
            chicago(2026, 11, 18, 6),
            chicago(2026, 11, 18, 9),
            chicago(2026, 11, 18, 12),
            chicago(2026, 11, 18, 15, 30),
            chicago(2026, 11, 18, 17, 30)
        ]
        // Gaps: 3h, 3h, 3.5h, 2h -> median 3h.
        let interval = AskFeedStats.typicalInterval(feedDates: feeds, now: now, calendar: calendar)
        XCTAssertEqual(interval ?? 0, 3 * 3600, accuracy: 1)
    }

    func testTypicalIntervalIgnoresOvernightAndDuplicateGaps() {
        let now = chicago(2026, 11, 18, 12)
        let feeds = [
            chicago(2026, 11, 17, 15),
            chicago(2026, 11, 17, 18),
            chicago(2026, 11, 17, 21),
            chicago(2026, 11, 18, 7),      // 10h overnight gap, ignored
            chicago(2026, 11, 18, 7, 5),   // 5 min duplicate, ignored
            chicago(2026, 11, 18, 10, 5)
        ]
        let interval = AskFeedStats.typicalInterval(feedDates: feeds, now: now, calendar: calendar)
        XCTAssertEqual(interval ?? 0, 3 * 3600, accuracy: 1)
    }

    func testTypicalIntervalNeedsThreeUsableGaps() {
        let now = chicago(2026, 11, 18, 12)
        let feeds = [chicago(2026, 11, 18, 5), chicago(2026, 11, 18, 8), chicago(2026, 11, 18, 11)]
        XCTAssertNil(AskFeedStats.typicalInterval(feedDates: feeds, now: now, calendar: calendar))
    }

    func testTypicalIntervalIgnoresFeedsOutsideWindow() {
        let now = chicago(2026, 11, 18, 12)
        let old = [chicago(2026, 11, 1, 6), chicago(2026, 11, 1, 9), chicago(2026, 11, 1, 12), chicago(2026, 11, 1, 15)]
        XCTAssertNil(AskFeedStats.typicalInterval(feedDates: old, now: now, calendar: calendar))
    }

    func testTypicalDailyCountNeedsThreePriorDays() {
        XCTAssertNil(AskFeedStats.typicalDailyCount(dayCounts: [0, 0, 0, 0, 2, 0, 1]))
        XCTAssertNil(AskFeedStats.typicalDailyCount(dayCounts: [0, 0, 0, 0, 7, 8, 3]))
        XCTAssertEqual(AskFeedStats.typicalDailyCount(dayCounts: [0, 0, 0, 7, 8, 9, 3]), 8)
    }

    func testTypicalDailyCountRejectsImplausibleValues() {
        XCTAssertNil(AskFeedStats.typicalDailyCount(dayCounts: [40, 40, 40, 2]))
        XCTAssertNil(AskFeedStats.typicalDailyCount(dayCounts: [5]))
    }
}
