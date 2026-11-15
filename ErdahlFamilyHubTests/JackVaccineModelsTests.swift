import XCTest
@testable import ErdahlFamilyHub

final class JackVaccineModelsTests: XCTestCase {
    private func row(_ id: String, ageInMonths: Double, records: [String: VaccineDoseRecord] = [:]) -> VaccineChecklistRow {
        let rows = JackVaccineSchedule.rows(records: records, ageInMonths: ageInMonths)
        guard let found = rows.first(where: { $0.item.id == id }) else {
            XCTFail("Expected a row for \(id)")
            return VaccineChecklistRow(item: JackVaccineSchedule.items[0], record: nil, status: .upcoming)
        }
        return found
    }

    func testBeforeWindowIsUpcoming() {
        // DTaP dose 1: earliest 2 months.
        XCTAssertEqual(row("dtap-1", ageInMonths: 1).status, .upcoming)
    }

    func testInsideWindowIsDueNow() {
        // DTaP dose 1: 2–2.5 months.
        XCTAssertEqual(row("dtap-1", ageInMonths: 2.2).status, .dueNow)
    }

    func testAfterWindowIsOverdue() {
        // DTaP dose 1: window ends at 2.5 months.
        XCTAssertEqual(row("dtap-1", ageInMonths: 3).status, .overdue)
    }

    func testGivenStatusWinsOverAge() {
        let given = Date()
        let records = ["dtap-1": VaccineDoseRecord(itemID: "dtap-1", kidID: "k1", givenDate: given, note: "")]
        XCTAssertEqual(row("dtap-1", ageInMonths: 30, records: records).status, .given(given))
    }

    func testWideWindowDueThroughoutItsRange() {
        // Hepatitis B dose 3: 6–18 months.
        XCTAssertEqual(row("hepb-3", ageInMonths: 6).status, .dueNow)
        XCTAssertEqual(row("hepb-3", ageInMonths: 12).status, .dueNow)
        XCTAssertEqual(row("hepb-3", ageInMonths: 18).status, .dueNow)
        XCTAssertEqual(row("hepb-3", ageInMonths: 5).status, .upcoming)
        XCTAssertEqual(row("hepb-3", ageInMonths: 19).status, .overdue)
    }

    func testBoosterWindowTwelveToFifteenMonths() {
        XCTAssertEqual(row("mmr-1", ageInMonths: 11).status, .upcoming)
        XCTAssertEqual(row("mmr-1", ageInMonths: 13).status, .dueNow)
        XCTAssertEqual(row("mmr-1", ageInMonths: 16).status, .overdue)
    }

    func testHepatitisADoseOneWindowNeverOverdueAtTwelveAndAHalfMonths() {
        // Regression: a 12–23 month window used to be flagged overdue at
        // 12.5 months under the old single-point-plus-grace rule.
        XCTAssertEqual(row("hepa-1", ageInMonths: 12.5).status, .dueNow)
        XCTAssertEqual(row("hepa-1", ageInMonths: 23).status, .dueNow)
        XCTAssertEqual(row("hepa-1", ageInMonths: 24).status, .overdue)
    }

    func testBrandDependentDosesAreNeverOverdue() {
        XCTAssertEqual(row("rv-3", ageInMonths: 6).status, .dueNow)
        XCTAssertEqual(row("rv-3", ageInMonths: 36).status, .dueNow)
        XCTAssertEqual(row("hib-3-brand", ageInMonths: 48).status, .dueNow)
    }

    func testSeasonalFluDoseIsNeverOverdue() {
        XCTAssertEqual(row("flu-1", ageInMonths: 6).status, .dueNow)
        XCTAssertEqual(row("flu-1", ageInMonths: 60).status, .dueNow)
    }

    func testMultipleDosesCanBeDueAtOnce() {
        let rows = JackVaccineSchedule.rows(records: [:], ageInMonths: 13)
        let dueIDs = rows.filter { $0.status == .dueNow }.map(\.item.id)
        XCTAssertTrue(dueIDs.contains("mmr-1"))
        XCTAssertTrue(dueIDs.contains("varicella-1"))
        XCTAssertTrue(dueIDs.contains("pcv-4"))
        XCTAssertTrue(dueIDs.contains("hib-3"))
    }

    func testRSVRowCoversBirthToEightMonths() {
        XCTAssertEqual(row("rsv-nirsevimab", ageInMonths: 0).status, .dueNow)
        XCTAssertEqual(row("rsv-nirsevimab", ageInMonths: 8).status, .dueNow)
        XCTAssertEqual(row("rsv-nirsevimab", ageInMonths: 9).status, .overdue)
    }
}
