import XCTest
@testable import ErdahlFamilyHub

final class JackKidsSectionPlannerTests: XCTestCase {
    private let calendar = Calendar(identifier: .gregorian)
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func days(ago: Int) -> Date {
        calendar.date(byAdding: .day, value: -ago, to: now) ?? now
    }

    private func plan(
        lastActivity: [JackSectionKind: Date?] = [:],
        pinned: Set<JackSectionKind> = [],
        ageInMonths: Double = 1
    ) -> JackKidsSectionPlan {
        var activity: [JackSectionKind: Date?] = [:]
        for kind in JackSectionKind.allCases {
            activity[kind] = lastActivity[kind] ?? nil
        }
        return JackKidsSectionPlanner.plan(
            lastActivity: activity,
            pinned: pinned,
            ageInMonths: ageInMonths,
            now: now,
            calendar: calendar
        )
    }

    func testPinnedSectionLeadsRegardlessOfActivity() {
        let result = plan(lastActivity: [.memories: days(ago: 1)], pinned: [.sleep])
        XCTAssertEqual(result.top.first, .sleep)
    }

    func testRecentSectionsSortMostRecentFirst() {
        let result = plan(lastActivity: [
            .growth: days(ago: 5),
            .solids: days(ago: 1),
            .teeth: days(ago: 3)
        ])
        let recentOrder = result.top.filter { [.growth, .solids, .teeth].contains($0) }
        XCTAssertEqual(recentOrder, [.solids, .teeth, .growth])
    }

    func testNeverLoggedNonAgeRelevantSectionGoesToMore() {
        let result = plan(lastActivity: [:], ageInMonths: 1)
        XCTAssertTrue(result.more.contains(.vaccines))
        XCTAssertFalse(result.top.contains(.vaccines))
    }

    func testStaleSectionWithoutRecentActivityGoesToMore() {
        let result = plan(lastActivity: [.vaccines: days(ago: 20)], ageInMonths: 1)
        XCTAssertTrue(result.more.contains(.vaccines))
    }

    func testAgeRelevantSectionStaysVisibleEvenWhenStale() {
        let result = plan(lastActivity: [.solids: days(ago: 20)], ageInMonths: 5)
        XCTAssertTrue(result.top.contains(.solids))
        XCTAssertFalse(result.more.contains(.solids))
    }

    func testAgeIrrelevantSectionCollapsesBelowFourMonths() {
        let result = plan(lastActivity: [.solids: days(ago: 20)], ageInMonths: 2)
        XCTAssertTrue(result.more.contains(.solids))
    }

    func testSectionLoggedWithinStaleWindowStaysInTopDefaultOrder() {
        let result = plan(lastActivity: [.vaccines: days(ago: 10)], ageInMonths: 1)
        XCTAssertTrue(result.top.contains(.vaccines))
        XCTAssertFalse(result.more.contains(.vaccines))
    }

    func testEveryKindAppearsExactlyOnceAcrossTopAndMore() {
        let result = plan(lastActivity: [.growth: days(ago: 1)], pinned: [.memories], ageInMonths: 5)
        let all = result.top + result.more
        XCTAssertEqual(Set(all), Set(JackSectionKind.allCases))
        XCTAssertEqual(all.count, JackSectionKind.allCases.count)
    }
}
