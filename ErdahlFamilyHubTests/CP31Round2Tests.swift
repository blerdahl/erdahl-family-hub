import XCTest
@testable import ErdahlFamilyHub

/// CP-31 round 2 (Dec 23, 2026): date-only due dates across time zones, plus new scenarios.
final class CP31Round2Tests: XCTestCase {
    private func cal(_ tz: String, locale: String = "en_US") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: tz)!
        calendar.locale = Locale(identifier: locale)
        return calendar
    }

    private func date(_ calendar: Calendar, _ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func todo(_ id: String, _ title: String, due: Date?, done: Bool = false) -> ReminderItem {
        ReminderItem(
            id: id, title: title, notes: "", isCompleted: done, dueDate: due, dueHasTime: false,
            completionDate: nil, createdAt: Date(timeIntervalSince1970: 0), listID: "house", listName: "House",
            bucket: .house, hasAlarm: false, choreFrequency: nil, assignee: nil, kidID: nil, starValue: 1
        )
    }

    private let zones = ["Pacific/Kiritimati", "Pacific/Auckland", "Asia/Tokyo", "Asia/Kolkata", "UTC", "America/Chicago", "America/Los_Angeles", "Pacific/Honolulu", "Etc/GMT+12"]

    private func inZone<T>(_ id: String, _ body: () throws -> T) rethrows -> T {
        let saved = DateOnlyDue.timeZoneOverrideForTesting
        DateOnlyDue.timeZoneOverrideForTesting = TimeZone(identifier: id)!
        defer { DateOnlyDue.timeZoneOverrideForTesting = saved }
        return try body()
    }

    private func ymd(_ date: Date, _ zone: String) -> [Int] {
        let c = DateOnlyDue.gregorian(in: TimeZone(identifier: zone)!).dateComponents([.year, .month, .day, .hour], from: date)
        return [c.year!, c.month!, c.day!, c.hour!]
    }

    private func localNoon(_ zone: String, _ y: Int, _ m: Int, _ d: Int) -> Date {
        DateOnlyDue.localNoon(year: y, month: m, day: d, timeZone: TimeZone(identifier: zone)!)!
    }

    private func encodeRecord(due: Date?, hasTime: Bool) throws -> String {
        let record = HouseholdListRecord(bucket: .house, title: "Pay rent", dueDate: due, dueHasTime: hasTime)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return String(data: try encoder.encode(record), encoding: .utf8)!
    }

    private func decodeRecord(_ json: String) throws -> HouseholdListRecord {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(HouseholdListRecord.self, from: json.data(using: .utf8)!)
    }

    private func encodeCustom(due: Date?, hasTime: Bool) throws -> String {
        let item = HouseholdCustomListItem(listID: "L", title: "Pack", dueDate: due, dueHasTime: hasTime)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return String(data: try encoder.encode(item), encoding: .utf8)!
    }

    private func decodeCustom(_ json: String) throws -> HouseholdCustomListItem {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(HouseholdCustomListItem.self, from: json.data(using: .utf8)!)
    }

    // MARK: Date-only due dates and time zones

    func testTimeZoneOverrideWorks() {
        inZone("Asia/Tokyo") { XCTAssertEqual(DateOnlyDue.deviceTimeZone.identifier, "Asia/Tokyo") }
    }

    func testNewDateOnlyDueKeepsItsDayInEveryZone() throws {
        for writer in zones {
            let json = try inZone(writer) { try encodeRecord(due: localNoon(writer, 2026, 12, 25), hasTime: false) }
            XCTAssertTrue(json.contains("\"dueDay\":\"2026-12-25\""), json)
            XCTAssertTrue(json.contains("2026-12-25T12:00:00Z"), json)
            for reader in zones {
                let decoded = try inZone(reader) { try decodeRecord(json) }
                XCTAssertEqual(ymd(decoded.dueDate!, reader), [2026, 12, 25, 12], "\(writer) -> \(reader)")
            }
        }
    }

    func testCustomListDateOnlyDueKeepsItsDayInEveryZone() throws {
        let json = try inZone("Pacific/Honolulu") { try encodeCustom(due: localNoon("Pacific/Honolulu", 2027, 1, 1), hasTime: false) }
        for reader in zones {
            let decoded = try inZone(reader) { try decodeCustom(json) }
            XCTAssertEqual(ymd(decoded.dueDate!, reader), [2027, 1, 1, 12], reader)
        }
    }

    func testYearBoundaryAndLeapDayKeepTheirDay() throws {
        for (y, m, d) in [(2026, 12, 31), (2027, 1, 1), (2028, 2, 29), (2028, 3, 1)] {
            let json = try inZone("Pacific/Kiritimati") { try encodeRecord(due: localNoon("Pacific/Kiritimati", y, m, d), hasTime: false) }
            for reader in ["Etc/GMT+12", "Pacific/Honolulu", "America/Chicago"] {
                let decoded = try inZone(reader) { try decodeRecord(json) }
                XCTAssertEqual(ymd(decoded.dueDate!, reader), [y, m, d, 12], "\(y)-\(m)-\(d) in \(reader)")
            }
        }
    }

    func testDSTDaysKeepTheirDay() throws {
        // US spring forward Mar 14 2027, fall back Nov 7 2027.
        for (m, d) in [(3, 14), (11, 7)] {
            let json = try inZone("America/Chicago") { try encodeRecord(due: localNoon("America/Chicago", 2027, m, d), hasTime: false) }
            for reader in zones {
                let decoded = try inZone(reader) { try decodeRecord(json) }
                XCTAssertEqual(ymd(decoded.dueDate!, reader), [2027, m, d, 12], reader)
            }
        }
    }

    func testTwelveHourOffsetsBothDirections() throws {
        // +14 to -12 is 26 hours apart: the worst case for an instant.
        let east = try inZone("Pacific/Kiritimati") { try encodeRecord(due: localNoon("Pacific/Kiritimati", 2026, 6, 10), hasTime: false) }
        let west = try inZone("Etc/GMT+12") { try encodeRecord(due: localNoon("Etc/GMT+12", 2026, 6, 10), hasTime: false) }
        XCTAssertEqual(ymd(try inZone("Etc/GMT+12") { try decodeRecord(east) }.dueDate!, "Etc/GMT+12"), [2026, 6, 10, 12])
        XCTAssertEqual(ymd(try inZone("Pacific/Kiritimati") { try decodeRecord(west) }.dueDate!, "Pacific/Kiritimati"), [2026, 6, 10, 12])
    }

    func testOlderBuildDroppingDueDayStillReadsNoonUTCDay() throws {
        // An older build re-saves the record and drops the unknown dueDay key.
        let json = try inZone("America/Chicago") { try encodeRecord(due: localNoon("America/Chicago", 2026, 12, 25), hasTime: false) }
        let stripped = json.replacingOccurrences(of: ",\"dueDay\":\"2026-12-25\"", with: "").replacingOccurrences(of: "\"dueDay\":\"2026-12-25\",", with: "")
        XCTAssertFalse(stripped.contains("dueDay"), stripped)
        for reader in ["Pacific/Auckland", "Asia/Tokyo", "America/Chicago", "Pacific/Honolulu", "Etc/GMT+12"] {
            let decoded = try inZone(reader) { try decodeRecord(stripped) }
            XCTAssertEqual(ymd(decoded.dueDate!, reader), [2026, 12, 25, 12], reader)
        }
    }

    func testLegacyDateOnlyValueKeepsDayOfZoneItWasWrittenIn() throws {
        // Written by an older build in Chicago: Dec 25 at 3 PM local (21:00 UTC).
        let legacy = "{\"id\":\"a\",\"bucket\":\"house\",\"title\":\"Old\",\"notes\":\"\",\"isCompleted\":false,\"dueDate\":\"2026-12-25T21:00:00Z\",\"dueHasTime\":false,\"createdAt\":\"2026-12-01T00:00:00Z\"}"
        UserDefaults.standard.set("America/Chicago", forKey: DateOnlyDue.legacyTimeZoneKey)
        defer { UserDefaults.standard.removeObject(forKey: DateOnlyDue.legacyTimeZoneKey) }
        for reader in zones {
            let decoded = try inZone(reader) { try decodeRecord(legacy) }
            XCTAssertEqual(ymd(decoded.dueDate!, reader), [2026, 12, 25, 12], reader)
        }
        // Re-saving it on a phone in Tokyo upgrades it to the floating format on the same day.
        let resaved = try inZone("Asia/Tokyo") { try encodeRecord(due: decodeRecord(legacy).dueDate, hasTime: false) }
        XCTAssertTrue(resaved.contains("\"dueDay\":\"2026-12-25\""), resaved)
    }

    func testLegacyMidnightValueWrittenInTokyoReadInChicago() throws {
        // Tokyo midnight Dec 25 = 15:00 UTC Dec 24.
        let legacy = "{\"id\":\"a\",\"bucket\":\"house\",\"title\":\"Old\",\"notes\":\"\",\"isCompleted\":false,\"dueDate\":\"2026-12-24T15:00:00Z\",\"dueHasTime\":false,\"createdAt\":\"2026-12-01T00:00:00Z\"}"
        UserDefaults.standard.set("Asia/Tokyo", forKey: DateOnlyDue.legacyTimeZoneKey)
        defer { UserDefaults.standard.removeObject(forKey: DateOnlyDue.legacyTimeZoneKey) }
        let decoded = try inZone("America/Chicago") { try decodeRecord(legacy) }
        XCTAssertEqual(ymd(decoded.dueDate!, "America/Chicago"), [2026, 12, 25, 12])
    }

    func testLegacyCustomListValueKeepsItsDay() throws {
        let legacy = "{\"id\":\"a\",\"listID\":\"L\",\"title\":\"Old\",\"isCompleted\":false,\"createdAt\":\"2026-12-01T00:00:00Z\",\"notes\":\"\",\"dueDate\":\"2026-12-26T03:00:00Z\",\"dueHasTime\":false}"
        // 03:00 UTC Dec 26 is 7 PM Dec 25 in Chicago.
        UserDefaults.standard.set("America/Chicago", forKey: DateOnlyDue.legacyTimeZoneKey)
        defer { UserDefaults.standard.removeObject(forKey: DateOnlyDue.legacyTimeZoneKey) }
        let decoded = try inZone("Asia/Tokyo") { try decodeCustom(legacy) }
        XCTAssertEqual(ymd(decoded.dueDate!, "Asia/Tokyo"), [2026, 12, 25, 12])
    }

    func testTimedDueDateIsStillAnInstant() throws {
        let instant = DateOnlyDue.utc.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 21))!
        let json = try inZone("America/Chicago") { try encodeRecord(due: instant, hasTime: true) }
        XCTAssertFalse(json.contains("dueDay"))
        XCTAssertTrue(json.contains("2026-12-25T21:00:00Z"), json)
        let decoded = try inZone("Asia/Tokyo") { try decodeRecord(json) }
        XCTAssertEqual(decoded.dueDate, instant)
        XCTAssertTrue(decoded.dueHasTime)
    }

    func testNoDueDateStaysNil() throws {
        let json = try encodeRecord(due: nil, hasTime: false)
        XCTAssertNil(try decodeRecord(json).dueDate)
        XCTAssertNil(try decodeCustom(encodeCustom(due: nil, hasTime: false)).dueDate)
    }

    func testOlderRecordMissingFieldsStillDecodes() throws {
        let decoded = try decodeRecord("{\"title\":\"Sparse\"}")
        XCTAssertEqual(decoded.title, "Sparse")
        XCTAssertNil(decoded.dueDate)
    }

    func testRoundTripInSameZoneIsStable() throws {
        let json1 = try inZone("America/Chicago") { try encodeRecord(due: localNoon("America/Chicago", 2027, 2, 28), hasTime: false) }
        let json2 = try inZone("America/Chicago") { try encodeRecord(due: decodeRecord(json1).dueDate, hasTime: false) }
        let d1 = try decodeRecord(json1), d2 = try decodeRecord(json2)
        XCTAssertEqual(d1.dueDate, d2.dueDate)
    }

    func testRemindersDateOnlyComponentsReadByDay() {
        for zone in zones {
            let noon = DateOnlyDue.inMemory(year: 2026, month: 12, day: 31, current: TimeZone(identifier: zone)!)
            XCTAssertEqual(ymd(noon!, zone), [2026, 12, 31, 12], zone)
        }
    }

    func testDueDayParsingRejectsGarbage() {
        XCTAssertNil(DateOnlyDue.parseDay("2026-13-01"))
        XCTAssertNil(DateOnlyDue.parseDay("tomorrow"))
        XCTAssertNil(DateOnlyDue.parseDay("2026-12"))
        XCTAssertEqual(DateOnlyDue.parseDay("2026-12-25")?.day, 25)
    }

    func testDateOnlyOverdueUsesLocalDayAfterZoneChange() throws {
        let json = try inZone("America/Chicago") { try encodeRecord(due: localNoon("America/Chicago", 2026, 12, 25), hasTime: false) }
        try inZone("Asia/Tokyo") {
            let due = try decodeRecord(json).dueDate!
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
            let item = ReminderItem(id: "x", title: "t", notes: "", isCompleted: false, dueDate: due, dueHasTime: false, completionDate: nil, createdAt: due, listID: "h", listName: "H", bucket: .house, hasAlarm: false)
            let dec25evening = cal.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 23))!
            let dec26morning = cal.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 1))!
            XCTAssertFalse(item.isOverdue(at: dec25evening, calendar: cal))
            XCTAssertTrue(item.isDueToday(at: dec25evening, calendar: cal))
            XCTAssertTrue(item.isOverdue(at: dec26morning, calendar: cal))
        }
    }

    // MARK: Groceries: duplicates and quantities

    func testCountMarkerBeforeNameMatchesPlainItem() {
        for t in ["2x milk", "2 x milk", "2× milk"] {
            XCTAssertEqual(PantryName.matchKey(t), PantryName.matchKey("milk"), t)
        }
    }

    func testTrailingCountMatchesPlainItem() {
        for t in ["milk x2", "milk x 2", "milk ×2", "milk (2)", "milk (x2)"] {
            XCTAssertEqual(PantryName.matchKey(t), PantryName.matchKey("milk"), t)
        }
    }

    func testBrandNamesStartingWithANumberKeepTheNumber() {
        XCTAssertEqual(PantryName.matchKey("7up"), "7up")
        XCTAssertEqual(PantryName.matchKey("7-up"), "7-up")
        XCTAssertNotEqual(PantryName.matchKey("7up"), PantryName.matchKey("up"))
    }

    func testQuantityAndUnitPrefixesStillIgnored() {
        XCTAssertEqual(PantryName.matchKey("2 lbs milk"), "milk")
        XCTAssertEqual(PantryName.matchKey("2lb milk"), "milk")
        XCTAssertEqual(PantryName.matchKey("500g flour"), "flour")
        XCTAssertEqual(PantryName.matchKey("2% milk"), "2% milk")
        XCTAssertEqual(PantryName.matchKey("12 eggs"), "eggs")
    }

    func testBareCountWordsAreNotEmptied() {
        XCTAssertFalse(PantryName.matchKey("x2").isEmpty)
        XCTAssertFalse(PantryName.matchKey("(2)").isEmpty)
    }

    func testVeryLongAndEmojiGroceryTitlesMatchThemselves() {
        let long = String(repeating: "Organic banana ", count: 40) + "🍌"
        XCTAssertEqual(PantryName.matchKey(long), PantryName.matchKey("  " + long.uppercased()))
        XCTAssertTrue(PantryName.isAlreadyListed("🍌 Bananas", openTitles: ["🍌 bananas"]))
    }

    // MARK: Premium expiring mid-session

    func testOwnPremiumEndsAtItsExpiryWithoutARefresh() {
        let expiry = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(Entitlements.ownPremiumActive(isPremium: true, until: expiry, now: expiry.addingTimeInterval(-1)))
        XCTAssertFalse(Entitlements.ownPremiumActive(isPremium: true, until: expiry, now: expiry))
        XCTAssertFalse(Entitlements.ownPremiumActive(isPremium: true, until: expiry, now: expiry.addingTimeInterval(3600)))
        XCTAssertTrue(Entitlements.ownPremiumActive(isPremium: true, until: .distantFuture, now: expiry))
        XCTAssertTrue(Entitlements.ownPremiumActive(isPremium: true, until: nil, now: expiry))
        XCTAssertFalse(Entitlements.ownPremiumActive(isPremium: false, until: .distantFuture, now: expiry))
    }

    // MARK: Monday-first and 24-hour locales

    func testMondayFirstLocaleStartsWeeksOnMonday() {
        var c = cal("Europe/Berlin", locale: "de_DE")
        c.firstWeekday = 2
        let wed = date(c, 2026, 12, 30, 12)
        let start = WeekCalendar.startOfWeek(containing: wed, calendar: c)
        XCTAssertEqual(c.component(.weekday, from: start), 2)
        XCTAssertEqual(c.component(.day, from: start), 28)
        let days = WeekCalendar.days(containing: wed, calendar: c)
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(c.component(.weekday, from: days.last!), 1)
        var us = cal("America/Chicago")
        us.firstWeekday = 1
        XCTAssertEqual(us.component(.weekday, from: WeekCalendar.startOfWeek(containing: wed, calendar: us)), 1)
    }

    func testMondayFirstMonthGridAcrossYearBoundary() {
        var c = cal("en_GB" == "" ? "UTC" : "Europe/London", locale: "en_GB")
        c.firstWeekday = 2
        let grid = MonthCalendar.gridDays(containing: date(c, 2027, 1, 15), calendar: c)
        XCTAssertEqual(grid.count % 7, 0)
        XCTAssertEqual(c.component(.weekday, from: grid.first!), 2)
        XCTAssertTrue(grid.contains { c.component(.year, from: $0) == 2026 })
    }

    // MARK: Leap day

    func testLeapDayMonthGridAndWeek() {
        let c = cal("America/Chicago")
        let leap = date(c, 2028, 2, 29, 12)
        let grid = MonthCalendar.gridDays(containing: leap, calendar: c)
        XCTAssertEqual(grid.count % 7, 0)
        XCTAssertTrue(grid.contains { c.isDate($0, inSameDayAs: leap) })
        XCTAssertEqual(c.range(of: .day, in: .month, for: leap)?.count, 29)
        let next = ScheduleNavigation.shifted(leap, by: 1, month: true, calendar: c)
        XCTAssertEqual(c.component(.month, from: next), 3)
        let nonLeap = date(c, 2027, 2, 28, 12)
        XCTAssertEqual(c.range(of: .day, in: .month, for: nonLeap)?.count, 28)
    }

    func testDateOnlyDueOnLeapDayKeepsItsDayAcrossZones() throws {
        let json = try inZone("Asia/Tokyo") { try encodeRecord(due: localNoon("Asia/Tokyo", 2028, 2, 29), hasTime: false) }
        for reader in zones {
            XCTAssertEqual(ymd(try inZone(reader) { try decodeRecord(json) }.dueDate!, reader), [2028, 2, 29, 12], reader)
        }
    }

    // MARK: Kids: none or many

    func testAskWithNoKidsAndSixKids() {
        XCTAssertEqual(AskKidResolver.readTargets(for: "when did the baby eat", kids: []).count, 0)
        if case .noKids = AskKidResolver.actionTarget(named: nil, question: "log a feed", kids: []) {} else { XCTFail("expected noKids") }
        let six = (1...6).map { AskKidRef(id: "k\($0)", name: "Kid\($0)") }
        XCTAssertEqual(AskKidResolver.readTargets(for: "how did everyone sleep", kids: six).count, 6)
        XCTAssertEqual(AskKidResolver.readTargets(for: "did Kid6 nap", kids: six).map(\.id), ["k6"])
        if case .askWhich(let names) = AskKidResolver.actionTarget(named: nil, question: "log a diaper", kids: six) {
            XCTAssertEqual(names.count, 6)
            let message = AskKidResolver.askWhichMessage(names: names)
            XCTAssertTrue(message.contains("Kid5, or Kid6"), message)
        } else { XCTFail("expected askWhich") }
        if case .kid(let k) = AskKidResolver.actionTarget(named: "Kid3", question: nil, kids: six) { XCTAssertEqual(k.id, "k3") } else { XCTFail("expected Kid3") }
    }

    func testVeryLongKidNameInAskWhichMessage() {
        let long = String(repeating: "Alexandria", count: 30)
        let message = AskKidResolver.askWhichMessage(names: [long, "Sam 🐣"])
        XCTAssertTrue(message.contains(long))
        XCTAssertTrue(message.contains("Sam 🐣"))
    }

    // MARK: Large data

    func testFiveHundredTodosSortAndCountOverdue() {
        let c = cal("America/Chicago")
        let now = date(c, 2026, 12, 23, 12)
        let items = (0..<500).map { i in todo("t\(i)", "Todo \(i)", due: date(c, 2026, 12, 1).addingTimeInterval(Double(i) * 7200), done: i % 5 == 0) }
        let sorted = items.sortedForTodos()
        XCTAssertEqual(sorted.count, 500)
        XCTAssertEqual(Set(sorted.map(\.id)).count, 500)
        XCTAssertEqual(items.filter { $0.isOverdue(at: now, calendar: c) }.count, items.filter { !$0.isCompleted && $0.dueDate! < c.startOfDay(for: now) }.count)
    }

    func testThousandEventsMergeKeepsDistinctEvents() {
        var records: [ScheduleEventRecord] = []
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        for i in 0..<1000 {
            let start = base.addingTimeInterval(Double(i) * 1800)
            records.append(ScheduleEventRecord(occurrenceID: "e\(i)", calendarItemIdentifier: "e\(i)", title: "Event \(i)", location: "", notes: "", start: start, end: start.addingTimeInterval(1800), isAllDay: false, calendarID: "a", calendarTitle: "A", isRecurring: false, allowsModifications: true))
            if i % 2 == 0 {
                records.append(ScheduleEventRecord(occurrenceID: "d\(i)", calendarItemIdentifier: "d\(i)", title: "event \(i)", location: "", notes: "", start: start, end: start.addingTimeInterval(1800), isAllDay: false, calendarID: "b", calendarTitle: "B", isRecurring: false, allowsModifications: false))
            }
        }
        let merged = ScheduleEventMerger.merge(records)
        XCTAssertEqual(merged.count, 1000)
    }
}
