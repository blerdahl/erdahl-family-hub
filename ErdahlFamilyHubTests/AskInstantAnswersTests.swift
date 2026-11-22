import SwiftUI
import XCTest
@testable import ErdahlFamilyHub

final class AskInstantAnswersTests: XCTestCase {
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

    // MARK: - Intent matching

    func testNextEventIntent() {
        XCTAssertEqual(AskInstantAnswers.intent(for: "What's next?"), .nextEvent)
        XCTAssertEqual(AskInstantAnswers.intent(for: "What's my next appointment?"), .nextEvent)
        XCTAssertEqual(AskInstantAnswers.intent(for: "Anything coming up?"), .nextEvent)
    }

    func testTodosIntent() {
        XCTAssertEqual(AskInstantAnswers.intent(for: "What's due today?"), .todos)
        XCTAssertEqual(AskInstantAnswers.intent(for: "My to-dos"), .todos)
        XCTAssertEqual(AskInstantAnswers.intent(for: "What do I need to do?"), .todos)
        XCTAssertEqual(AskInstantAnswers.intent(for: "to do list"), .todos)
    }

    func testGroceriesIntent() {
        XCTAssertEqual(AskInstantAnswers.intent(for: "What's on the grocery list?"), .groceries)
        XCTAssertEqual(AskInstantAnswers.intent(for: "shopping list"), .groceries)
        XCTAssertEqual(AskInstantAnswers.intent(for: "What do we need from the store?"), .groceries)
    }

    func testNextFeedIntent() {
        XCTAssertEqual(AskInstantAnswers.intent(for: "When's the next feed?"), .nextFeed)
        XCTAssertEqual(AskInstantAnswers.intent(for: "next feeding"), .nextFeed)
    }

    func testLastDiaperIntent() {
        XCTAssertEqual(AskInstantAnswers.intent(for: "last diaper"), .lastDiaper)
        XCTAssertEqual(AskInstantAnswers.intent(for: "When was the last change?"), .lastDiaper)
    }

    func testLastSleepIntent() {
        XCTAssertEqual(AskInstantAnswers.intent(for: "last nap"), .lastSleep)
        XCTAssertEqual(AskInstantAnswers.intent(for: "last sleep"), .lastSleep)
    }

    func testKidNamePhrasing() {
        XCTAssertEqual(AskInstantAnswers.intent(for: "When's Sam's next feed?", kidNames: ["Sam"]), .nextFeed)
        XCTAssertEqual(AskInstantAnswers.intent(for: "Is Sam eating next?", kidNames: ["Sam"]), .nextFeed)
        XCTAssertEqual(AskInstantAnswers.intent(for: "Is Sam asleep?", kidNames: ["Sam"]), .lastSleep)
        XCTAssertEqual(AskInstantAnswers.intent(for: "How long has Sam been asleep?", kidNames: ["Sam"]), .lastSleep)
        XCTAssertEqual(AskInstantAnswers.intent(for: "How long has Sam been awake?", kidNames: ["Sam"]), .lastSleep)
    }

    func testOpenEndedQuestionsReturnNil() {
        XCTAssertNil(AskInstantAnswers.intent(for: "Plan a dinner for Saturday"))
        XCTAssertNil(AskInstantAnswers.intent(for: "What should Sam wear today?", kidNames: ["Sam"]))
        XCTAssertNil(AskInstantAnswers.intent(for: ""))
    }

    // MARK: - nextFeed answer

    func testNextFeedAnswerWithInterval() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(
            now: now,
            calendar: calendar,
            lastFeedDate: chicago(2026, 11, 18, 11, 50),
            typicalFeedInterval: 2 * 3600 + 50 * 60
        )
        let answer = AskInstantAnswers.answer(.nextFeed, input: input)
        XCTAssertEqual(answer, "Next feed around 2:40 PM (about every 2 hr 50 min).")
    }

    func testNextFeedAnswerOverdue() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(
            now: now,
            calendar: calendar,
            lastFeedDate: chicago(2026, 11, 18, 10, 50),
            typicalFeedInterval: 2 * 3600
        )
        let answer = AskInstantAnswers.answer(.nextFeed, input: input)
        XCTAssertEqual(answer, "A feed is due — last one was 3 hr 10 min ago.")
    }

    func testNextFeedAnswerNoInterval() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(now: now, calendar: calendar, lastFeedDate: chicago(2026, 11, 18, 12))
        XCTAssertEqual(AskInstantAnswers.answer(.nextFeed, input: input), "Last feed was 2h ago.")
    }

    func testNextFeedAnswerNoData() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar)
        XCTAssertEqual(AskInstantAnswers.answer(.nextFeed, input: input), "No feeds logged yet.")
    }

    // MARK: - lastSleep answer

    func testLastSleepAnswerAsleep() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(now: now, calendar: calendar, kidName: "Sam", isAsleep: true, sleepSince: chicago(2026, 11, 18, 12, 55))
        XCTAssertEqual(AskInstantAnswers.answer(.lastSleep, input: input), "Sam has been asleep 1 hr 5 min.")
    }

    func testLastSleepAnswerAwake() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(now: now, calendar: calendar, kidName: "Sam", isAsleep: false, sleepSince: chicago(2026, 11, 18, 13, 20))
        XCTAssertEqual(AskInstantAnswers.answer(.lastSleep, input: input), "Sam has been awake 40 min.")
    }

    func testLastSleepAnswerNoData() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, kidName: "Sam")
        XCTAssertEqual(AskInstantAnswers.answer(.lastSleep, input: input), "No sleep logged yet.")
    }

    // MARK: - lastDiaper answer

    func testLastDiaperAnswer() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(now: now, calendar: calendar, lastDiaperDate: chicago(2026, 11, 18, 12))
        XCTAssertEqual(AskInstantAnswers.answer(.lastDiaper, input: input), "Last diaper was 2h ago.")
    }

    func testLastDiaperAnswerNoData() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar)
        XCTAssertEqual(AskInstantAnswers.answer(.lastDiaper, input: input), "No diapers logged yet.")
    }

    // MARK: - nextEvent answer

    func testNextEventAnswerWithEvent() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(
            now: now,
            calendar: calendar,
            nextEventTitle: "Swim lesson",
            nextEventDate: chicago(2026, 11, 18, 16, 30)
        )
        XCTAssertEqual(AskInstantAnswers.answer(.nextEvent, input: input), "Next up: Swim lesson at 4:30 PM.")
    }

    func testNextEventAnswerWithoutEvent() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar)
        XCTAssertEqual(AskInstantAnswers.answer(.nextEvent, input: input), "Nothing else on the calendar today.")
    }

    // MARK: - dayLine

    func testDayLineNilWhenNothingToSay() {
        XCTAssertNil(AskDailyBrief.dayLine(AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar)))
    }

    func testDayLineCombinesAllParts() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(
            now: now,
            calendar: calendar,
            kidName: "Sam",
            lastFeedDate: chicago(2026, 11, 18, 13),
            todosDueToday: 1,
            eventsRemainingToday: 2,
            groceryCount: 5
        )
        XCTAssertEqual(AskDailyBrief.dayLine(input), "2 events left · 1 to-do due · 5 groceries · Fed 1h ago")
    }

    func testDayLineGroceriesSingular() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, groceryCount: 1)
        XCTAssertEqual(AskDailyBrief.dayLine(input), "1 grocery")
    }

    func testDayLineCombinesOverdueAndDueToday() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar, todosDueToday: 1, todosOverdue: 2)
        XCTAssertEqual(AskDailyBrief.dayLine(input), "3 to-dos due")
    }

    // MARK: - modelFacts

    func testModelFactsIncludesListsAndKid() {
        let now = chicago(2026, 11, 18, 17, 40)
        let input = AskDailyBriefInput(
            now: now,
            calendar: calendar,
            kidName: "Sam",
            lastFeedDate: chicago(2026, 11, 18, 16, 40),
            isAsleep: true,
            sleepSince: chicago(2026, 11, 18, 16, 10),
            diapersToday: 5
        )
        let facts = AskDailyBrief.modelFacts(
            input,
            todoTitles: ["Call dentist"],
            groceryTitles: ["Milk"],
            pantryTitles: [],
            eventLines: ["Swim 6:00 PM"]
        )
        XCTAssertTrue(facts.hasPrefix("Facts:\nNow: Wed 5:40 PM"))
        XCTAssertTrue(facts.contains("Next: Swim 6:00 PM"))
        XCTAssertTrue(facts.contains("To-dos: Call dentist"))
        XCTAssertTrue(facts.contains("Groceries: Milk"))
        XCTAssertTrue(facts.contains("Kid Sam: last feed 1h ago, asleep since 4:10 PM, 5 diapers today"))
    }

    func testModelFactsClipsListsToSixItems() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar)
        let todos = (1...10).map { "Task \($0)" }
        let facts = AskDailyBrief.modelFacts(input, todoTitles: todos, groceryTitles: [], pantryTitles: [], eventLines: [])
        XCTAssertTrue(facts.contains("Task 6"))
        XCTAssertFalse(facts.contains("Task 7"))
    }

    func testModelFactsCapsLength() {
        let input = AskDailyBriefInput(now: chicago(2026, 11, 18, 14), calendar: calendar)
        let longTitles = (1...6).map { "A very long item title that takes up a lot of space number \($0)" }
        let facts = AskDailyBrief.modelFacts(
            input,
            todoTitles: longTitles,
            groceryTitles: longTitles,
            pantryTitles: longTitles,
            eventLines: []
        )
        XCTAssertLessThanOrEqual(facts.count, 700)
    }
}

final class AskSpeechTests: XCTestCase {
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
    }

    private func chicago(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9, _ minute: Int = 0) -> Date {
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        parts.minute = minute
        return calendar.date(from: parts)!
    }

    private func event(title: String, start: Date, isAllDay: Bool) -> CalendarEventItem {
        CalendarEventItem(
            id: title,
            calendarItemIdentifier: title,
            title: title,
            location: "",
            notes: "",
            start: start,
            end: start,
            isAllDay: isAllDay,
            calendarID: "cal",
            calendarTitle: "Family",
            tint: .clear,
            isRecurring: false
        )
    }

    private func reminder(title: String, due: Date, dueHasTime: Bool) -> ReminderItem {
        ReminderItem(
            id: title,
            title: title,
            notes: "",
            isCompleted: false,
            dueDate: due,
            dueHasTime: dueHasTime,
            completionDate: nil,
            createdAt: .distantPast,
            listID: ReminderBucket.house.appListID,
            listName: "House",
            bucket: .house,
            hasAlarm: false,
            choreFrequency: nil,
            assignee: nil
        )
    }

    func testScheduleEmptyTodayAndThisWeekUseAFriendlySentence() {
        XCTAssertEqual(
            AskSpeech.schedule([], heading: "Today", includeWeekday: false, calendar: calendar),
            "Nothing on the calendar today."
        )
        XCTAssertEqual(
            AskSpeech.schedule([], heading: "This week", includeWeekday: true, calendar: calendar),
            "Nothing on the calendar this week."
        )
    }

    func testScheduleThisWeekListsEachEventOnItsOwnLine() {
        // Sunday Nov 22 and Thursday Nov 26, 2026 in America/Chicago.
        let events = [
            event(title: "Rosie's Birthday", start: chicago(2026, 11, 22), isAllDay: true),
            event(title: "Tina's Birthday", start: chicago(2026, 11, 26), isAllDay: true)
        ]
        let text = AskSpeech.schedule(events, heading: "This week", includeWeekday: true, calendar: calendar)
        XCTAssertEqual(
            text,
            """
            This week:
            • Sun · Rosie's Birthday (all day)
            • Thu · Tina's Birthday (all day)
            """
        )
    }

    func testScheduleSingleTimedEventTodayReadsNaturally() {
        let events = [event(title: "Swim lesson", start: chicago(2026, 11, 18, 15), isAllDay: false)]
        let text = AskSpeech.schedule(events, heading: "Today", includeWeekday: false, calendar: calendar)
        XCTAssertEqual(text, "Swim lesson at 3:00 PM.")
    }

    func testOverdueIncludesTheRealTitleAndDueDate() {
        let now = chicago(2026, 11, 18, 15)
        let item = reminder(title: "Today's reminder", due: chicago(2026, 11, 17), dueHasTime: false)
        XCTAssertEqual(
            AskSpeech.overdue([item], label: nil, adults: [], now: now, calendar: calendar),
            "1 overdue: Today's reminder (due yesterday)."
        )
    }

    func testMultipleOverdueItemsAreBulleted() {
        let now = chicago(2026, 11, 18, 15)
        let items = [
            reminder(title: "Pay rent", due: chicago(2026, 11, 17), dueHasTime: false),
            reminder(title: "Call dentist", due: chicago(2026, 11, 10), dueHasTime: false)
        ]
        let text = AskSpeech.overdue(items, label: nil, adults: [], now: now, calendar: calendar)
        XCTAssertTrue(text.hasPrefix("2 overdue:\n"))
        XCTAssertTrue(text.contains("• Pay rent (due yesterday)"))
        XCTAssertTrue(text.contains("• Call dentist (due"))
    }
}

