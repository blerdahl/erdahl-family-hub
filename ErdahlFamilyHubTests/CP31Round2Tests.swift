import XCTest
@testable import ErdahlFamilyHub

/// CP-31 round 2 (Dec 23, 2026): date-only due dates across time zones, plus new scenarios.
final class CP31Round2Tests: XCTestCase {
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
}
