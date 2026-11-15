import XCTest
@testable import ErdahlFamilyHub

final class JackHealthAndSolidsTests: XCTestCase {
    // MARK: - Fever classification

    func testBelowFeverThresholdIsNone() {
        XCTAssertEqual(FeverClassifier.classify(valueF: 99.9, ageInMonths: 1), .none)
    }

    func testHighFeverUnderThreeMonthsCallsPediatricianNow() {
        XCTAssertEqual(FeverClassifier.classify(valueF: 100.4, ageInMonths: 1), .callPediatricianNow)
    }

    func testHighFeverAtThreeMonthsOrOlderIsNotFlaggedAsUrgent() {
        XCTAssertEqual(FeverClassifier.classify(valueF: 101, ageInMonths: 3), .none)
        XCTAssertEqual(FeverClassifier.classify(valueF: 101, ageInMonths: 24), .none)
    }

    func testUnknownAgeIsTreatedAsUnderThreeMonths() {
        XCTAssertEqual(FeverClassifier.classify(valueF: 100.4, ageInMonths: nil), .callPediatricianNow)
        XCTAssertEqual(FeverClassifier.classify(valueF: 99, ageInMonths: nil), .none)
    }

    func testEmergencyThresholdAppliesAtAnyAge() {
        XCTAssertEqual(FeverClassifier.classify(valueF: 104.1, ageInMonths: 24), .emergency)
        XCTAssertEqual(FeverClassifier.classify(valueF: 104.1, ageInMonths: nil), .emergency)
        XCTAssertEqual(FeverClassifier.classify(valueF: 104, ageInMonths: 24), .none)
    }

    func testCelsiusAndFahrenheitClassifyIdentically() {
        let fahrenheitReading = TemperatureReading.create(kidID: nil, value: 100.4, unit: .f, date: Date())
        let celsiusReading = TemperatureReading.create(kidID: nil, value: 38.0, unit: .c, date: Date())
        XCTAssertEqual(
            FeverClassifier.classify(fahrenheitReading, ageInMonths: 1),
            FeverClassifier.classify(celsiusReading, ageInMonths: 1)
        )

        let emergencyF = TemperatureReading.create(kidID: nil, value: 104.1, unit: .f, date: Date())
        let emergencyC = TemperatureReading.create(kidID: nil, value: 40.1, unit: .c, date: Date())
        XCTAssertEqual(
            FeverClassifier.classify(emergencyF, ageInMonths: 24),
            FeverClassifier.classify(emergencyC, ageInMonths: 24)
        )
    }

    // MARK: - Medicine dose thresholds

    func testDosesInLast24HoursOnlyCountsMatchingMedicineWithinWindow() {
        let now = Date()
        let doses = [
            MedicineDoseRecord.create(kidID: "k", medicineKey: "acetaminophen", medicineName: "Acetaminophen", amount: "5 mL", time: now.addingTimeInterval(-3600), notifyEnabled: false),
            MedicineDoseRecord.create(kidID: "k", medicineKey: "acetaminophen", medicineName: "Acetaminophen", amount: "5 mL", time: now.addingTimeInterval(-25 * 3600), notifyEnabled: false),
            MedicineDoseRecord.create(kidID: "k", medicineKey: "ibuprofen", medicineName: "Ibuprofen", amount: "5 mL", time: now.addingTimeInterval(-3600), notifyEnabled: false)
        ]
        XCTAssertEqual(JackMedicineDoseWarning.dosesInLast24Hours(doses, medicineKey: "acetaminophen", asOf: now), 1)
        XCTAssertEqual(JackMedicineDoseWarning.dosesInLast24Hours(doses, medicineKey: "ibuprofen", asOf: now), 1)
    }

    func testShouldWarnAtAcetaminophenAndIbuprofenThresholds() {
        XCTAssertFalse(JackMedicineDoseWarning.shouldWarn(count: 4, forKey: "acetaminophen"))
        XCTAssertTrue(JackMedicineDoseWarning.shouldWarn(count: 5, forKey: "acetaminophen"))
        XCTAssertFalse(JackMedicineDoseWarning.shouldWarn(count: 3, forKey: "ibuprofen"))
        XCTAssertTrue(JackMedicineDoseWarning.shouldWarn(count: 4, forKey: "ibuprofen"))
    }

    func testShouldWarnIsFalseForAnUnknownMedicine() {
        XCTAssertFalse(JackMedicineDoseWarning.shouldWarn(count: 100, forKey: "custom-medicine"))
    }

    func testAgeInWeeksMatchesTwelveWeekAcetaminophenGate() {
        let now = Date()
        let birthEightWeeksAgo = now.addingTimeInterval(-8 * 7 * 86400)
        let weeks = JackAgeMath.ageInWeeks(birthdate: birthEightWeeksAgo, now: now)
        XCTAssertEqual(weeks, 8, accuracy: 0.01)
        XCTAssertLessThan(weeks, JackMedicineCatalog.acetaminophen.ageWarningThresholdWeeks ?? 0)
    }

    // MARK: - Solids readiness

    func testSolidsReadyAgeIsSixMonths() {
        XCTAssertEqual(SolidsReadiness.readyAgeMonths, 6)
        XCTAssertFalse(SolidsReadiness.isTypicallyReady(ageInMonths: 4))
        XCTAssertFalse(SolidsReadiness.isTypicallyReady(ageInMonths: 5.9))
        XCTAssertTrue(SolidsReadiness.isTypicallyReady(ageInMonths: 6))
    }
}
