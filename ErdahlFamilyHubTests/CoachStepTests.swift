import XCTest
@testable import ErdahlFamilyHub

final class CoachStepTests: XCTestCase {
    func testStepsHaveUniqueIDs() {
        let ids = CoachStep.all.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count, "Coach mark step ids double as coachFrames keys and must be unique")
    }

    func testFirstStepIsTheHomeWeather() {
        XCTAssertEqual(CoachStep.all.first?.id, "home.weather")
        XCTAssertEqual(CoachStep.all.first?.tab, .home)
    }

    func testLastStepIsAsk() {
        XCTAssertEqual(CoachStep.all.last?.id, "global.ask")
    }

    @MainActor
    func testStartCoachMarksBeginsAtFirstStepAndSwitchesTab() {
        let navigation = HubNavigation()
        navigation.tab = .kids
        navigation.startCoachMarks()
        XCTAssertEqual(navigation.coachStep, 0)
        XCTAssertEqual(navigation.tab, CoachStep.all[0].tab)
    }
}
