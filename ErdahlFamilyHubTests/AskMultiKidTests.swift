import SwiftUI
import XCTest
@testable import ErdahlFamilyHub

/// Ask has no child picker: reads cover every child (or the one named) and
/// log requests resolve to one child or ask which.
final class AskMultiKidTests: XCTestCase {
    private var calendar: Calendar!
    private let sam = AskKidRef(id: "k1", name: "Sam")
    private let lucas = AskKidRef(id: "k2", name: "Lucas")
    private let zoe = AskKidRef(id: "k3", name: "Zoë")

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

    // MARK: - Name resolution

    func testMentionedFindsWholeWordNamesCaseAndAccentInsensitive() {
        let kids = [sam, lucas, zoe]
        XCTAssertEqual(AskKidResolver.mentioned(in: "How did SAM sleep?", kids: kids), [sam])
        XCTAssertEqual(AskKidResolver.mentioned(in: "When did Lucas's last feed happen", kids: kids), [lucas])
        XCTAssertEqual(AskKidResolver.mentioned(in: "log a diaper for zoe", kids: kids), [zoe])
        XCTAssertEqual(AskKidResolver.mentioned(in: "Sam and Lucas both ate", kids: kids), [sam, lucas])
        XCTAssertEqual(AskKidResolver.mentioned(in: "what's for dinner", kids: kids), [])
    }

    func testMentionedDoesNotMatchInsideLongerWords() {
        let kids = [sam, lucas]
        XCTAssertEqual(AskKidResolver.mentioned(in: "Samantha's playdate", kids: kids), [])
        XCTAssertEqual(AskKidResolver.mentioned(in: "log a feed for Sammy", kids: kids), [])
        let kidsWithSammy = [sam, AskKidRef(id: "k9", name: "Sammy")]
        XCTAssertEqual(AskKidResolver.mentioned(in: "feed for Sammy", kids: kidsWithSammy).map(\.name), ["Sammy"])
    }

    func testMentionedMatchesFirstNameOfAFullNameUnlessTwoKidsShareIt() {
        let ava = AskKidRef(id: "a", name: "Ava Rose")
        XCTAssertEqual(AskKidResolver.mentioned(in: "how did Ava sleep", kids: [ava, lucas]), [ava])
        XCTAssertEqual(AskKidResolver.mentioned(in: "how did Ava Rose sleep", kids: [ava, lucas]), [ava])
        let avaTwo = AskKidRef(id: "b", name: "Ava Jane")
        XCTAssertEqual(AskKidResolver.mentioned(in: "how did Ava Jane sleep", kids: [ava, avaTwo]), [avaTwo])
        XCTAssertEqual(AskKidResolver.mentioned(in: "how did Ava sleep", kids: [ava, avaTwo]), [])
    }

    func testReadQuestionsCoverEveryKidUnlessOneIsNamed() {
        let kids = [sam, lucas, zoe]
        XCTAssertEqual(AskKidResolver.readTargets(for: "when did each kid last eat", kids: kids), kids)
        XCTAssertEqual(AskKidResolver.readTargets(for: "how did the kids sleep", kids: kids), kids)
        XCTAssertEqual(AskKidResolver.readTargets(for: "how did Lucas sleep", kids: kids), [lucas])
        XCTAssertEqual(AskKidResolver.readTargets(for: "Sam and Zoe's diapers", kids: kids), [sam, zoe])
        XCTAssertEqual(AskKidResolver.readTargets(for: "anything", kids: []), [])
    }

    // MARK: - Which kid does a log request mean?

    func testOnlyChildIsAlwaysTheTarget() {
        XCTAssertEqual(AskKidResolver.actionTarget(named: nil, question: "log a diaper", kids: [sam]), .kid(sam))
        XCTAssertEqual(AskKidResolver.actionTarget(named: "the baby", question: nil, kids: [sam]), .kid(sam))
        XCTAssertEqual(AskKidResolver.actionTarget(named: "Nickname", question: nil, kids: [sam]), .kid(sam))
    }

    func testNoKidsAtAll() {
        XCTAssertEqual(AskKidResolver.actionTarget(named: "Sam", question: nil, kids: []), .noKids)
    }

    func testSeveralKidsUseTheNameFromTheRequest() {
        let kids = [sam, lucas]
        XCTAssertEqual(AskKidResolver.actionTarget(named: "Lucas", question: nil, kids: kids), .kid(lucas))
        XCTAssertEqual(AskKidResolver.actionTarget(named: "sam", question: "log a feed", kids: kids), .kid(sam))
    }

    func testSeveralKidsFallBackToTheNameInTheSentence() {
        let kids = [sam, lucas]
        XCTAssertEqual(AskKidResolver.actionTarget(named: nil, question: "Lucas just pooped, log it", kids: kids), .kid(lucas))
        XCTAssertEqual(AskKidResolver.actionTarget(named: "the baby", question: "log a diaper for Sam", kids: kids), .kid(sam))
    }

    func testSeveralKidsAndNoClearNameAsksWhich() {
        let kids = [sam, lucas]
        XCTAssertEqual(AskKidResolver.actionTarget(named: nil, question: "log a diaper", kids: kids), .askWhich(names: ["Sam", "Lucas"]))
        XCTAssertEqual(AskKidResolver.actionTarget(named: "", question: nil, kids: kids), .askWhich(names: ["Sam", "Lucas"]))
        XCTAssertEqual(AskKidResolver.actionTarget(named: "him", question: "log a diaper for him", kids: kids), .askWhich(names: ["Sam", "Lucas"]))
        // A typo or unknown name never silently picks a child.
        XCTAssertEqual(AskKidResolver.actionTarget(named: "Sammm", question: nil, kids: kids), .askWhich(names: ["Sam", "Lucas"]))
        // Two kids named in one request: offer just those two.
        XCTAssertEqual(
            AskKidResolver.actionTarget(named: nil, question: "log a feed for Sam and Zoe", kids: [sam, lucas, zoe]),
            .askWhich(names: ["Sam", "Zoë"])
        )
    }

    func testAskWhichMessageListsNames() {
        XCTAssertEqual(AskKidResolver.askWhichMessage(names: ["Sam", "Lucas"]), "Which kid is this for? Sam or Lucas.")
        XCTAssertEqual(AskKidResolver.askWhichMessage(names: ["Sam", "Lucas", "Zoë"]), "Which kid is this for? Sam, Lucas, or Zoë.")
        XCTAssertEqual(AskKidResolver.askWhichMessage(names: []), "Which kid is this for?")
    }

    func testBareAnswerAcceptsOnlyAChildName() {
        let kids = [sam, lucas]
        XCTAssertEqual(AskKidResolver.bareAnswer("Sam", kids: kids), sam)
        XCTAssertEqual(AskKidResolver.bareAnswer("for Lucas", kids: kids), lucas)
        XCTAssertEqual(AskKidResolver.bareAnswer("it's Sam's", kids: kids), sam)
        XCTAssertEqual(AskKidResolver.bareAnswer("lucas please!", kids: kids), lucas)
        XCTAssertNil(AskKidResolver.bareAnswer("when did Sam last eat", kids: kids))
        XCTAssertNil(AskKidResolver.bareAnswer("Sam and Lucas", kids: kids))
        XCTAssertNil(AskKidResolver.bareAnswer("what's on today", kids: kids))
    }

    // MARK: - Per-child facts

    private func feed(_ id: String, _ date: Date) -> JackFeedEvent {
        JackFeedEvent(id: id, start: date, kind: .bottle, bottleAmount: 4, bottleUnit: .oz, bottleType: nil, leftSeconds: nil, rightSeconds: nil)
    }

    private func samFacts(now: Date) -> AskKidFacts {
        AskKidFacts.make(
            id: "k1",
            name: "Sam",
            birthday: chicago(2026, 6, 10, 9),
            feeds: [feed("f1", chicago(2026, 11, 18, 8)), feed("f2", chicago(2026, 11, 18, 12))],
            diapers: [
                JackDiaperEvent(id: "d1", start: chicago(2026, 11, 18, 9), kind: .pee),
                JackDiaperEvent(id: "d2", start: chicago(2026, 11, 18, 13), kind: .poo),
                JackDiaperEvent(id: "d0", start: chicago(2026, 11, 17, 20), kind: .pee)
            ],
            sleeps: [JackSleepEvent(id: "s1", start: chicago(2026, 11, 18, 10), end: chicago(2026, 11, 18, 11, 30))],
            activeSleepStart: nil,
            latestGrowth: (chicago(2026, 11, 2, 10), 232, 26),
            highlights: [("First smile", chicago(2026, 10, 3, 9)), ("Rolled over", chicago(2026, 11, 5, 9)), ("Old news", chicago(2026, 8, 1, 9))],
            now: now,
            calendar: calendar
        )
    }

    func testFactsForOneChildSummarizeFeedsDiapersSleepGrowthAndHighlights() {
        let now = chicago(2026, 11, 18, 14)
        let facts = samFacts(now: now)
        XCTAssertEqual(facts.feedsToday, 2)
        XCTAssertEqual(facts.lastFeedDate, chicago(2026, 11, 18, 12))
        XCTAssertEqual(facts.diapersToday, 2)
        XCTAssertEqual(facts.lastDiaperDate, chicago(2026, 11, 18, 13))
        XCTAssertFalse(facts.isAsleep)
        XCTAssertEqual(facts.sleepSince, chicago(2026, 11, 18, 11, 30))
        XCTAssertEqual(facts.sleptLast24h, 90 * 60)
        XCTAssertEqual(facts.ageText, "5 mo")
        XCTAssertEqual(facts.recentHighlights, ["Rolled over (Nov 5)", "First smile (Oct 3)"])

        let line = facts.factsLine(now: now, calendar: calendar)
        XCTAssertTrue(line.hasPrefix("Sam (5 mo): last feed 2h ago, 2 feeds today"), line)
        XCTAssertTrue(line.contains("awake since 11:30 AM"), line)
        XCTAssertTrue(line.contains("slept 1 hr 30 min in last 24h"), line)
        XCTAssertTrue(line.contains("2 diapers today, last 1h ago"), line)
        XCTAssertTrue(line.contains("weight 14 lb 8 oz"), line)
        XCTAssertTrue(line.contains("length 26 in"), line)
        XCTAssertTrue(line.contains("recent: Rolled over (Nov 5); First smile (Oct 3)"), line)
    }

    func testActiveSleepCountsAsAsleepAndTowardTheLast24Hours() {
        let now = chicago(2026, 11, 18, 14)
        let facts = AskKidFacts.make(
            id: "k2", name: "Lucas", birthday: nil, feeds: [], diapers: [], sleeps: [],
            activeSleepStart: chicago(2026, 11, 18, 13), latestGrowth: nil, highlights: [], now: now, calendar: calendar
        )
        XCTAssertTrue(facts.isAsleep)
        XCTAssertEqual(facts.sleepSince, chicago(2026, 11, 18, 13))
        XCTAssertEqual(facts.sleptLast24h, 3600)
        let line = facts.factsLine(now: now, calendar: calendar)
        XCTAssertTrue(line.hasPrefix("Lucas: no feeds logged, 0 feeds today, asleep since 1:00 PM"), line)
    }

    func testAgeText() {
        let now = chicago(2026, 11, 18, 14)
        XCTAssertNil(AskKidFacts.ageText(birthday: nil, now: now, calendar: calendar))
        XCTAssertNil(AskKidFacts.ageText(birthday: chicago(2027, 1, 1, 9), now: now, calendar: calendar))
        XCTAssertEqual(AskKidFacts.ageText(birthday: chicago(2026, 11, 1, 9), now: now, calendar: calendar), "2 wk")
        XCTAssertEqual(AskKidFacts.ageText(birthday: chicago(2026, 11, 16, 9), now: now, calendar: calendar), "newborn")
        XCTAssertEqual(AskKidFacts.ageText(birthday: chicago(2024, 9, 18, 9), now: now, calendar: calendar), "2 yr 2 mo")
    }

    // MARK: - Model context covers every child

    func testModelFactsListEveryChildAndHouseholdData() {
        let now = chicago(2026, 11, 18, 14)
        let lucas = AskKidFacts(id: "k2", name: "Lucas", lastFeedDate: chicago(2026, 11, 18, 13, 30), feedsToday: 5, isAsleep: true, sleepSince: chicago(2026, 11, 18, 13, 40), diapersToday: 3)
        let input = AskDailyBriefInput(now: now, calendar: calendar, kidCount: 2)
        let facts = AskDailyBrief.modelFacts(
            input,
            todoTitles: ["Water plants"],
            groceryTitles: ["Milk"],
            pantryTitles: ["Rice"],
            eventLines: ["Pediatrician 3:00 PM"],
            kids: [samFacts(now: now), lucas]
        )
        XCTAssertTrue(facts.contains("To-dos: Water plants"))
        XCTAssertTrue(facts.contains("Groceries: Milk"))
        XCTAssertTrue(facts.contains("Pantry: Rice"))
        XCTAssertTrue(facts.contains("Next: Pediatrician 3:00 PM"))
        XCTAssertTrue(facts.contains("Kid Sam (5 mo): last feed 2h ago"), facts)
        XCTAssertTrue(facts.contains("Kid Lucas: last feed 30m ago, 5 feeds today, asleep since 1:40 PM"), facts)
        XCTAssertEqual(facts.components(separatedBy: "\nKid ").count, 3, "one Kid line per child")
    }

    func testModelFactsKeepAllKidLinesEvenWithLongHouseholdLists() {
        let now = chicago(2026, 11, 18, 14)
        let long = (1...20).map { "A very long household item title number \($0)" }
        let kids = (1...3).map { AskKidFacts(id: "k\($0)", name: "Kid\($0)", feedsToday: $0) }
        let facts = AskDailyBrief.modelFacts(
            AskDailyBriefInput(now: now, calendar: calendar, kidCount: 3),
            todoTitles: long, groceryTitles: long, pantryTitles: long, eventLines: long, kids: kids
        )
        for index in 1...3 {
            XCTAssertTrue(facts.contains("Kid Kid\(index):"), "missing kid \(index)")
        }
        XCTAssertLessThan(facts.count, 2000)
    }

    func testModelFactsWithoutKidFactsStillUseTheSingleKidLine() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(now: now, calendar: calendar, kidName: "Sam", kidCount: 1, lastFeedDate: chicago(2026, 11, 18, 12), diapersToday: 2)
        let facts = AskDailyBrief.modelFacts(input, todoTitles: [], groceryTitles: [], pantryTitles: [], eventLines: [])
        XCTAssertTrue(facts.contains("Kid Sam: last feed 2h ago, 2 diapers today"), facts)
    }

    // MARK: - Instant answers across children

    private func twoKids(now: Date) -> [AskKidFacts] {
        [
            AskKidFacts(id: "k1", name: "Sam", lastFeedDate: chicago(2026, 11, 18, 12), diapersToday: 2, lastDiaperDate: chicago(2026, 11, 18, 13)),
            AskKidFacts(id: "k2", name: "Lucas", lastFeedDate: chicago(2026, 11, 18, 13, 30), isAsleep: true, sleepSince: chicago(2026, 11, 18, 13, 40), lastDiaperDate: chicago(2026, 11, 18, 10))
        ]
    }

    func testInstantAnswersLabelEachChildWhenThereAreSeveral() {
        let now = chicago(2026, 11, 18, 14)
        let diaper = AskMultiKidAnswers.answer(.lastDiaper, kids: twoKids(now: now), now: now, calendar: calendar)
        XCTAssertEqual(diaper, "Sam: last diaper was 1h ago.\nLucas: last diaper was 4h ago.")
        let feed = AskMultiKidAnswers.answer(.nextFeed, kids: twoKids(now: now), now: now, calendar: calendar)
        XCTAssertEqual(feed, "Sam: last feed was 2h ago.\nLucas: last feed was 30m ago.")
        let sleep = AskMultiKidAnswers.answer(.lastSleep, kids: twoKids(now: now), now: now, calendar: calendar)
        XCTAssertEqual(sleep, "Sam: no sleep logged yet.\nLucas has been asleep 20 min.")
    }

    func testInstantAnswerForOneChildHasNoLabel() {
        let now = chicago(2026, 11, 18, 14)
        let one = [twoKids(now: now)[0]]
        XCTAssertEqual(AskMultiKidAnswers.answer(.lastDiaper, kids: one, now: now, calendar: calendar), "Last diaper was 1h ago.")
    }

    func testInstantAnswersIgnoreIntentsThatAreNotAboutAChild() {
        let now = chicago(2026, 11, 18, 14)
        XCTAssertNil(AskMultiKidAnswers.answer(.todos, kids: twoKids(now: now), now: now, calendar: calendar))
        XCTAssertNil(AskMultiKidAnswers.answer(.nextEvent, kids: twoKids(now: now), now: now, calendar: calendar))
        XCTAssertNil(AskMultiKidAnswers.answer(.lastDiaper, kids: [], now: now, calendar: calendar))
    }

    // MARK: - Parser and chips

    func testEachKidLastEatQuestionsAreRecognized() {
        let family = AskFamilyContext(adults: [], kidNames: ["Sam", "Lucas"])
        for phrase in ["When did each kid last eat?", "when did the kids last eat", "When did both kids last eat?", "when did everyone last eat", "When did Lucas last eat?", "when did all the kids eat"] {
            XCTAssertEqual(AskCommandParser.parse(phrase, family: family), .lastFeed, phrase)
        }
        XCTAssertEqual(AskCommandParser.parse("log a diaper", family: family), .logDiaper(kind: .pee, kidName: nil))
        XCTAssertEqual(AskCommandParser.parse("log a wet diaper for Lucas", family: family), .logDiaper(kind: .pee, kidName: "Lucas"))
    }

    func testChipsNeverNameOneChildWhenThereAreSeveral() {
        let now = chicago(2026, 11, 18, 14)
        let input = AskDailyBriefInput(now: now, calendar: calendar, kidCount: 2)
        XCTAssertTrue(AskDailyBrief.suggestions(input, limit: 5).contains("When did each kid last eat?"))
        XCTAssertTrue(AskSuggestions.followUps(after: .diaper, kidName: "Sam", kidCount: 2).contains("When did each kid last eat?"))
        XCTAssertFalse(AskSuggestions.starters(kidName: "Sam", kidCount: 2).contains { $0.contains("Sam") })
        XCTAssertTrue(AskSuggestions.starters(kidName: "Sam", kidCount: 1).contains { $0.contains("Sam") })
    }
}
