import XCTest
@testable import ErdahlFamilyHub

final class AssigneeTagTests: XCTestCase {
    func testReadsASingleAssignmentLine() {
        XCTAssertEqual(AssigneeTag.person(in: "Assigned: Alex", adults: FamilyProfile.testFamily.adults), .seededBen)
        XCTAssertEqual(AssigneeTag.person(in: "  assigned: SAM  ", adults: FamilyProfile.testFamily.adults), .seededJordyn)
        XCTAssertEqual(AssigneeTag.person(in: "Buy milk\r\nAssigned: Sam\r\nOrganic", adults: FamilyProfile.testFamily.adults), .seededJordyn)
    }

    func testIgnoresNamesThatAreNotKnownAdults() {
        XCTAssertNil(AssigneeTag.person(in: "Assigned: Alexander", adults: FamilyProfile.testFamily.adults))
        XCTAssertNil(AssigneeTag.person(in: "Assigned: Alex extra", adults: FamilyProfile.testFamily.adults))
        XCTAssertNil(AssigneeTag.person(in: "See Assigned: Alex today", adults: FamilyProfile.testFamily.adults))
        XCTAssertNil(AssigneeTag.person(in: "Assigned:", adults: FamilyProfile.testFamily.adults))
        XCTAssertNil(AssigneeTag.person(in: "", adults: FamilyProfile.testFamily.adults))
    }

    func testFirstAssignmentWinsUntilItIsRewritten() {
        XCTAssertEqual(AssigneeTag.person(in: "Assigned: Sam\nAssigned: Alex", adults: FamilyProfile.testFamily.adults), .seededJordyn)
    }

    func testApplyingAPersonLeavesTheOtherLinesIntact() {
        XCTAssertEqual(
            AssigneeTag.notes(applying: .seededBen, to: "Buy milk\nAssigned: Sam\nOrganic", adults: FamilyProfile.testFamily.adults),
            "Buy milk\nOrganic\nAssigned: seeded-adult-ben"
        )
        XCTAssertEqual(AssigneeTag.body(in: "Buy milk\nOrganic\nAssigned: Alex"), "Buy milk\nOrganic")
    }

    func testClearingTheAssignmentRemovesOnlyThatLine() {
        XCTAssertEqual(
            AssigneeTag.notes(applying: nil, to: "Hello\nAssigned: Alex\n", adults: FamilyProfile.testFamily.adults),
            "Hello"
        )
        XCTAssertEqual(AssigneeTag.notes(applying: .seededJordyn, to: "Hello", adults: FamilyProfile.testFamily.adults), "Hello\nAssigned: seeded-adult-jordyn")
        XCTAssertEqual(AssigneeTag.notes(applying: nil, to: "Assigned: Alex", adults: FamilyProfile.testFamily.adults), "")
    }
}

final class IngredientLineParserTests: XCTestCase {
    func testCleansQuantitiesBulletsFractionsAndEntities() {
        XCTAssertEqual(IngredientLineParser.cleanIngredient("2 cups all-purpose flour"), "2 cups all-purpose flour")
        XCTAssertEqual(IngredientLineParser.cleanIngredient("  1/2 tsp salt  "), "1/2 tsp salt")
        XCTAssertEqual(IngredientLineParser.cleanIngredient("  1½ tbsp olive oil  "), "1½ tbsp olive oil")
        XCTAssertEqual(IngredientLineParser.cleanIngredient("• 3 large eggs"), "3 large eggs")
        XCTAssertEqual(IngredientLineParser.cleanIngredient("- 1 (14 oz) can diced tomatoes"), "1 (14 oz) can diced tomatoes")
        XCTAssertEqual(IngredientLineParser.cleanIngredient("2 cups flour &amp; sugar"), "2 cups flour & sugar")
        XCTAssertEqual(IngredientLineParser.cleanIngredient("Salt and pepper to taste"), "Salt and pepper to taste")
        XCTAssertEqual(IngredientLineParser.cleanIngredient("Mix of greens"), "Mix of greens")
        XCTAssertEqual(IngredientLineParser.cleanIngredient("10 eggs"), "10 eggs")
    }

    func testDropsStepsAndSectionHeaders() {
        XCTAssertNil(IngredientLineParser.cleanIngredient("Ingredients"))
        XCTAssertNil(IngredientLineParser.cleanIngredient("For the sauce"))
        XCTAssertNil(IngredientLineParser.cleanIngredient("Directions:"))
        XCTAssertNil(IngredientLineParser.cleanIngredient("Preheat the oven to 400 degrees."))
        XCTAssertNil(IngredientLineParser.cleanIngredient("1. Mix the chicken with the yogurt."))
        XCTAssertNil(IngredientLineParser.cleanIngredient("Add the garlic"))
        XCTAssertNil(IngredientLineParser.cleanIngredient("   "))
    }

    func testNumberedIngredientLinesKeepTheQuantity() {
        XCTAssertEqual(IngredientLineParser.cleanIngredient("1. 2 cups milk"), "2 cups milk")
        XCTAssertEqual(IngredientLineParser.cleanIngredient("1. Salt"), "Salt")
        XCTAssertEqual(IngredientLineParser.cleanIngredient("2) 3 large eggs"), "3 large eggs")
    }

    func testPastedRecipeUsesTheTitleAndStopsBeforeInstructions() {
        let text = """
        Chicken Tikka

        Ingredients
        1 lb chicken
        1 cup yogurt
        • 2 tsp garam masala

        Instructions
        1. Mix the chicken and yogurt.
        2. Bake for 25 minutes.
        """
        let parsed = IngredientLineParser.parsePasted(text)
        XCTAssertEqual(parsed.name, "Chicken Tikka")
        XCTAssertEqual(parsed.ingredients, [
            "1 lb chicken",
            "1 cup yogurt",
            "2 tsp garam masala"
        ])
    }

    func testPastedSubsectionHeaderDoesNotEndTheList() {
        let text = """
        Ingredients
        For the sauce
        1 cup yogurt
        2 tsp cumin
        Instructions
        Bake for 20 minutes.
        1 cup leftover that should not be included
        """
        let parsed = IngredientLineParser.parsePasted(text)
        XCTAssertEqual(parsed.name, "")
        XCTAssertEqual(parsed.ingredients, ["1 cup yogurt", "2 tsp cumin"])
    }

    func testPastedTitleWhenTheFirstLineHasNoQuantity() {
        let parsed = IngredientLineParser.parsePasted("Chicken Tikka\n1 lb chicken\n1 cup yogurt")
        XCTAssertEqual(parsed.name, "Chicken Tikka")
        XCTAssertEqual(parsed.ingredients, ["1 lb chicken", "1 cup yogurt"])
    }

    func testPastedLinesWithoutAHeaderKeepQuantitiesAndSkipSteps() {
        let parsed = IngredientLineParser.parsePasted("2 cups flour\nPreheat the oven to 400 degrees.\n1/2 tsp salt\nSalt and pepper to taste")
        XCTAssertEqual(parsed.name, "")
        XCTAssertEqual(parsed.ingredients, [
            "2 cups flour",
            "1/2 tsp salt",
            "Salt and pepper to taste"
        ])
    }

    func testMatchKeyIgnoresCaseWhitespaceAndATrailingPeriod() {
        XCTAssertEqual(IngredientLineParser.matchKey("  Flour "), IngredientLineParser.matchKey("flour"))
        XCTAssertEqual(IngredientLineParser.matchKey("2 cups flour."), IngredientLineParser.matchKey("2 cups flour"))
        XCTAssertNotEqual(IngredientLineParser.matchKey("almond milk"), IngredientLineParser.matchKey("milk"))
    }

    func testIngredientsWrittenOnTheHeaderLineAreKept() {
        let parsed = IngredientLineParser.parsePasted("Pancakes\nIngredients: 2 cups flour, 1 cup milk\nInstructions: mix")
        XCTAssertEqual(parsed.name, "Pancakes")
        XCTAssertEqual(parsed.ingredients, ["2 cups flour, 1 cup milk"])
    }

    func testHeaderAloneStillReadsTheLinesBelow() {
        let parsed = IngredientLineParser.parsePasted("Ingredients:\n2 cups flour\n1 cup milk")
        XCTAssertEqual(parsed.ingredients, ["2 cups flour", "1 cup milk"])
    }

    func testPhotoOfTwoColumnListSplitsItemsAtTheMiddleBullet() {
        let text = """
        Baked Ziti
        Ingredients
        • 2 Tbsp olive oil • 1 lb ziti
        • 1 yellow onion, diced • 15 oz ricotta
        • Salt and pepper, to taste
        Steps
        1 Preheat the oven.
        """
        let parsed = IngredientLineParser.parsePasted(text)
        XCTAssertEqual(parsed.ingredients, [
            "2 Tbsp olive oil",
            "1 lb ziti",
            "1 yellow onion, diced",
            "15 oz ricotta",
            "Salt and pepper, to taste"
        ])
    }

    func testUnicodeLineSeparatorSplitsPhotoLines() {
        let parsed = IngredientLineParser.parsePasted("Ingredients\u{2028}2 cups flour\u{2028}1 egg")
        XCTAssertEqual(parsed.ingredients, ["2 cups flour", "1 egg"])
    }
}

final class RecipeJSONLDTests: XCTestCase {
    func testExtractsARecipeScript() {
        let html = """
        <html><head>
        <script type="application/ld+json">
        {"@context":"https://schema.org","@type":"Recipe","name":"Chicken Tikka","recipeIngredient":["1 lb chicken","2 cups yogurt"]}
        </script>
        </head></html>
        """
        let recipe = RecipeJSONLD.firstRecipe(in: html)
        XCTAssertEqual(recipe?.name, "Chicken Tikka")
        XCTAssertEqual(recipe?.ingredients, ["1 lb chicken", "2 cups yogurt"])
    }

    func testReadsRecipeInsideGraphAndIgnoresOtherTypes() {
        let html = """
        <script type="application/ld+json">
        {"@context":"https://schema.org","@graph":[{"@type":"WebPage","name":"Blog"},{"@type":"Recipe","name":"Pie","recipeIngredient":["2 cups flour &amp; sugar"]}]}
        </script>
        """
        let recipe = RecipeJSONLD.firstRecipe(in: html)
        XCTAssertEqual(recipe?.name, "Pie")
        XCTAssertEqual(recipe?.ingredients, ["2 cups flour & sugar"])
    }

    func testAcceptsTypeArraysSchemaURLsAndNestedRecipes() {
        let arrayType = """
        <script type='application/ld+json'>
        {"@type":["Recipe","Thing"],"name":"Soup","recipeIngredient":["1 onion"]}
        </script>
        """
        XCTAssertEqual(RecipeJSONLD.firstRecipe(in: arrayType)?.name, "Soup")

        let nested = """
        <script type="application/ld+json">
        {"@type":"WebPage","mainEntity":{"@type":"https://schema.org/Recipe","name":"Bread","recipeIngredient":["3 cups flour"]}}
        </script>
        """
        XCTAssertEqual(RecipeJSONLD.firstRecipe(in: nested)?.ingredients, ["3 cups flour"])
    }

    func testReadsIngredientObjectsAndSkipsHowToPages() {
        let html = """
        <script type="application/ld+json">
        {"@type":"HowTo","name":"Not a recipe","step":[{"text":"Stir"}]}
        </script>
        <script type="application/ld+json">
        {"@type":"Recipe","name":"Stew","recipeIngredient":[{"@type":"PropertyValue","name":"beef","value":"1 lb"},{"text":"2 carrots"}]}
        </script>
        """
        let recipe = RecipeJSONLD.firstRecipe(in: html)
        XCTAssertEqual(recipe?.name, "Stew")
        XCTAssertEqual(recipe?.ingredients, ["1 lb beef", "2 carrots"])
    }

    func testDecodesHTMLEscapedJSONLD() {
        let html = """
        <script type="application/ld+json">
        {&quot;@type&quot;:&quot;Recipe&quot;,&quot;name&quot;:&quot;Pie&quot;,&quot;recipeIngredient&quot;:[&quot;salt&quot;]}
        </script>
        """
        let recipe = RecipeJSONLD.firstRecipe(in: html)
        XCTAssertEqual(recipe?.name, "Pie")
        XCTAssertEqual(recipe?.ingredients, ["salt"])
    }

    func testPageWithoutARecipeReturnsNothing() {
        let html = """
        <script type="application/ld+json">{"@type":"Article","headline":"News"}</script>
        """
        XCTAssertNil(RecipeJSONLD.firstRecipe(in: html))
    }
}

final class TaskNotificationPlanTests: XCTestCase {
    private var calendar: Calendar!
    private var now: Date!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        now = chicago(2026, 10, 29, 15, 0)
    }

    func testUnassignedFutureTaskGetsADueAlertButNotTheDigest() {
        let alerts = plan(tasks: [
            task(id: "milk", title: "Buy milk", due: chicago(2026, 10, 29, 17, 0), hasTime: true, assignee: nil)
        ])
        XCTAssertEqual(alerts.map(\.id), ["hub-due-milk"])
        XCTAssertEqual(alerts[0].title, "House To-Dos: Buy milk")
        XCTAssertTrue(alerts[0].body.contains("Due now"))
        XCTAssertTrue(alerts[0].body.contains("Not assigned to anyone yet"))
        XCTAssertEqual(alerts[0].threadIdentifier, "House To-Dos")
        XCTAssertEqual(alerts[0].summaryArgument, "House To-Dos")
        XCTAssertEqual(alerts[0].fireDate, chicago(2026, 10, 29, 17, 0))
        XCTAssertFalse(alerts[0].repeatsDaily)
    }

    func testAssignedTaskIsInTheDigestAndTheDueAlert() {
        let alerts = plan(tasks: [
            task(id: "call", title: "Call school", due: chicago(2026, 10, 29, 17, 0), hasTime: true, assignee: .seededBen)
        ])
        XCTAssertTrue(alerts.contains { $0.id == "hub-due-call" })
        let due = alerts.first { $0.id == "hub-due-call" }
        XCTAssertEqual(due?.title, "House To-Dos: Call school")
        XCTAssertFalse(due?.body.contains("Not assigned") ?? true)
        let digest = alerts.first { $0.id == TaskNotificationPlan.digestID }
        XCTAssertEqual(digest?.title, "Tasks for Alex")
        XCTAssertEqual(digest?.hour, 18)
        XCTAssertEqual(digest?.minute, 0)
        XCTAssertEqual(digest?.timeZoneIdentifier, "America/Chicago")
        XCTAssertEqual(digest?.threadIdentifier, TaskNotificationPlan.digestID)
        XCTAssertEqual(digest?.summaryArgument, "Alex")
        XCTAssertTrue(digest?.repeatsDaily == true)
        XCTAssertTrue(digest?.body.contains("Due today") == true)
        XCTAssertTrue(digest?.body.contains("Call school (House To-Dos)") == true)
        XCTAssertEqual(digest?.fireDate, chicago(2026, 10, 29, 18, 0))
    }

    func testUseByAlertNamesThePantryAndFiresTheMorningBefore() {
        let alerts = plan(
            tasks: [],
            useByItems: [NotifiableUseBy(id: "milk-carton", title: "Milk", useByDate: chicago(2026, 11, 1, 0, 0))]
        )
        let useBy = alerts.first { $0.id == "hub-useby-milk-carton" }
        XCTAssertEqual(useBy?.title, "Pantry: Milk")
        XCTAssertEqual(useBy?.body, "Use by tomorrow.")
        XCTAssertEqual(useBy?.threadIdentifier, "Pantry")
        XCTAssertEqual(useBy?.summaryArgument, "Pantry")
        XCTAssertEqual(useBy?.fireDate, chicago(2026, 10, 31, 9, 0))
    }

    func testOverdueAssignedTaskIsOnlyInTheDigest() {
        let alerts = plan(tasks: [
            task(id: "late", title: "Pay the bill", due: chicago(2026, 10, 28, 9, 0), hasTime: true, assignee: .seededBen)
        ])
        XCTAssertEqual(alerts.map(\.id), [TaskNotificationPlan.digestID])
        XCTAssertTrue(alerts[0].body.contains("Overdue"))
        XCTAssertTrue(alerts[0].body.contains("Pay the bill"))
    }

    func testTheOtherPersonsTaskIsSilent() {
        let alerts = plan(tasks: [
            task(id: "hers", title: "Sam’s errand", due: chicago(2026, 10, 29, 17, 0), hasTime: true, assignee: .seededJordyn)
        ])
        XCTAssertTrue(alerts.isEmpty)
    }

    func testDateOnlyReminderFiresAtNineOnThatMorning() {
        let tomorrow = plan(tasks: [
            task(id: "form", title: "Sign the form", due: chicago(2026, 10, 30, 0, 0), hasTime: false, assignee: .seededBen)
        ])
        let due = tomorrow.first { $0.id == "hub-due-form" }
        XCTAssertEqual(due?.fireDate, chicago(2026, 10, 30, 9, 0))
        XCTAssertNil(tomorrow.first { $0.id == TaskNotificationPlan.digestID })

        let today = plan(tasks: [
            task(id: "today", title: "Sign the form", due: chicago(2026, 10, 29, 0, 0), hasTime: false, assignee: .seededBen)
        ])
        XCTAssertNil(today.first { $0.id == "hub-due-today" })
        XCTAssertTrue(today.contains { $0.id == TaskNotificationPlan.digestID && $0.body.contains("Due today") })
    }

    func testAnExistingReminderAlarmSkipsTheDueAlert() {
        let alerts = plan(tasks: [
            task(id: "alarm", title: "Trash", due: chicago(2026, 10, 29, 17, 0), hasTime: true, assignee: .seededBen, hasAlarm: true)
        ])
        XCTAssertNil(alerts.first { $0.id == "hub-due-alarm" })
        XCTAssertNotNil(alerts.first { $0.id == TaskNotificationPlan.digestID })
    }

    func testNoIdentityOrAFinishedTaskSchedulesNothing() {
        let task = task(id: "x", title: "X", due: chicago(2026, 10, 29, 17, 0), hasTime: true, assignee: .seededBen)
        XCTAssertTrue(plan(tasks: [task], identity: nil).isEmpty)
        var done = task
        done.isCompleted = true
        XCTAssertTrue(plan(tasks: [done]).isEmpty)
    }

    func testDigestCanBeOnWhileDueAlertsAreOff() {
        let alerts = plan(
            tasks: [task(id: "late", title: "Pay the bill", due: chicago(2026, 10, 28, 9, 0), hasTime: true, assignee: .seededBen)],
            dueAlertsEnabled: false
        )
        XCTAssertEqual(alerts.map(\.id), [TaskNotificationPlan.digestID])
    }

    func testDigestMovesToTomorrowAfterSixCentral() {
        let early = TaskNotificationPlan.nextDigestDate(
            after: chicago(2026, 10, 29, 17, 0),
            hour: 18,
            minute: 0,
            timeZone: TimeZone(identifier: "America/Chicago")!
        )
        let late = TaskNotificationPlan.nextDigestDate(
            after: chicago(2026, 10, 29, 19, 0),
            hour: 18,
            minute: 0,
            timeZone: TimeZone(identifier: "America/Chicago")!
        )
        XCTAssertEqual(early, chicago(2026, 10, 29, 18, 0))
        XCTAssertEqual(late, chicago(2026, 10, 30, 18, 0))
    }

    private func plan(
        tasks: [NotifiableTask],
        useByItems: [NotifiableUseBy] = [],
        identity: HouseholdPerson? = .seededBen,
        identityName: String? = "Alex",
        dueAlertsEnabled: Bool = true,
        digestEnabled: Bool = true
    ) -> [PlannedAlert] {
        TaskNotificationPlan.make(
            tasks: tasks,
            useByItems: useByItems,
            identity: identity,
            identityName: identityName,
            dueAlertsEnabled: dueAlertsEnabled,
            digestEnabled: digestEnabled,
            digestHour: 18,
            digestMinute: 0,
            now: now,
            calendar: calendar
        )
    }

    private func task(
        id: String,
        title: String,
        due: Date?,
        hasTime: Bool,
        assignee: HouseholdPerson?,
        hasAlarm: Bool = false
    ) -> NotifiableTask {
        NotifiableTask(
            id: id,
            title: title,
            listName: "House To-Dos",
            isCompleted: false,
            dueDate: due,
            dueHasTime: hasTime,
            assignee: assignee,
            hasAlarm: hasAlarm
        )
    }

    private func chicago(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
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
}

final class JackDashboardDataTests: XCTestCase {
    private var calendar: Calendar!
    private var now: Date!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US")
        now = chicago(2026, 10, 27, 15, 0)
    }

    func testMilkChartUsesBottleAmountsAndSkipsNursing() {
        let data = JackDashboardData.make(
            feeds: [
                bottle("morning", at: chicago(2026, 10, 27, 8, 0), amount: 2, units: "oz"),
                breast("nurse", at: chicago(2026, 10, 27, 10, 0)),
                bottle("noon", at: chicago(2026, 10, 27, 13, 0), amount: 60, units: "ml"),
                bottle("old", at: chicago(2026, 10, 20, 9, 0), amount: 9, units: "oz")
            ],
            diapers: [],
            preferredUnits: "oz",
            now: now,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        XCTAssertEqual(data.days.count, 7)
        XCTAssertEqual(data.days.last?.start, calendar.startOfDay(for: now))
        XCTAssertTrue(data.showsMilk)
        XCTAssertEqual(data.milkUnit, .oz)
        XCTAssertEqual(data.days.last?.feedCount, 3)
        let expected = 2 + 60 / VolumeUnit.millilitersPerOunce
        XCTAssertEqual(data.days.last?.milk ?? -1, expected, accuracy: 0.001)
        XCTAssertEqual(data.days.dropLast().map(\.feedCount), Array(repeating: 0, count: 6))
        XCTAssertEqual(data.averageFeedInterval ?? 0, 9000, accuracy: 1)
        XCTAssertEqual(data.averageFeedIntervalText, "2 hr 30 min")
    }

    func testMilkChartStaysHiddenWithoutARealAmount() {
        let data = JackDashboardData.make(
            feeds: [
                bottle("empty", at: chicago(2026, 10, 27, 9, 0), amount: nil, units: "oz"),
                bottle("negative", at: chicago(2026, 10, 27, 11, 0), amount: -1, units: "oz"),
                breast("nurse", at: chicago(2026, 10, 27, 12, 0))
            ],
            diapers: [],
            preferredUnits: "oz",
            now: now,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        XCTAssertFalse(data.showsMilk)
        XCTAssertNil(data.milkUnit)
        XCTAssertEqual(data.days.last?.feedCount, 3)
        XCTAssertEqual(data.averageFeedInterval ?? 0, 5400, accuracy: 1)

        let single = JackDashboardData.make(
            feeds: [breast("only", at: chicago(2026, 10, 27, 12, 0))],
            diapers: [],
            preferredUnits: "oz",
            now: now,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        XCTAssertNil(single.averageFeedInterval)
    }

    func testSolidsAndShortNursingSessionsDoNotCountAsFeeds() {
        let shortNurse = JackFeedEvent(id: "short", start: chicago(2026, 10, 27, 10, 0), kind: .breast, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: 30, rightSeconds: 10)
        let solids = JackFeedEvent(id: "solids", start: chicago(2026, 10, 27, 12, 0), kind: .solids, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: nil, rightSeconds: nil)
        let data = JackDashboardData.make(
            feeds: [
                bottle("morning", at: chicago(2026, 10, 27, 8, 0), amount: 2, units: "oz"),
                shortNurse,
                solids,
                bottle("noon", at: chicago(2026, 10, 27, 13, 0), amount: 2, units: "oz")
            ],
            diapers: [],
            preferredUnits: "oz",
            now: now,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        // Only the two bottles count; the short nursing session and solids
        // still logged, just not toward the feed tally or pace math.
        XCTAssertEqual(data.days.last?.feedCount, 2)
        XCTAssertEqual(data.averageFeedInterval ?? 0, 18000, accuracy: 1)
    }

    func testDiapersAreCountedOnceByType() {
        let data = JackDashboardData.make(
            feeds: [],
            diapers: [
                diaper("wet", at: chicago(2026, 10, 27, 8, 0), mode: "pee"),
                diaper("dirty", at: chicago(2026, 10, 27, 9, 0), mode: "poo"),
                diaper("both", at: chicago(2026, 10, 27, 10, 0), mode: "both"),
                diaper("dry", at: chicago(2026, 10, 27, 11, 0), mode: "dry")
            ],
            preferredUnits: nil,
            now: now,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        let today = data.days.last
        XCTAssertEqual(today?.wet, 1)
        XCTAssertEqual(today?.dirty, 1)
        XCTAssertEqual(today?.both, 1)
        XCTAssertEqual(today?.dry, 1)
        XCTAssertTrue(data.includesDry)
        XCTAssertEqual(data.diaperBars.filter { $0.type == "Dry" }.map(\.count).reduce(0, +), 1)
        XCTAssertFalse(data.showsMilk)
    }

    private func chicago(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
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

    private func bottle(_ id: String, at date: Date, amount: Double?, units: String) -> JackFeedEvent {
        JackFeedEvent(
            id: id,
            start: date,
            kind: .bottle,
            bottleAmount: amount,
            bottleUnit: VolumeUnit(rawValue: units),
            bottleType: nil,
            leftSeconds: nil,
            rightSeconds: nil
        )
    }

    private func breast(_ id: String, at date: Date) -> JackFeedEvent {
        JackFeedEvent(
            id: id,
            start: date,
            kind: .breast,
            bottleAmount: nil,
            bottleUnit: nil,
            bottleType: nil,
            leftSeconds: 300,
            rightSeconds: 300
        )
    }

    private func diaper(_ id: String, at date: Date, mode: String) -> JackDiaperEvent {
        JackDiaperEvent(id: id, start: date, kind: JackDiaperKind(rawValue: mode)!)
    }
}

final class WeeklyTrendSummaryTests: XCTestCase {
    func testAverageWithNoPriorWeekOmitsComparison() {
        let line = WeeklyTrendSummary.line(
            currentTotal: 56,
            periodDays: 7,
            previousAverage: nil,
            noun: "feeds",
            totalNoun: "feeds",
            formatValue: WeeklyTrendSummary.countFormat
        )
        XCTAssertEqual(line, "Avg 8 feeds/day")
    }

    func testAverageUpVersusLastWeek() {
        let line = WeeklyTrendSummary.line(
            currentTotal: 56,
            periodDays: 7,
            previousAverage: 7,
            noun: "feeds",
            totalNoun: "feeds",
            formatValue: WeeklyTrendSummary.countFormat
        )
        XCTAssertEqual(line, "Avg 8 feeds/day · up 1 vs last week")
    }

    func testAverageDownVersusLastWeek() {
        let line = WeeklyTrendSummary.line(
            currentTotal: 35,
            periodDays: 7,
            previousAverage: 8,
            noun: "feeds",
            totalNoun: "feeds",
            formatValue: WeeklyTrendSummary.countFormat
        )
        XCTAssertEqual(line, "Avg 5 feeds/day · down 3 vs last week")
    }

    func testAverageUnchangedReadsAsSame() {
        let line = WeeklyTrendSummary.line(
            currentTotal: 56,
            periodDays: 7,
            previousAverage: 8,
            noun: "feeds",
            totalNoun: "feeds",
            formatValue: WeeklyTrendSummary.countFormat
        )
        XCTAssertEqual(line, "Avg 8 feeds/day · about the same as last week")
    }

    func testZeroDataReturnsNilSoCallerShowsEmptyState() {
        let line = WeeklyTrendSummary.line(
            currentTotal: 0,
            periodDays: 7,
            previousAverage: nil,
            noun: "feeds",
            totalNoun: "feeds",
            formatValue: WeeklyTrendSummary.countFormat
        )
        XCTAssertNil(line)
    }

    func testSparseDataFallsBackToATotalInsteadOfAvgZero() {
        let line = WeeklyTrendSummary.line(
            currentTotal: 1,
            periodDays: 7,
            previousAverage: nil,
            noun: "feeds",
            totalNoun: "feeds",
            formatValue: WeeklyTrendSummary.countFormat
        )
        XCTAssertEqual(line, "1 feed logged this week")
    }

    func testDecimalFormatUsedForSleepHours() {
        let line = WeeklyTrendSummary.line(
            currentTotal: 73.5,
            periodDays: 7,
            previousAverage: nil,
            noun: "hr",
            totalNoun: "hr",
            formatValue: WeeklyTrendSummary.decimalFormat
        )
        XCTAssertEqual(line, "Avg 10.5 hr/day")
    }

    func testDecimalFormatDropsTrailingZero() {
        XCTAssertEqual(WeeklyTrendSummary.decimalFormat(8.0), "8")
        XCTAssertEqual(WeeklyTrendSummary.decimalFormat(8.4), "8.4")
    }
}

final class HubInfoPlistTests: XCTestCase {
    func testInfoPlistDeclaresCaptureAndBackgroundRefresh() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let url = root.appendingPathComponent("ErdahlFamilyHub/Info.plist")
        let data = try Data(contentsOf: url)
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertFalse(((plist["NSCameraUsageDescription"] as? String) ?? "").isEmpty)
        XCTAssertFalse(((plist["NSPhotoLibraryUsageDescription"] as? String) ?? "").isEmpty)
        let modes = try XCTUnwrap(plist["UIBackgroundModes"] as? [String])
        XCTAssertTrue(modes.contains("fetch"))
        let identifiers = try XCTUnwrap(plist["BGTaskSchedulerPermittedIdentifiers"] as? [String])
        XCTAssertEqual(identifiers, [TaskNotificationPlan.refreshIdentifier])
    }
}
