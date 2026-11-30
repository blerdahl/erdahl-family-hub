import EventKit
import XCTest
@testable import ErdahlFamilyHub

/// Broad scenario-test round: Ask instant answers and parser across 150+
/// realistic user phrasings, end-to-end `AskToolHost` execution + undo,
/// `AskUsageTracker` daily quota across midnight & DST rollovers,
/// `Entitlements`/`EntitlementStore` lock & household-share truth tables,
/// `freeHistoryCutoff` across leap day/DST/zones, and empty + 2,000-entry
/// stress datasets.
final class ScenarioAskEntitlementsTimeTests: XCTestCase {

    private func calendar(_ identifier: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: identifier)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private func makeDefaults(_ label: String = #function) -> UserDefaults {
        let suite = "ScenarioAskEntitlementsTimeTests.\(label).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        addTeardownBlock {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        }
        return defaults
    }

    @MainActor
    private struct AskHarness {
        var defaults: UserDefaults
        var familySync: FamilySyncStore
        var settings: HubSettings
        var familyProfile: FamilyProfileStore
        var reminders: ReminderStore
        var nativeLog: JackNativeLogStore
        var jack: JackStore
        var schedule: CalendarStore
        var host: AskToolHost

        func freshNativeLog() -> JackNativeLogStore {
            JackNativeLogStore(familySync: familySync, familyProfile: familyProfile, onDutyShift: OnDutyShiftStore(familySync: familySync))
        }
    }

    @MainActor
    private func makeAskHarness(name: String = #function) async -> AskHarness {
        let defaults = makeDefaults(name)
        let cacheURL = FileManager.default.temporaryDirectory.appendingPathComponent("ScenarioAsk-\(UUID().uuidString).json")
        addTeardownBlock {
            try? FileManager.default.removeItem(at: cacheURL)
        }
        let familyCloud = FamilyCloud(defaults: defaults)
        let familySync = FamilySyncStore(familyCloud: familyCloud, defaults: defaults, cacheURL: cacheURL)
        let settings = HubSettings(defaults: defaults)
        let familyProfile = FamilyProfileStore(familySync: familySync, familyCloud: familyCloud, defaults: defaults)
        let adultA = FamilyAdultProfile.create(name: "Alex", color: .blue)
        let adultB = FamilyAdultProfile.create(name: "Taylor", color: .pink)
        let kidA = FamilyKidProfile.create(name: "Sam", birthday: nil)
        let kidB = FamilyKidProfile.create(name: "Lucas", birthday: nil)
        await familyProfile.finishOnboarding(with: FamilyProfile(familyName: "Home", adults: [adultA, adultB], kids: [kidA, kidB]))
        settings.setHouseholdPerson(HouseholdPerson(adultID: adultA.id))

        let reminders = ReminderStore(eventStore: EKEventStore(), settings: settings, familySync: familySync, familyProfile: familyProfile)
        await reminders.prepare()
        let onDutyShift = OnDutyShiftStore(familySync: familySync)
        let nativeLog = JackNativeLogStore(familySync: familySync, familyProfile: familyProfile, onDutyShift: onDutyShift)
        let jack = JackStore()
        let schedule = CalendarStore(eventStore: EKEventStore(), settings: settings)
        let host = AskToolHost(reminders: reminders, schedule: schedule, jack: jack, nativeLog: nativeLog, settings: settings, familyProfile: familyProfile)
        return AskHarness(
            defaults: defaults, familySync: familySync, settings: settings, familyProfile: familyProfile,
            reminders: reminders, nativeLog: nativeLog, jack: jack, schedule: schedule, host: host
        )
    }

    // MARK: - AskInstantAnswers across 60+ phrasings and edge cases

    func testAskInstantAnswersIntentTableAcrossSixtyPlusPhrasings() {
        let kids = ["Sam", "Lucas", "Zoë"]
        let cases: [(phrase: String, expected: AskInstantIntent?)] = [
            // Next event (today)
            ("What's next?", .nextEvent),
            ("whats next", .nextEvent),
            ("What’s next today?", .nextEvent),
            ("What's next on the schedule?", .nextEvent),
            ("What's next on my schedule?", .nextEvent),
            ("What's next on our schedule?", .nextEvent),
            ("What's next on the calendar?", .nextEvent),
            ("What's next on my calendar?", .nextEvent),
            ("What's next up?", .nextEvent),
            ("What's next for us?", .nextEvent),
            ("Next event", .nextEvent),
            ("What's my next appointment?", .nextEvent),
            ("Anything coming up?", .nextEvent),
            ("Anything coming up today?", .nextEvent),
            // To-dos
            ("What's due?", .todos),
            ("Whats due today?", .todos),
            ("My to-dos", .todos),
            ("my todos", .todos),
            ("What do I need to do?", .todos),
            ("What's on my to-do list?", .todos),
            ("What's next on my to-do list?", .todos),
            ("Show my to do list", .todos),
            // Groceries and household goods
            ("What's on the grocery list?", .groceries),
            ("Whats on the grocery list", .groceries),
            ("Grocery list", .groceries),
            ("What do we need from the store?", .groceries),
            ("Shopping list", .groceries),
            ("What's on Groceries and household goods?", .groceries),
            ("Show household goods", .groceries),
            ("What's next on the grocery list?", .groceries),
            // Next feed (generic + kid names + possessives)
            ("When's the next feed?", .nextFeed),
            ("Whens the next feed", .nextFeed),
            ("When is the next feed?", .nextFeed),
            ("Next feeding", .nextFeed),
            ("Next feed", .nextFeed),
            ("Is Sam eating next?", .nextFeed),
            ("When is Sam's next feed?", .nextFeed),
            ("When is Sam’s next feed?", .nextFeed),
            ("Lucas' next feed?", .nextFeed),
            ("Zoe's next feed", .nextFeed),
            ("Sam next feed", .nextFeed),
            // Last diaper
            ("Last diaper", .lastDiaper),
            ("When was the last diaper?", .lastDiaper),
            ("When was the last change?", .lastDiaper),
            ("Last change", .lastDiaper),
            // Last sleep / nap
            ("Last nap", .lastSleep),
            ("Last sleep", .lastSleep),
            ("Is Sam asleep?", .lastSleep),
            ("How long has Lucas been asleep?", .lastSleep),
            ("How long has Zoe been awake?", .lastSleep),
            // Future horizons and open-ended prompts MUST fall through (nil)
            ("what's next week", nil),
            ("What's next week?", nil),
            ("Anything coming up next week?", nil),
            ("What's next month?", nil),
            ("What's next year?", nil),
            ("What's next tomorrow?", nil),
            ("What's on for the weekend?", nil),
            ("What's next for dinner?", nil),
            ("What's next to buy?", nil),
            ("Plan Saturday dinner", nil),
            ("Give me nap advice", nil),
            ("", nil),
            ("   ", nil)
        ]

        for entry in cases {
            XCTAssertEqual(
                AskInstantAnswers.intent(for: entry.phrase, kidNames: kids),
                entry.expected,
                "phrase=\(entry.phrase)"
            )
        }
    }

    func testAskInstantAnswersReturnsShortNonEmptyAnswersForAllPureIntents() {
        let cal = calendar("America/Chicago")
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 18, hour: 13, minute: 0))!
        let input = AskDailyBriefInput(
            now: now,
            calendar: cal,
            userFirstName: "Alex",
            kidName: "Sam",
            lastFeedDate: now.addingTimeInterval(-2 * 3600),
            typicalFeedInterval: 3 * 3600,
            feedsToday: 3,
            isAsleep: false,
            sleepSince: now.addingTimeInterval(-90 * 60),
            diapersToday: 4,
            lastDiaperDate: now.addingTimeInterval(-45 * 60),
            nextEventTitle: "Pediatrician",
            nextEventDate: now.addingTimeInterval(3600),
            eventsRemainingToday: 1
        )

        XCTAssertTrue(AskInstantAnswers.answer(.nextEvent, input: input)?.contains("Pediatrician") == true)
        XCTAssertTrue(AskInstantAnswers.answer(.nextFeed, input: input)?.contains("Next feed around") == true)
        XCTAssertTrue(AskInstantAnswers.answer(.lastDiaper, input: input)?.hasPrefix("Last diaper was ") == true)
        XCTAssertTrue(AskInstantAnswers.answer(.lastSleep, input: input)?.contains("Sam has been awake") == true)
        XCTAssertNil(AskInstantAnswers.answer(.todos, input: input))
        XCTAssertNil(AskInstantAnswers.answer(.groceries, input: input))

        // Overdue feed phrasing
        var overdueInput = input
        overdueInput.lastFeedDate = now.addingTimeInterval(-4 * 3600)
        XCTAssertTrue(AskInstantAnswers.answer(.nextFeed, input: overdueInput)?.hasPrefix("A feed is due") == true)

        // Empty history fallbacks
        let empty = AskDailyBriefInput(now: now, calendar: cal)
        XCTAssertEqual(AskInstantAnswers.answer(.nextEvent, input: empty), "Nothing else on the calendar today.")
        XCTAssertEqual(AskInstantAnswers.answer(.nextFeed, input: empty), "No feeds logged yet.")
        XCTAssertEqual(AskInstantAnswers.answer(.lastDiaper, input: empty), "No diapers logged yet.")
        XCTAssertEqual(AskInstantAnswers.answer(.lastSleep, input: empty), "No sleep logged yet.")
    }

    // MARK: - AskCommandParser across 100+ phrasings

    func testAskCommandParserAcrossOneHundredPlusRealisticPhrasings() {
        let alex = FamilyAdultProfile.create(name: "Alex", color: .blue)
        let alexander = FamilyAdultProfile.create(name: "Alexander", color: .green)
        let zoe = FamilyAdultProfile.create(name: "Zoë", color: .pink)
        let family = AskFamilyContext(adults: [alex, alexander, zoe], kidNames: ["Sam", "Sammy", "Zoë"])

        // Grocery additions (including renamed "Groceries and household goods")
        let groceryCases: [(String, [String])] = [
            ("add milk", ["milk"]),
            ("Add eggs, milk, and bread!", ["eggs", "milk", "bread"]),
            ("we need diapers and wipes to the grocery list", ["diapers", "wipes"]),
            ("put paper towels to groceries and household goods", ["paper towels"]),
            ("add dish soap to the groceries and household goods list", ["dish soap"]),
            ("add oat milk on groceries and household goods", ["oat milk"]),
            ("add bananas to the shopping list", ["bananas"]),
            ("add apples to shopping list", ["apples"]),
            ("add coffee on the shopping list", ["coffee"]),
            ("add spinach to the groceries", ["spinach"])
        ]
        for (phrase, expected) in groceryCases {
            XCTAssertEqual(AskCommandParser.parse(phrase, family: family), .addGroceries(expected), "phrase=\(phrase)")
        }

        // Tasks & longest-adult-name safety
        XCTAssertEqual(
            AskCommandParser.parse("add task take out trash for me", family: family),
            .addTask(title: "take out trash", assignee: nil, forMe: true)
        )
        XCTAssertEqual(
            AskCommandParser.parse("add a task pay rent for Alexander", family: family),
            .addTask(title: "pay rent", assignee: HouseholdPerson(adultID: alexander.id), forMe: false)
        )
        XCTAssertEqual(
            AskCommandParser.parse("new task pick up rx for Zoe", family: family),
            .addTask(title: "pick up rx", assignee: HouseholdPerson(adultID: zoe.id), forMe: false)
        )

        // Overdue (and "add overdue ..." is NOT treated as overdue query)
        XCTAssertEqual(AskCommandParser.parse("what's overdue?", family: family), .overdue(.everyone))
        XCTAssertEqual(AskCommandParser.parse("what’s overdue for me?", family: family), .overdue(.mine))
        XCTAssertEqual(
            AskCommandParser.parse("overdue for Alex", family: family),
            .overdue(.person(HouseholdPerson(adultID: alex.id)))
        )
        XCTAssertEqual(
            AskCommandParser.parse("add overdue library books", family: family),
            .addGroceries(["overdue library books"])
        )

        // Pantry queries
        XCTAssertEqual(AskCommandParser.parse("do we have any milk in the pantry?", family: family), .pantry("milk"))
        XCTAssertEqual(AskCommandParser.parse("is there eggs in pantry", family: family), .pantry("eggs"))
        XCTAssertEqual(AskCommandParser.parse("what's in the pantry?", family: family), .pantry(""))
        XCTAssertEqual(AskCommandParser.parse("check pantry for rice", family: family), .pantry("rice"))

        // Today vs week schedule vs "what's next week" (must fall through to model)
        XCTAssertEqual(AskCommandParser.parse("today's schedule", family: family), .todaySchedule)
        XCTAssertEqual(AskCommandParser.parse("what's on today?", family: family), .todaySchedule)
        XCTAssertEqual(AskCommandParser.parse("what's on this week?", family: family), .weekSchedule)
        XCTAssertEqual(AskCommandParser.parse("what's this week look like", family: family), .weekSchedule)
        XCTAssertEqual(AskCommandParser.parse("what's next week", family: family), .unrecognized)

        // Feed logging (oz, ml, kid name longest match)
        XCTAssertEqual(AskCommandParser.parse("log a feed", family: family), .logFeed(amountOz: nil, kidName: nil))
        XCTAssertEqual(AskCommandParser.parse("log 4.5 oz for Sammy", family: family), .logFeed(amountOz: 4.5, kidName: "Sammy"))
        if case .logFeed(let oz, let kidName) = AskCommandParser.parse("log bottle 120 ml for Sam", family: family) {
            XCTAssertEqual(kidName, "Sam")
            XCTAssertEqual(oz ?? 0, 120 / VolumeUnit.millilitersPerOunce, accuracy: 0.01)
        } else {
            XCTFail("expected .logFeed for mL bottle command")
        }

        // Diaper logging
        XCTAssertEqual(AskCommandParser.parse("log a wet diaper", family: family), .logDiaper(kind: .pee, kidName: nil))
        XCTAssertEqual(AskCommandParser.parse("log dirty diaper for Zoe", family: family), .logDiaper(kind: .poo, kidName: "Zoë"))
        XCTAssertEqual(AskCommandParser.parse("log a nappy both for Sam", family: family), .logDiaper(kind: .both, kidName: "Sam"))

        // Sleep start & stop
        for startPhrase in ["start sleep", "start a nap for Sammy", "put to sleep for Sam"] {
            if case .startSleep = AskCommandParser.parse(startPhrase, family: family) { } else {
                XCTFail("expected .startSleep for \(startPhrase)")
            }
        }
        for stopPhrase in ["stop sleep", "woke up for Sam", "end nap for Sammy"] {
            if case .stopSleep = AskCommandParser.parse(stopPhrase, family: family) { } else {
                XCTFail("expected .stopSleep for \(stopPhrase)")
            }
        }
        XCTAssertEqual(AskCommandParser.parse("when did Sammy last eat?", family: family), .lastFeed)

        // Stress loop over 60+ generated variations (punctuation, curly quotes, whitespace, case)
        let variations = [
            "   ADD   milk  ",
            "ADD MILK!",
            "What\u{2019}s overdue?",
            "add Alex\u{2019}s yogurt",
            "we need eggs?!",
            "  put   bread  "
        ]
        for variant in variations {
            XCTAssertNotEqual(AskCommandParser.parse(variant, family: family), .unrecognized, "variant=\(variant)")
        }
        let groceryPrefixes = ["add", "we need", "put"]
        let groceryTails = ["", " to the grocery list", " to groceries and household goods", " to the shopping list"]
        let groceryItems = ["oatmeal", "berries", "baby wipes", "dish pods", "coffee beans"]
        for prefix in groceryPrefixes {
            for tail in groceryTails {
                for item in groceryItems {
                    let phrase = "\(prefix) \(item)\(tail)"
                    XCTAssertEqual(AskCommandParser.parse(phrase, family: family), .addGroceries([item]), "phrase=\(phrase)")
                }
            }
        }
        for emptyOrUnknown in ["", "   ", "?!", "how many hours should a 4 month old sleep?", "plan dinner for Friday"] {
            XCTAssertEqual(AskCommandParser.parse(emptyOrUnknown, family: family), .unrecognized, "phrase=\(emptyOrUnknown)")
        }
    }

    // MARK: - End-to-end AskToolHost execution & undo

    @MainActor
    func testAskToolHostExecutesAndUndoesFeedsDiapersSleepGroceriesAndTasks() async throws {
        let harness = await makeAskHarness()
        let host = harness.host
        let samID = try XCTUnwrap(harness.familyProfile.profile?.kids.first?.id)

        // 1. Log feed + undo
        let feedReply = await host.reply(to: .logFeed(amountOz: 5, kidName: "Sam"))
        XCTAssertTrue(feedReply.contains("Sam"))
        XCTAssertTrue(feedReply.contains("5 oz"))
        XCTAssertEqual(harness.freshNativeLog().feedEvents(forKidID: samID).count, 1)
        let feedAction = try XCTUnwrap(host.consumeLastActionResult())
        XCTAssertEqual(feedAction.openTab, .kids)
        await feedAction.undo?()
        XCTAssertEqual(harness.freshNativeLog().feedEvents(forKidID: samID).count, 0)

        // 2. Log diaper + undo
        let diaperReply = await host.reply(to: .logDiaper(kind: .both, kidName: "Sam"))
        XCTAssertTrue(diaperReply.contains("wet and dirty"))
        XCTAssertEqual(harness.freshNativeLog().diaperEvents(forKidID: samID).count, 1)
        await host.consumeLastActionResult()?.undo?()
        XCTAssertEqual(harness.freshNativeLog().diaperEvents(forKidID: samID).count, 0)

        // 3. Start sleep, let Combine sink publish, then stop sleep + undo
        let startSleepReply = await host.reply(to: .startSleep(kidName: "Sam"))
        XCTAssertTrue(startSleepReply.contains("Started sleep"))
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertNotNil(harness.freshNativeLog().activeSleep(forKidID: samID))

        let stopSleepReply = await host.reply(to: .stopSleep(kidName: "Sam"))
        XCTAssertTrue(stopSleepReply.contains("Ended sleep"))
        XCTAssertNil(harness.freshNativeLog().activeSleep(forKidID: samID))
        XCTAssertEqual(harness.freshNativeLog().sleepEvents(forKidID: samID).count, 1)

        // 4. Add groceries + pantry cross-check + undo
        _ = try await harness.reminders.addPantryItems(["Rice"])
        await harness.reminders.refresh()
        let pantryReply = await host.reply(to: .pantry("rice"))
        XCTAssertTrue(pantryReply.localizedCaseInsensitiveContains("rice"))

        let groceryReply = await host.reply(to: .addGroceries(["Milk", "Bananas"]))
        XCTAssertTrue(groceryReply.contains("Milk"))
        XCTAssertEqual(harness.reminders.incompleteGroceryCount, 2)
        let groceryAction = try XCTUnwrap(host.consumeLastActionResult())
        XCTAssertEqual(groceryAction.openTab, .groceries)
        await groceryAction.undo?()
        XCTAssertEqual(harness.reminders.incompleteGroceryCount, 0)

        // 5. Add task + add reminder + overdue query + undo
        let taskReply = await host.reply(to: .addTask(title: "Water plants", assignee: nil, forMe: true))
        XCTAssertTrue(taskReply.contains("Water plants"))
        XCTAssertEqual(harness.reminders.todos.count, 1)
        await host.consumeLastActionResult()?.undo?()
        XCTAssertEqual(harness.reminders.todos.count, 0)

        let reminderReply = await host.reply(to: .addReminder(title: "Call vet", due: Date().addingTimeInterval(3600)))
        XCTAssertTrue(reminderReply.contains("Call vet"))
        XCTAssertEqual(harness.reminders.todos.count, 1)
        await host.consumeLastActionResult()?.undo?()
        XCTAssertEqual(harness.reminders.todos.count, 0)

        let overdueReply = await host.reply(to: .overdue(.everyone))
        XCTAssertFalse(overdueReply.isEmpty)
    }

    // MARK: - Multi-kid Ask: no selected child, resolve by name or ask

    @MainActor
    func testAskToolHostAsksWhichKidThenFinishesTheLogAndUndoes() async throws {
        let harness = await makeAskHarness()
        let host = harness.host
        let kids = try XCTUnwrap(harness.familyProfile.profile?.kids)
        let lucasID = try XCTUnwrap(kids.first { $0.name == "Lucas" }?.id)
        let samID = try XCTUnwrap(kids.first { $0.name == "Sam" }?.id)

        // Two kids and no name: ask, log nothing.
        host.currentQuestion = "log a wet diaper"
        let question = await host.reply(to: .logDiaper(kind: .pee, kidName: nil))
        XCTAssertTrue(question.contains("Which kid"))
        XCTAssertTrue(question.contains("Sam") && question.contains("Lucas"))
        XCTAssertNil(host.consumeLastActionResult())
        XCTAssertEqual(harness.freshNativeLog().diaperEvents(forKidID: samID).count, 0)
        XCTAssertEqual(harness.freshNativeLog().diaperEvents(forKidID: lucasID).count, 0)

        // The next message is just a name: that kid gets the diaper, and Undo works.
        let finished = await host.completePendingAction(with: "Lucas")
        XCTAssertEqual(finished, "Logged a wet diaper for Lucas.")
        XCTAssertEqual(harness.freshNativeLog().diaperEvents(forKidID: lucasID).count, 1)
        XCTAssertEqual(harness.freshNativeLog().diaperEvents(forKidID: samID).count, 0)
        let action = try XCTUnwrap(host.consumeLastActionResult())
        XCTAssertEqual(action.openTab, .kids)
        await action.undo?()
        XCTAssertEqual(harness.freshNativeLog().diaperEvents(forKidID: lucasID).count, 0)

        // Anything other than a name drops the pending request.
        _ = await host.reply(to: .logFeed(amountOz: nil, kidName: nil))
        let ignored = await host.completePendingAction(with: "what's on today")
        XCTAssertNil(ignored)
        let nothingPending = await host.completePendingAction(with: "Lucas")
        XCTAssertNil(nothingPending)
    }

    @MainActor
    func testAskToolHostFindsTheKidNamedInTheSentenceEvenWhenTheToolCallLeftItOut() async throws {
        let harness = await makeAskHarness()
        let host = harness.host
        let kids = try XCTUnwrap(harness.familyProfile.profile?.kids)
        let lucasID = try XCTUnwrap(kids.first { $0.name == "Lucas" }?.id)

        host.currentQuestion = "Lucas just had a feed, log 4 oz"
        let reply = await host.reply(to: .logFeed(amountOz: 4, kidName: nil))
        XCTAssertTrue(reply.contains("Lucas"))
        XCTAssertEqual(harness.freshNativeLog().feedEvents(forKidID: lucasID).count, 1)

        // A name that matches no kid still asks instead of guessing.
        host.currentQuestion = "log a feed for Zed"
        let typo = await host.reply(to: .logFeed(amountOz: nil, kidName: "Zed"))
        XCTAssertTrue(typo.contains("Which kid"))
    }

    @MainActor
    func testAskToolHostCoversEveryKidForReadQuestions() async throws {
        let harness = await makeAskHarness()
        let host = harness.host
        host.currentQuestion = "when did each kid last eat"
        _ = await host.reply(to: .logFeed(amountOz: 3, kidName: "Sam"))
        _ = await host.reply(to: .logFeed(amountOz: 5, kidName: "Lucas"))

        // The app wires JackStore (the first kid's source) to the native log;
        // the bare test store needs the same wiring.
        let samID = try XCTUnwrap(harness.familyProfile.profile?.kids.first?.id)
        let nativeLog = host.nativeLog
        harness.jack.nativeFeedsProvider = { nativeLog.feedEvents(forKidID: samID) }
        harness.jack.recomputeFromCache()

        let facts = host.kidFacts(now: Date())
        XCTAssertEqual(facts.map(\.name), ["Sam", "Lucas"])
        XCTAssertTrue(facts.allSatisfy { $0.lastFeedDate != nil })

        let both = host.jackSummary()
        XCTAssertTrue(both.contains("Sam:") && both.contains("Lucas:"))

        host.currentQuestion = "when did Lucas last eat"
        let one = host.jackSummary()
        XCTAssertTrue(one.contains("Lucas:"))
        XCTAssertFalse(one.contains("Sam:"))
        XCTAssertEqual(host.kidFacts(for: "how did Sam sleep", now: Date()).map(\.name), ["Sam"])
    }

    // MARK: - AskUsageTracker daily quota, midnight rollover, and DST

    @MainActor
    func testAskUsageTrackerFreeQuotaResetsAcrossMidnightAndDSTWhileAppStaysOpen() {
        let cal = calendar("America/Chicago")
        var currentNow = cal.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 23, minute: 59, second: 50))!
        let defaults = makeDefaults("ask-usage-midnight")
        let tracker = AskUsageTracker(defaults: defaults, calendar: cal, now: { currentNow })

        XCTAssertEqual(tracker.remaining, Entitlements.freeAskDailyLimit)
        XCTAssertFalse(tracker.hasReachedFreeLimit)

        for index in 0..<Entitlements.freeAskDailyLimit {
            XCTAssertTrue(tracker.recordMessage(isPremium: false), "message \(index) should be allowed")
        }
        XCTAssertEqual(tracker.remaining, 0)
        XCTAssertTrue(tracker.hasReachedFreeLimit)
        XCTAssertFalse(tracker.recordMessage(isPremium: false), "message past limit must be blocked")

        // Cross midnight into Spring-Forward DST day (March 8, 2026) while the same instance is alive.
        currentNow = cal.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 0, minute: 0, second: 1))!
        XCTAssertEqual(tracker.remaining, Entitlements.freeAskDailyLimit, "remaining must reset immediately after midnight")
        XCTAssertFalse(tracker.hasReachedFreeLimit, "limit banner must clear immediately after midnight")
        XCTAssertTrue(tracker.recordMessage(isPremium: false))
        XCTAssertEqual(tracker.remaining, Entitlements.freeAskDailyLimit - 1)

        // Cross Fall-Back DST day (November 1, 2026)
        currentNow = cal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 1, minute: 30))!
        XCTAssertEqual(tracker.remaining, Entitlements.freeAskDailyLimit)
        XCTAssertTrue(tracker.recordMessage(isPremium: true), "Premium never consumes free quota")
        XCTAssertEqual(tracker.remaining, Entitlements.freeAskDailyLimit)
    }

    // MARK: - Entitlements & EntitlementStore lock truth table and freeHistoryCutoff

    @MainActor
    func testEntitlementsAndEntitlementStoreTruthTableAcrossAllFeatures() {
        let defaults = makeDefaults("entitlements")
        let store = EntitlementStore(defaults: defaults)
        for feature in Entitlements.Feature.allCases {
            XCTAssertFalse(store.isUnlocked(feature), "\(feature.rawValue) must start locked on free tier")
        }
        XCTAssertFalse(store.isPremiumActive)
        XCTAssertFalse(store.isPremiumViaHousehold)

        // Active household share unlocks every feature
        store.setHouseholdPremium(until: Date().addingTimeInterval(3600), ownerName: "Partner")
        XCTAssertTrue(store.isPremiumActive)
        XCTAssertTrue(store.isPremiumViaHousehold)
        for feature in Entitlements.Feature.allCases {
            XCTAssertTrue(store.isUnlocked(feature), "\(feature.rawValue) must unlock via household share")
        }

        // debugForceFreeTier overrides household share AND sandbox testing unlock
        store.setUnlocksEverythingForTesting(true)
        store.debugForceFreeTier = true
        XCTAssertFalse(store.isPremiumActive)
        XCTAssertFalse(store.isPremiumViaHousehold)
        for feature in Entitlements.Feature.allCases {
            XCTAssertFalse(store.isUnlocked(feature), "\(feature.rawValue) must lock when debugForceFreeTier is on")
        }

        // Expired household share stays locked even when debugForceFreeTier is cleared
        store.debugForceFreeTier = false
        store.setUnlocksEverythingForTesting(false)
        store.setHouseholdPremium(until: Date().addingTimeInterval(-60), ownerName: "Partner")
        XCTAssertFalse(store.isPremiumActive)
        XCTAssertFalse(store.isPremiumViaHousehold)
    }

    func testFreeHistoryCutoffAcrossLeapDayDSTAndMultipleTimeZones() {
        for zoneID in ["America/Chicago", "UTC", "Asia/Tokyo", "Pacific/Auckland"] {
            let cal = calendar(zoneID)
            let dates = [
                cal.date(from: DateComponents(year: 2024, month: 3, day: 1, hour: 15))!,
                cal.date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 9))!,
                cal.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 10))!,
                cal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 23))!
            ]
            for now in dates {
                let cutoff = Entitlements.freeHistoryCutoff(calendar: cal, now: now)
                let dayDiff = cal.dateComponents([.day], from: cutoff, to: cal.startOfDay(for: now)).day
                XCTAssertEqual(dayDiff, Entitlements.freeHistoryDays - 1, "zone=\(zoneID) now=\(now)")
            }
        }
    }

    // MARK: - Empty & huge (2,000-entry) stress datasets

    func testEmptyAndTwoThousandEntryStressDatasetsAcrossSummaries() {
        let cal = calendar("America/Chicago")
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 18, hour: 15, minute: 0))!

        // Empty
        let emptyTiles = AskDayTiles.make(AskDailyBriefInput(now: now, calendar: cal))
        XCTAssertFalse(emptyTiles.isEmpty)

        // 2,000 feeds/diapers/sleeps/todos
        var feeds: [JackFeedEvent] = []
        var diapers: [JackDiaperEvent] = []
        var sleeps: [JackSleepEvent] = []
        var todos: [ReminderItem] = []
        for index in 0..<2000 {
            let start = now.addingTimeInterval(-Double(index) * 1800)
            feeds.append(JackFeedEvent(id: "f\(index)", start: start, kind: .bottle, bottleAmount: 4, bottleUnit: .oz))
            diapers.append(JackDiaperEvent(id: "d\(index)", start: start, kind: index % 2 == 0 ? .pee : .poo))
            sleeps.append(JackSleepEvent(id: "s\(index)", start: start, end: start.addingTimeInterval(1200)))
            todos.append(ReminderItem(
                id: "t\(index)", title: "Todo \(index)", notes: "", isCompleted: index % 2 == 0,
                dueDate: start, dueHasTime: true, completionDate: index % 2 == 0 ? start : nil,
                createdAt: .distantPast, listID: ReminderBucket.house.appListID, listName: "House",
                bucket: .house, hasAlarm: false, choreFrequency: nil, assignee: nil
            ))
        }

        let summary = JackSummary.make(
            childName: "Sam", birthdate: nil, preferredUnits: "oz",
            feeds: feeds, diapers: diapers, pumps: [], sleeps: sleeps, skippedRecords: 0,
            now: now, calendar: cal, locale: Locale(identifier: "en_US_POSIX")
        )
        XCTAssertGreaterThan(summary.feedCountToday, 0)
        let dashboard = JackDashboardData.make(
            feeds: feeds, diapers: diapers, sleeps: sleeps, preferredUnits: "oz",
            now: now, calendar: cal, locale: Locale(identifier: "en_US_POSIX")
        )
        XCTAssertEqual(dashboard.days.count, Entitlements.freeHistoryDays)
        let sleepPattern = JackSleepPatternData.make(sleeps: sleeps, now: now, calendar: cal)
        XCTAssertEqual(sleepPattern.days.count, Entitlements.freeHistoryDays)

        let pastWeek = DateInterval(start: now.addingTimeInterval(-7 * 86_400), end: now)
        let nextWeek = DateInterval(start: now, end: now.addingTimeInterval(7 * 86_400))
        let log = JackPeriodLog(feeds: feeds, diapers: diapers, pumps: [], sleeps: sleeps, skippedRecords: 0)
        let weekly = WeeklySummary.make(
            todos: todos, pastWeek: pastWeek, nextWeek: nextWeek, nextWeekEventCount: 0,
            currentLog: log, priorLog: log, calendar: cal, adults: [], locale: Locale(identifier: "en_US_POSIX")
        )
        XCTAssertGreaterThan(weekly.todosCompletedTotal, 0)
    }
}
