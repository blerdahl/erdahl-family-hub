import XCTest
@testable import ErdahlFamilyHub

/// Broad scenario-test round: WHO growth percentiles across edge ages and
/// both sexes, the formula supply tracker's depletion/threshold math, and
/// the Sunday digest's per-assignee counts across week boundaries plus
/// empty/huge todo datasets.
final class ScenarioGrowthFormulaDigestTests: XCTestCase {
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US")
    }

    private func chicago(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        return components.date!
    }

    // MARK: - 7. WHO growth percentiles

    func testWHOGrowthPercentileAtTheMedianIsFiftyAcrossEdgeAgesBothSexesAndEveryMetric() {
        let ages: [Double] = [0, 0.5, 1, 12, 23.5, 24]
        for sex in ChildSex.allCases {
            for metric: WHOGrowthStandards.Metric in [.weight, .length, .headCircumference] {
                for age in ages {
                    guard let lms = WHOGrowthStandards.lms(sex: sex, metric: metric, ageMonths: age) else {
                        XCTFail("sex=\(sex) metric=\(metric) age=\(age): expected an LMS row in range")
                        continue
                    }
                    let median = WHOGrowthStandards.percentile(sex: sex, metric: metric, ageMonths: age, value: lms.m)
                    XCTAssertEqual(median ?? -1, 50, accuracy: 0.01, "sex=\(sex) metric=\(metric) age=\(age)")
                }
            }
        }
    }

    func testWHOGrowthPercentileRanksExtremeValuesConsistentlyAroundTheMedianAcrossEdgeAgesAndBothSexes() {
        let ages: [Double] = [0, 0.5, 1, 12, 23.5, 24]
        for sex in ChildSex.allCases {
            for metric: WHOGrowthStandards.Metric in [.weight, .length, .headCircumference] {
                for age in ages {
                    guard let lms = WHOGrowthStandards.lms(sex: sex, metric: metric, ageMonths: age) else { continue }
                    let scenario = "sex=\(sex) metric=\(metric) age=\(age)"
                    let median = WHOGrowthStandards.percentile(sex: sex, metric: metric, ageMonths: age, value: lms.m) ?? 50
                    let extremeLow = WHOGrowthStandards.percentile(sex: sex, metric: metric, ageMonths: age, value: lms.m * 0.3)
                    let extremeHigh = WHOGrowthStandards.percentile(sex: sex, metric: metric, ageMonths: age, value: lms.m * 3.0)
                    XCTAssertNotNil(extremeLow, scenario)
                    XCTAssertNotNil(extremeHigh, scenario)
                    XCTAssertLessThan(extremeLow ?? 100, median, "\(scenario): a far-below-median value should rank below the median")
                    XCTAssertGreaterThan(extremeHigh ?? 0, median, "\(scenario): a far-above-median value should rank above the median")
                }
            }
        }
    }

    func testWHOGrowthPercentileIsNilOutsideTheValidAgeRangeForBothSexesAndEveryMetric() {
        let outOfRangeAges: [Double] = [-10, -0.01, 24.01, 30, 100]
        for sex in ChildSex.allCases {
            for metric: WHOGrowthStandards.Metric in [.weight, .length, .headCircumference] {
                for age in outOfRangeAges {
                    XCTAssertNil(WHOGrowthStandards.percentile(sex: sex, metric: metric, ageMonths: age, value: 5), "sex=\(sex) metric=\(metric) age=\(age)")
                    XCTAssertNil(WHOGrowthStandards.lms(sex: sex, metric: metric, ageMonths: age), "sex=\(sex) metric=\(metric) age=\(age)")
                }
            }
        }
    }

    func testPercentileLabelBranchesCorrectlyAcrossTheFullZeroToOneHundredRange() {
        var raw = 0.0
        while raw <= 100.0 {
            let label = WHOGrowthStandards.percentileLabel(raw)
            if raw < 1 {
                XCTAssertEqual(label, "<1st percentile", "value=\(raw)")
            } else if raw > 99 {
                XCTAssertEqual(label, ">99th percentile", "value=\(raw)")
            } else {
                XCTAssertTrue(label.hasSuffix(" percentile"), "value=\(raw) label=\(label)")
                XCTAssertFalse(label.hasPrefix("<") || label.hasPrefix(">"), "value=\(raw) label=\(label)")
            }
            raw += 0.5
        }
    }

    func testGrowthUnitConversionsRoundTripAcrossManyValues() {
        let ounceValues: [Double] = [0, 1, 50, 134, 500, 1000.5]
        for ounces in ounceValues {
            let kg = GrowthUnits.kilograms(fromOunces: ounces)
            XCTAssertEqual(kg * 35.27396195, ounces, accuracy: 0.01, "ounces=\(ounces)")
        }
        let inchValues: [Double] = [0, 1, 12, 21, 40.25]
        for inches in inchValues {
            let cm = GrowthUnits.centimeters(fromInches: inches)
            XCTAssertEqual(cm / 2.54, inches, accuracy: 0.001, "inches=\(inches)")
        }
    }

    // MARK: - 8. Formula tracker

    func testFormulaSupplyDaysRemainingAndIsLowMatrixAcrossOnHandRateAndThresholdCombinations() {
        let onHandValues: [Double] = [0, -5, 1, 10, 50, 1000]
        let rateValues: [Double] = [0, -1, 0.5, 4, 20]
        let thresholds: [Double] = [0, 1, 3, 7]
        for onHand in onHandValues {
            for rate in rateValues {
                let days = FormulaSupply.daysRemaining(onHandOz: onHand, ozPerDay: rate)
                let scenario = "onHand=\(onHand) rate=\(rate)"
                if rate <= 0 {
                    XCTAssertNil(days, scenario)
                } else {
                    XCTAssertEqual(days ?? -1, onHand / rate, accuracy: 0.0001, scenario)
                }
                for threshold in thresholds {
                    let isLow = FormulaSupply.isLow(daysRemaining: days, thresholdDays: threshold)
                    let thresholdScenario = "\(scenario) threshold=\(threshold)"
                    if let days {
                        XCTAssertEqual(isLow, days < threshold, thresholdScenario)
                    } else {
                        XCTAssertFalse(isLow, thresholdScenario)
                    }
                }
            }
        }
    }

    func testCurrentOnHandOzNeverGoesNegativeAcrossManyBaselinesAndConsumedAmounts() {
        let baselines: [Double] = [0, -10, 5, 100]
        let consumedAmounts: [Double] = [0, -5, 10, 1000]
        for baseline in baselines {
            for amount in consumedAmounts {
                let result = FormulaSupply.currentOnHandOz(baselineOz: baseline, consumedSinceOz: amount)
                let scenario = "baseline=\(baseline) consumed=\(amount)"
                XCTAssertGreaterThanOrEqual(result, 0, scenario)
                XCTAssertEqual(result, max(0, baseline - amount), accuracy: 0.0001, scenario)
            }
        }
    }

    func testShouldCheckGroceryReminderMatrixOfIsLowAndAlreadyAdded() {
        for isLow in [true, false] {
            for added in [true, false] {
                XCTAssertEqual(
                    FormulaSupply.shouldCheckGroceryReminder(isLow: isLow, lowStockReminderAdded: added),
                    isLow && !added,
                    "isLow=\(isLow) added=\(added)"
                )
            }
        }
    }

    func testTotalOzAndAverageDailyOzAcrossFormulaOnlyToggleWithZeroAndTaggedSamples() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(FormulaSupply.totalOz(samples: [], formulaOnly: false, from: now.addingTimeInterval(-86400), to: now), 0)
        XCTAssertEqual(FormulaSupply.averageDailyOz(samples: [], formulaOnly: true, now: now), 0)
        XCTAssertFalse(FormulaSupply.isFormulaSpecific(samples: []))

        let samples = [
            FormulaBottleSample(start: now.addingTimeInterval(-3600), oz: 4, isFormula: true),
            FormulaBottleSample(start: now.addingTimeInterval(-7200), oz: 3, isFormula: false),
            FormulaBottleSample(start: now.addingTimeInterval(-10 * 86400), oz: 100, isFormula: true)
        ]
        XCTAssertTrue(FormulaSupply.isFormulaSpecific(samples: samples))

        for formulaOnly in [true, false] {
            let total = FormulaSupply.totalOz(samples: samples, formulaOnly: formulaOnly, from: now.addingTimeInterval(-7 * 86400), to: now)
            let expected = formulaOnly ? 4.0 : 7.0
            XCTAssertEqual(total, expected, accuracy: 0.0001, "formulaOnly=\(formulaOnly)")
        }
    }

    // MARK: - 9. Sunday digest across week boundaries

    func testWeeklySummaryAssigneeCountsAcrossEveryDayAroundTheWeekBoundary() {
        let now = chicago(2026, 11, 8, 18, 0) // a Sunday
        let pastWeek = WeeklySummaryPeriod.pastWeek(endingAt: now, calendar: calendar)
        let nextWeek = WeeklySummaryPeriod.nextWeek(after: now, calendar: calendar)
        let adults = FamilyProfile.seededForExistingInstall.adults

        var todos: [ReminderItem] = []
        var expectedBenCount = 0
        var expectedJordynCount = 0
        for dayOffset in -1...7 {
            guard let day = calendar.date(byAdding: .day, value: dayOffset, to: pastWeek.start) else { continue }
            let assignee: HouseholdPerson = dayOffset % 2 == 0 ? .seededBen : .seededJordyn
            todos.append(ReminderItem(
                id: "t\(dayOffset)", title: "Task", notes: "", isCompleted: true, dueDate: nil, dueHasTime: false,
                completionDate: day, createdAt: .distantPast, listID: "house", listName: "House",
                bucket: .house, hasAlarm: false, choreFrequency: nil, assignee: assignee
            ))
            if pastWeek.containsHalfOpen(day) {
                if assignee == .seededBen { expectedBenCount += 1 } else { expectedJordynCount += 1 }
            }
        }

        let summary = WeeklySummary.make(
            todos: todos, pastWeek: pastWeek, nextWeek: nextWeek, nextWeekEventCount: 0,
            currentLog: JackPeriodLog(feeds: [], diapers: [], pumps: [], sleeps: [], skippedRecords: 0), priorLog: JackPeriodLog(feeds: [], diapers: [], pumps: [], sleeps: [], skippedRecords: 0), calendar: calendar, adults: adults
        )

        XCTAssertEqual(summary.completedByAdult.first { $0.id == FamilyProfile.seededBenAdultID }?.count, expectedBenCount)
        XCTAssertEqual(summary.completedByAdult.first { $0.id == FamilyProfile.seededJordynAdultID }?.count, expectedJordynCount)
        XCTAssertFalse(pastWeek.containsHalfOpen(pastWeek.end), "pastWeek.end itself must be excluded (half-open interval)")
        XCTAssertTrue(pastWeek.containsHalfOpen(pastWeek.start), "pastWeek.start itself must be included (half-open interval)")
    }

    // MARK: - 4 (remainder). Empty and huge datasets for the digest

    func testWeeklySummaryWithNoTodosOrGroceriesIsAllZero() {
        let now = chicago(2026, 11, 8, 18, 0)
        let pastWeek = WeeklySummaryPeriod.pastWeek(endingAt: now, calendar: calendar)
        let nextWeek = WeeklySummaryPeriod.nextWeek(after: now, calendar: calendar)
        let summary = WeeklySummary.make(
            todos: [], groceryItems: [], pastWeek: pastWeek, nextWeek: nextWeek, nextWeekEventCount: 0,
            currentLog: JackPeriodLog(feeds: [], diapers: [], pumps: [], sleeps: [], skippedRecords: 0), priorLog: JackPeriodLog(feeds: [], diapers: [], pumps: [], sleeps: [], skippedRecords: 0), calendar: calendar, adults: FamilyProfile.seededForExistingInstall.adults
        )
        XCTAssertEqual(summary.todosCompletedTotal, 0)
        XCTAssertEqual(summary.groceriesCompletedCount, 0)
        XCTAssertFalse(summary.hasJackData)
        XCTAssertEqual(summary.dueNextWeekCount, 0)
    }

    func testWeeklySummaryWithTenThousandTodosTalliesCorrectlyByAssignee() {
        let now = chicago(2026, 11, 8, 18, 0)
        let pastWeek = WeeklySummaryPeriod.pastWeek(endingAt: now, calendar: calendar)
        let nextWeek = WeeklySummaryPeriod.nextWeek(after: now, calendar: calendar)
        let adults = FamilyProfile.seededForExistingInstall.adults

        var todos: [ReminderItem] = []
        var expectedBen = 0
        var expectedJordyn = 0
        for i in 0..<10_000 {
            let dayOffset = -(i % 14)
            guard let completion = calendar.date(byAdding: .day, value: dayOffset, to: now) else { continue }
            let assignee: HouseholdPerson = i % 2 == 0 ? .seededBen : .seededJordyn
            todos.append(ReminderItem(
                id: "t\(i)", title: "Task", notes: "", isCompleted: true, dueDate: nil, dueHasTime: false,
                completionDate: completion, createdAt: .distantPast, listID: "house", listName: "House",
                bucket: .house, hasAlarm: false, choreFrequency: nil, assignee: assignee
            ))
            if pastWeek.contains(completion) {
                if assignee == .seededBen { expectedBen += 1 } else { expectedJordyn += 1 }
            }
        }

        let summary = WeeklySummary.make(
            todos: todos, pastWeek: pastWeek, nextWeek: nextWeek, nextWeekEventCount: 0,
            currentLog: JackPeriodLog(feeds: [], diapers: [], pumps: [], sleeps: [], skippedRecords: 0), priorLog: JackPeriodLog(feeds: [], diapers: [], pumps: [], sleeps: [], skippedRecords: 0), calendar: calendar, adults: adults
        )
        XCTAssertEqual(summary.completedByAdult.first { $0.id == FamilyProfile.seededBenAdultID }?.count, expectedBen)
        XCTAssertEqual(summary.completedByAdult.first { $0.id == FamilyProfile.seededJordynAdultID }?.count, expectedJordyn)
    }
}
