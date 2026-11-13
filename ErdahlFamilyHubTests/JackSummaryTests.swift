import XCTest
@testable import ErdahlFamilyHub

final class JackSummaryTests: XCTestCase {
    private var calendar: Calendar!
    private var now: Date!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US")
        now = chicago(2026, 10, 27, 15, 0)
    }

    func testTodayUsesChicagoAndKeepsYesterdaysLastDiaper() {
        let lateYesterday = chicago(2026, 10, 27, 23, 30)
        let afterMidnight = chicago(2026, 10, 28, 0, 10)
        let summary = summarize(
            now: chicago(2026, 10, 28, 0, 30),
            diapers: [
                diaper("late", at: lateYesterday, mode: "pee"),
                diaper("early", at: afterMidnight, mode: "both")
            ]
        )

        XCTAssertEqual(summary.diaperCountToday, 1)
        XCTAssertEqual(summary.lastDiaperText, "Pee and poo")
        XCTAssertEqual(summary.lastDiaperAgo, "20 min ago")
    }

    func testElapsedTimeCrossesMidnightWithoutSayingYesterday() {
        let summary = summarize(
            now: chicago(2026, 10, 28, 1, 0),
            diapers: [diaper("night", at: chicago(2026, 10, 27, 22, 0), mode: "poo")]
        )

        XCTAssertEqual(summary.diaperCountToday, 0)
        XCTAssertEqual(summary.lastDiaperText, "Poo")
        XCTAssertEqual(summary.lastDiaperAgo, "3 hr ago")
    }

    func testTimeSinceLabels() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(-30), to: now), "Just now")
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(10), to: now), "Just now")
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(-60), to: now), "1 min ago")
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(-45 * 60), to: now), "45 min ago")
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(-90 * 60), to: now), "1 hr 30 min ago")
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(-2 * 60 * 60), to: now), "2 hr ago")
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(-26 * 60 * 60), to: now), "Yesterday")
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(-48 * 60 * 60), to: now), "2 days ago")
    }

    func testShortTimeSinceFitsCareTiles() {
        let now = Date()
        XCTAssertEqual(JackSummary.shortTimeSince(from: now.addingTimeInterval(-30), to: now), "Just now")
        XCTAssertEqual(JackSummary.shortTimeSince(from: now.addingTimeInterval(-60), to: now), "1m ago")
        XCTAssertEqual(JackSummary.shortTimeSince(from: now.addingTimeInterval(-45 * 60), to: now), "45m ago")
        XCTAssertEqual(JackSummary.shortTimeSince(from: now.addingTimeInterval(-90 * 60), to: now), "1h ago")
        XCTAssertEqual(JackSummary.shortTimeSince(from: now.addingTimeInterval(-3 * 60 * 60), to: now), "3h ago")
        XCTAssertEqual(JackSummary.shortTimeSince(from: now.addingTimeInterval(-26 * 60 * 60), to: now), "Yesterday")
        XCTAssertEqual(JackSummary.shortTimeSince(from: now.addingTimeInterval(-48 * 60 * 60), to: now), "2d ago")
    }


    func testBottleTotalConvertsMixedUnitsIntoTheSavedPreference() {
        let summary = summarize(
            preferredUnits: "oz",
            feeds: [
                bottle("morning", at: chicago(2026, 10, 27, 9, 0), amount: 2, units: "oz"),
                bottle("noon", at: chicago(2026, 10, 27, 12, 0), amount: 60, units: "ml")
            ]
        )

        XCTAssertEqual(summary.feedCountToday, 2)
        XCTAssertEqual(summary.bottleTotalText, VolumeText.bothUnits(2 + 60 / VolumeUnit.millilitersPerOunce, unit: .oz))
        XCTAssertEqual(summary.lastFeedText, "Bottle · \(VolumeText.bothUnits(60, unit: .ml)) · Formula")
    }

    func testBottleTotalUsesMillilitersWhenThatIsThePreference() {
        let summary = summarize(
            preferredUnits: "ml",
            feeds: [
                bottle("morning", at: chicago(2026, 10, 27, 9, 0), amount: 2, units: "oz"),
                bottle("noon", at: chicago(2026, 10, 27, 12, 0), amount: 60, units: "ml")
            ]
        )

        XCTAssertEqual(summary.bottleTotalText, VolumeText.bothUnits(2 * VolumeUnit.millilitersPerOunce + 60, unit: .ml))
    }

    func testLatestBottleUnitWinsWhenTheAccountHasNoPreference() {
        let summary = summarize(
            preferredUnits: nil,
            locale: Locale(identifier: "fr_FR"),
            feeds: [
                bottle("morning", at: chicago(2026, 10, 27, 9, 0), amount: 60, units: "ml"),
                bottle("noon", at: chicago(2026, 10, 27, 12, 0), amount: 2, units: "oz")
            ]
        )

        XCTAssertEqual(summary.bottleTotalText, VolumeText.bothUnits(60 / VolumeUnit.millilitersPerOunce + 2, unit: .oz))
    }

    func testMissingBottleAmountStillCountsTheFeed() {
        let summary = summarize(
            preferredUnits: "oz",
            feeds: [
                bottle("empty", at: chicago(2026, 10, 27, 9, 0), amount: nil, units: "oz"),
                bottle("negative", at: chicago(2026, 10, 27, 10, 0), amount: -1, units: "oz"),
                breast("nurse", at: chicago(2026, 10, 27, 11, 0))
            ]
        )

        XCTAssertEqual(summary.feedCountToday, 3)
        XCTAssertNil(summary.bottleTotalText)
        XCTAssertEqual(summary.lastFeedText, "Nursing · 10 min")
    }

    func testPumpIsNotAFeedAndSolidsAre() {
        let summary = summarize(
            preferredUnits: "oz",
            feeds: [
                bottle("bottle", at: chicago(2026, 10, 27, 8, 0), amount: 2, units: "oz"),
                JackFeedEvent(id: "solids", start: chicago(2026, 10, 27, 13, 0), kind: .solids, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: nil, rightSeconds: nil)
            ],
            pumps: [
                JackPumpEvent(id: "pump", start: chicago(2026, 10, 27, 14, 0), amount: 3, unit: .oz)
            ]
        )

        XCTAssertEqual(summary.feedCountToday, 2)
        XCTAssertEqual(summary.bottleTotalText, VolumeText.bothUnits(2, unit: .oz))
        XCTAssertEqual(summary.lastFeedText, "Solids")
        XCTAssertEqual(summary.recent.first?.title, "Pump · \(VolumeText.bothUnits(3, unit: .oz))")
    }

    func testRecentListIsNewestFirstAndCapped() {
        let diapers = (0..<10).map { index in
            diaper("d\(index)", at: chicago(2026, 10, 27, 8, index), mode: "pee")
        }
        let summary = summarize(diapers: diapers)

        XCTAssertEqual(summary.recent.count, JackSummary.recentLimit)
        XCTAssertEqual(summary.recent.first?.title, "Pee")
        XCTAssertEqual(summary.recent.first?.timeLabel, "8:09 AM")
        XCTAssertGreaterThan(summary.recent[0].start, summary.recent[1].start)
        XCTAssertEqual(summary.diaperCountToday, 10)
    }

    func testNextFeedEstimateUsesMedianGapAndHidesWithFewerThanTwoFeeds() {
        XCTAssertNil(summarize().nextFeed)

        let oneFeed = summarize(feeds: [bottle("only", at: chicago(2026, 10, 27, 9, 0), amount: 2, units: "oz")])
        XCTAssertNil(oneFeed.nextFeed)

        let summary = summarize(feeds: [
            bottle("a", at: chicago(2026, 10, 27, 9, 0), amount: 2, units: "oz"),
            bottle("b", at: chicago(2026, 10, 27, 11, 0), amount: 2, units: "oz"),
            bottle("c", at: chicago(2026, 10, 27, 13, 30), amount: 2, units: "oz")
        ])

        XCTAssertEqual(summary.nextFeed?.timeText, "3:45 PM")
        XCTAssertEqual(summary.nextFeed?.countdownText, "in 45m")
        XCTAssertEqual(summary.nextFeed?.displayText, "Next feed ~3:45 PM (in 45m)")
    }

    func testNextFeedEstimateIgnoresFeedsOlderThan48Hours() {
        let summary = summarize(feeds: [
            bottle("stale", at: chicago(2026, 10, 24, 9, 0), amount: 2, units: "oz"),
            bottle("recent", at: chicago(2026, 10, 27, 13, 0), amount: 2, units: "oz")
        ])

        XCTAssertNil(summary.nextFeed)
    }

    func testReportingWindowIsSevenDaysThroughTomorrowInChicago() {
        let window = JackCalendar.reportingWindow(containing: now, calendar: calendar)

        XCTAssertEqual(window.start, chicago(2026, 10, 20, 0, 0))
        XCTAssertEqual(window.end, chicago(2026, 10, 29, 0, 0))
        XCTAssertTrue(window.contains(chicago(2026, 10, 20, 0, 0)))
        XCTAssertFalse(window.contains(chicago(2026, 10, 19, 23, 59)))
    }

    func testAgeUsesTheLocalBirthday() {
        let birth = HuckleberryDecoder.parseBirthdate("2026-10-02", calendar: calendar)
        let summary = summarize(birthdate: birth)

        XCTAssertEqual(summary.ageText, "4 days old")
        XCTAssertEqual(JackSummary.ageText(birthdate: now, now: now, calendar: calendar), "Born today")
        let twentyEight = calendar.date(byAdding: .day, value: -28, to: now)!
        XCTAssertEqual(JackSummary.ageText(birthdate: twentyEight, now: now, calendar: calendar), "4 weeks old")
    }

    /// A preschooler used to read as "208 weeks old" — weeks had no upper
    /// bound, so it just kept counting instead of ever switching to months
    /// or years.
    func testAgeSwitchesFromWeeksToMonthsToYears() {
        let tenMonthsAgo = calendar.date(byAdding: .month, value: -10, to: now)!
        XCTAssertEqual(JackSummary.ageText(birthdate: tenMonthsAgo, now: now, calendar: calendar), "10 months old")

        let fourYearsAgo = calendar.date(byAdding: .year, value: -4, to: now)!
        XCTAssertEqual(JackSummary.ageText(birthdate: fourYearsAgo, now: now, calendar: calendar), "4 years old")

        let twentyFiveMonthsAgo = calendar.date(byAdding: .month, value: -25, to: now)!
        XCTAssertEqual(JackSummary.ageText(birthdate: twentyFiveMonthsAgo, now: now, calendar: calendar), "2 years old")
    }

    func testHourOfDayMatchesTheWallClockTimeLabelReads() {
        let dayStart = chicago(2026, 10, 27, 0, 0)
        let event = chicago(2026, 10, 27, 9, 15)

        XCTAssertEqual(JackSummary.hourOfDay(event, dayStart: dayStart, calendar: calendar), 9.25, accuracy: 0.001)
        XCTAssertEqual(JackSummary.timeLabel(event, calendar: calendar), "9:15 AM")
    }

    func testHourOfDayClampsBeforeMidnightAndAtTheNextDayToTheAxisEdges() {
        let dayStart = chicago(2026, 10, 27, 0, 0)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)!

        XCTAssertEqual(JackSummary.hourOfDay(chicago(2026, 10, 26, 23, 0), dayStart: dayStart, calendar: calendar), 0)
        XCTAssertEqual(JackSummary.hourOfDay(dayEnd, dayStart: dayStart, calendar: calendar), 24)
    }

    /// DST springs forward at 2am local on March 8, 2026 — that day only
    /// has 23 real hours between midnight and 9:15 AM, so a naive
    /// `date.timeIntervalSince(dayStart) / 3600` would read 8.25, an hour
    /// earlier than the clock a nap's own row actually shows (TestFlight
    /// 8301: a sleep mark drawn hours away from where it was logged).
    /// Reading `date`'s own wall-clock components instead keeps the two in
    /// sync on every day, DST transition or not.
    func testHourOfDaySurvivesASpringForwardDST() {
        let dayStart = chicago(2026, 3, 8, 0, 0)
        let event = chicago(2026, 3, 8, 9, 15)

        XCTAssertEqual(event.timeIntervalSince(dayStart) / 3600, 8.25, accuracy: 0.001)
        XCTAssertEqual(JackSummary.hourOfDay(event, dayStart: dayStart, calendar: calendar), 9.25, accuracy: 0.001)
    }

    private func summarize(
        now: Date? = nil,
        preferredUnits: String? = "oz",
        locale: Locale? = nil,
        birthdate: Date? = nil,
        feeds: [JackFeedEvent] = [],
        diapers: [JackDiaperEvent] = [],
        pumps: [JackPumpEvent] = []
    ) -> JackSummary {
        JackSummary.make(
            childName: "Jack",
            birthdate: birthdate,
            preferredUnits: preferredUnits,
            feeds: feeds,
            diapers: diapers,
            pumps: pumps,
            skippedRecords: 0,
            now: now ?? self.now,
            calendar: calendar,
            locale: locale ?? calendar.locale!
        )
    }

    private func diaper(_ id: String, at date: Date, mode: String) -> JackDiaperEvent {
        JackDiaperEvent(id: id, start: date, kind: JackDiaperKind(rawValue: mode)!)
    }

    private func bottle(_ id: String, at date: Date, amount: Double?, units: String) -> JackFeedEvent {
        JackFeedEvent(
            id: id,
            start: date,
            kind: .bottle,
            bottleAmount: amount,
            bottleUnit: VolumeUnit(rawValue: units),
            bottleType: "Formula",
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
            leftSeconds: 600,
            rightSeconds: 0
        )
    }

    private func chicago(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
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
}

final class HuckleberryDecodingTests: XCTestCase {
    private var calendar: Calendar!
    private var window: DateInterval!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        let start = date(2026, 10, 20, 0, 0)
        let end = date(2026, 10, 29, 0, 0)
        window = DateInterval(start: start, end: end)
    }

    func testMultiEntryDiapersAreExpandedAndFiltered() {
        let inside = date(2026, 10, 27, 9, 30).timeIntervalSince1970
        let outside = date(2026, 10, 1, 9, 0).timeIntervalSince1970
        let decoded = HuckleberryDecoder.decode(
            feedDocuments: [],
            diaperDocuments: [
                HuckleberryRawDocument(id: "batch", fields: [
                    "multi": true,
                    "data": [
                        "pee": ["mode": "pee", "start": inside, "offset": -300],
                        "old": ["mode": "poo", "start": outside, "offset": -300]
                    ]
                ]),
                HuckleberryRawDocument(id: "pee", fields: [
                    "mode": "pee",
                    "start": inside,
                    "offset": -300
                ])
            ],
            pumpDocuments: [],
            window: window
        )

        XCTAssertEqual(decoded.diapers.map(\.id), ["pee"])
        XCTAssertEqual(decoded.skippedRecords, 0)
    }

    func testUnknownModeIsSkippedAndMillisecondsStillCount() {
        let instant = date(2026, 10, 27, 10, 0)
        let decoded = HuckleberryDecoder.decode(
            feedDocuments: [
                HuckleberryRawDocument(id: "mystery", fields: [
                    "mode": "tube",
                    "start": instant.timeIntervalSince1970
                ]),
                HuckleberryRawDocument(id: "ms", fields: [
                    "mode": "bottle",
                    "start": instant.timeIntervalSince1970 * 1000,
                    "amount": "4",
                    "units": "OZ"
                ])
            ],
            diaperDocuments: [
                HuckleberryRawDocument(id: "potty", fields: [
                    "mode": "pee",
                    "start": instant.timeIntervalSince1970,
                    "isPotty": true
                ])
            ],
            pumpDocuments: [
                HuckleberryRawDocument(id: "pump", fields: [
                    "start": instant.timeIntervalSince1970,
                    "leftAmount": 1.5,
                    "rightAmount": 1.5,
                    "units": "oz",
                    "entryMode": "total"
                ])
            ],
            window: window
        )

        XCTAssertEqual(decoded.skippedRecords, 1)
        XCTAssertEqual(decoded.diapers.count, 0)
        XCTAssertEqual(decoded.feeds.count, 1)
        XCTAssertEqual(decoded.feeds[0].bottleAmount, 4)
        XCTAssertEqual(decoded.feeds[0].bottleUnit, .oz)
        XCTAssertEqual(decoded.feeds[0].start, instant)
        XCTAssertEqual(decoded.pumps[0].amount, 3)
    }

    func testIntegerAmountsOfZeroAndOneAreKept() {
        let instant = date(2026, 10, 27, 10, 0)
        let decoded = HuckleberryDecoder.decode(
            feedDocuments: [
                HuckleberryRawDocument(id: "one", fields: [
                    "mode": "bottle",
                    "start": instant.timeIntervalSince1970,
                    "amount": NSNumber(value: 1),
                    "units": "oz"
                ]),
                HuckleberryRawDocument(id: "zero", fields: [
                    "mode": "bottle",
                    "start": instant.timeIntervalSince1970,
                    "amount": NSNumber(value: 0),
                    "units": "oz"
                ])
            ],
            diaperDocuments: [],
            pumpDocuments: [],
            window: window
        )

        XCTAssertEqual(decoded.feeds.map(\.bottleAmount), [1, 0])
    }

    func testBooleanMultiFlagBridgedAsNumberStillExpands() {
        let decoded = HuckleberryDecoder.decode(
            feedDocuments: [],
            diaperDocuments: [
                HuckleberryRawDocument(id: "batch", fields: [
                    "multi": NSNumber(value: true),
                    "data": [
                        "one": ["mode": "dry", "start": date(2026, 10, 27, 8, 0).timeIntervalSince1970]
                    ]
                ])
            ],
            pumpDocuments: [],
            window: window
        )

        XCTAssertEqual(decoded.diapers.map(\.kind), [.dry])
    }

    func testPreferredUnitsFallBackToTheLastBottle() {
        XCTAssertEqual(
            HuckleberryDecoder.preferredUnits(fromFeedDocument: [
                "prefs": ["bottleUnits": "oz", "lastBottle": ["bottleUnits": "ml"]]
            ]),
            "oz"
        )
        XCTAssertEqual(
            HuckleberryDecoder.preferredUnits(fromFeedDocument: [
                "prefs": ["lastBottle": ["bottleUnits": "ml"]]
            ]),
            "ml"
        )
        XCTAssertNil(HuckleberryDecoder.preferredUnits(fromFeedDocument: ["prefs": ["bottleUnits": "cups"]]))
    }

    func testBirthdateAcceptsACalendarDayOrTimestamp() {
        let day = HuckleberryDecoder.parseBirthdate("2026-10-02", calendar: calendar)
        XCTAssertEqual(day, date(2026, 10, 2, 12, 0))

        let seconds = date(2026, 10, 2, 8, 0).timeIntervalSince1970
        let parsed = HuckleberryDecoder.parseBirthdate(["seconds": seconds], calendar: calendar)
        XCTAssertEqual(parsed, date(2026, 10, 2, 8, 0))
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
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
}

final class HuckleberryChildPickerTests: XCTestCase {
    func testJackNicknameBeatsTheLastOpenedChild() {
        let children = [
            HuckleberryChildChoice(id: "older", nickname: "Sam"),
            HuckleberryChildChoice(id: "baby", nickname: "Jack")
        ]
        XCTAssertEqual(
            HuckleberryChildPicker.pick(children: children, lastChildID: "older", preferredName: "Jack"),
            "baby"
        )
    }

    func testProfileNameIsUsedWhenNicknamesDoNotSayJack() {
        let children = [
            HuckleberryChildChoice(id: "a", nickname: nil),
            HuckleberryChildChoice(id: "b", nickname: "Baby")
        ]
        XCTAssertEqual(
            HuckleberryChildPicker.pick(children: children, namesByID: ["a": "Jack Erdahl"], lastChildID: "b", preferredName: "Jack"),
            "a"
        )
    }

    func testLastChildThenFirstChild() {
        let children = [
            HuckleberryChildChoice(id: "a", nickname: "Sam"),
            HuckleberryChildChoice(id: "b", nickname: "Ada")
        ]
        XCTAssertEqual(HuckleberryChildPicker.pick(children: children, lastChildID: "b"), "b")
        XCTAssertEqual(HuckleberryChildPicker.pick(children: children, lastChildID: nil), "a")
    }
}

final class HuckleberryConfigTests: XCTestCase {
    func testPublishedFirebaseConfigMatchesTheCommunityClients() {
        XCTAssertEqual(HuckleberryFirebaseConfig.apiKey, "AIzaSyApGVHktXeekGyAt-G6dIeWHUkq2oXqcjg")
        XCTAssertEqual(HuckleberryFirebaseConfig.apiKey.count, 39)
        XCTAssertEqual(HuckleberryFirebaseConfig.projectID, "simpleintervals")
        XCTAssertEqual(HuckleberryFirebaseConfig.projectNumber, "219218185774")
        XCTAssertEqual(
            HuckleberryFirebaseConfig.publishedAndroidAppID,
            "1:219218185774:android:a3e215cc246b92b0"
        )
        XCTAssertTrue(
            HuckleberryFirebaseConfig.iosClientAppID.range(
                of: #"^1:\d+:ios:[0-9a-fA-F]+$"#,
                options: .regularExpression
            ) != nil
        )
    }

    func testHuckleberrySourcesDoNotTouchUserDefaultsOrWriteToFirestore() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let folder = root.appendingPathComponent("ErdahlFamilyHub/Services/Huckleberry")
        guard FileManager.default.fileExists(atPath: folder.path) else {
            throw XCTSkip("Huckleberry sources are not on this test device.")
        }
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty)
        let forbiddenWrites = ["setData", "updateData", "deleteDocument", "setValue(", ".update("]
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            XCTAssertFalse(source.contains("UserDefaults"), file.lastPathComponent)
            if file.lastPathComponent == "HuckleberryFirebaseClient.swift" {
                for token in forbiddenWrites {
                    XCTAssertFalse(source.contains(token), token)
                }
            }
        }
    }
}

@MainActor
final class JackStoreTests: XCTestCase {
    func testFailedRefreshKeepsTheLastSummary() async {
        let client = FakeHuckleberryClient()
        let credentials = MemoryCredentials()
        let store = makeStore(client: client, credentials: credentials)
        let morning = store.clock()
        client.snapshot = HuckleberryRawSnapshot(
            childID: "jack",
            childName: "Jack",
            birthdate: nil,
            preferredUnits: "oz",
            feedDocuments: [],
            diaperDocuments: [
                HuckleberryRawDocument(id: "pee", fields: [
                    "mode": "pee",
                    "start": morning.addingTimeInterval(-30 * 60).timeIntervalSince1970
                ])
            ],
            pumpDocuments: []
        )

        await store.signIn(email: "ben@example.com", password: "secret")

        XCTAssertEqual(store.summary?.diaperCountToday, 1)
        XCTAssertEqual(store.summary?.lastDiaperAgo, "30 min ago")
        XCTAssertEqual(credentials.secret?.password, "secret")
        XCTAssertEqual(credentials.secret?.refreshToken, "refresh-token")
        XCTAssertEqual(credentials.secret?.idToken, "id-token")
        let savedSummary = store.summary

        client.loadError = HuckleberryError.network
        await store.refresh()

        XCTAssertEqual(store.summary, savedSummary)
        XCTAssertTrue(store.statusIsError)
        XCTAssertEqual(store.statusMessage, HuckleberryError.network.localizedDescription)
        XCTAssertTrue(store.isSignedIn)
    }

    func testBadLoginDoesNotSignInOrSaveThePassword() async {
        let client = FakeHuckleberryClient()
        client.signInError = HuckleberryError.invalidLogin
        let credentials = MemoryCredentials()
        let store = makeStore(client: client, credentials: credentials)

        await store.signIn(email: "ben@example.com", password: "nope")

        XCTAssertFalse(store.isSignedIn)
        XCTAssertNil(store.summary)
        XCTAssertNil(credentials.secret)
        XCTAssertEqual(store.statusMessage, HuckleberryError.invalidLogin.localizedDescription)
    }

    func testSignOutClearsTheKeychainCopyAndTheSummary() async {
        let client = FakeHuckleberryClient()
        let credentials = MemoryCredentials()
        let store = makeStore(client: client, credentials: credentials)
        await store.signIn(email: "ben@example.com", password: "secret")
        XCTAssertNotNil(credentials.secret)

        await store.signOut()

        XCTAssertFalse(store.isSignedIn)
        XCTAssertNil(store.summary)
        XCTAssertNil(store.dashboard)
        XCTAssertNil(credentials.secret)
        XCTAssertNil(store.accountEmail)
        XCTAssertFalse(client.isSignedIn)
    }

    private func makeStore(client: FakeHuckleberryClient, credentials: MemoryCredentials) -> JackStore {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US")
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = 2026
        components.month = 10
        components.day = 27
        components.hour = 15
        components.minute = 0
        let now = components.date!
        return JackStore(
            client: client,
            credentials: credentials,
            calendar: calendar,
            clock: { now }
        )
    }
}

private final class FakeHuckleberryClient: HuckleberryClient {
    var preferredChildName: String?
    var isSignedIn = false
    var signInError: Error?
    var loadError: Error?
    var snapshot = HuckleberryRawSnapshot(
        childID: "jack",
        childName: "Jack",
        birthdate: nil,
        preferredUnits: "oz",
        feedDocuments: [],
        diaperDocuments: [],
        pumpDocuments: []
    )

    func signIn(email: String, password: String) async throws -> HuckleberrySession {
        if let signInError { throw signInError }
        isSignedIn = true
        return HuckleberrySession(
            userID: "uid",
            email: email,
            refreshToken: "refresh-token",
            idToken: "id-token",
            idTokenExpiration: Date(timeIntervalSince1970: 1_800_000_000)
        )
    }

    func restorePersistedUser() async throws -> HuckleberrySession? { nil }

    func signOut() async {
        isSignedIn = false
    }

    func loadSnapshot(window: DateInterval, calendar: Calendar) async throws -> HuckleberryRawSnapshot {
        if let loadError { throw loadError }
        return snapshot
    }

    func observeSnapshots(
        context: HuckleberryChildContext,
        window: DateInterval,
        onUpdate: @escaping (Result<HuckleberryRawSnapshot, Error>) -> Void
    ) -> HuckleberryObservation {
        NoObservation()
    }
}

private final class NoObservation: HuckleberryObservation {
    func cancel() {}
}

private final class MemoryCredentials: HuckleberryCredentialStoring {
    var secret: HuckleberrySecret?

    func load() throws -> HuckleberrySecret? { secret }

    func save(_ secret: HuckleberrySecret) throws {
        self.secret = secret
    }

    func clear() throws {
        secret = nil
    }
}
