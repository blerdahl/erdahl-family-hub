import XCTest
@testable import ErdahlFamilyHub

final class HomeGreetingTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }()

    // MARK: - Salutation

    func testSalutationByHour() {
        XCTAssertEqual(HomeGreeting.salutation(at: date(hour: 0), calendar: calendar), "Good morning")
        XCTAssertEqual(HomeGreeting.salutation(at: date(hour: 11, minute: 59), calendar: calendar), "Good morning")
        XCTAssertEqual(HomeGreeting.salutation(at: date(hour: 12), calendar: calendar), "Good afternoon")
        XCTAssertEqual(HomeGreeting.salutation(at: date(hour: 16, minute: 59), calendar: calendar), "Good afternoon")
        XCTAssertEqual(HomeGreeting.salutation(at: date(hour: 17), calendar: calendar), "Good evening")
        XCTAssertEqual(HomeGreeting.salutation(at: date(hour: 23, minute: 59), calendar: calendar), "Good evening")
    }

    func testPeriodByHour() {
        XCTAssertEqual(HomeGreetingPeriod.at(date(hour: 0), calendar: calendar), .morning)
        XCTAssertEqual(HomeGreetingPeriod.at(date(hour: 11, minute: 59), calendar: calendar), .morning)
        XCTAssertEqual(HomeGreetingPeriod.at(date(hour: 12), calendar: calendar), .afternoon)
        XCTAssertEqual(HomeGreetingPeriod.at(date(hour: 16, minute: 59), calendar: calendar), .afternoon)
        XCTAssertEqual(HomeGreetingPeriod.at(date(hour: 17), calendar: calendar), .evening)
        XCTAssertEqual(HomeGreetingPeriod.at(date(hour: 23, minute: 59), calendar: calendar), .evening)
    }

    func testPeriodAccentAndSymbolStayOnBrand() {
        XCTAssertEqual(HomeGreetingPeriod.morning.symbolName, "sunrise.fill")
        XCTAssertEqual(HomeGreetingPeriod.morning.accentName, "ochre")
        XCTAssertEqual(HomeGreetingPeriod.afternoon.symbolName, "sun.max.fill")
        XCTAssertEqual(HomeGreetingPeriod.afternoon.accentName, "sage")
        XCTAssertEqual(HomeGreetingPeriod.evening.symbolName, "moon.stars.fill")
        XCTAssertEqual(HomeGreetingPeriod.evening.accentName, "plum")
    }

    func testMakeCarriesThePeriod() {
        let greeting = HomeGreeting.make(displayName: "Ben", at: date(hour: 8), calendar: calendar)
        XCTAssertEqual(greeting.period, .morning)
        XCTAssertEqual(greeting.salutation, "Good morning")
        XCTAssertEqual(greeting.period.symbolName, "sunrise.fill")
    }

    // MARK: - First name

    func testFirstNameShortAndLong() {
        XCTAssertEqual(HomeGreeting.firstName(from: "Ben"), "Ben")
        XCTAssertEqual(HomeGreeting.firstName(from: "Christopher"), "Christopher")
        XCTAssertEqual(HomeGreeting.firstName(from: "Maximiliano"), "Maximiliano")
        XCTAssertEqual(HomeGreeting.firstName(from: "Anastasia-Josephine"), "Anastasia-Josephine")
        XCTAssertEqual(HomeGreeting.firstName(from: "Maximiliano-Alejandro"), "Maximiliano-Alejandro")
    }

    func testFirstNameStripsFamilyName() {
        XCTAssertEqual(HomeGreeting.firstName(from: "Christopher Wren"), "Christopher")
        XCTAssertEqual(HomeGreeting.firstName(from: "Maximiliano-Alejandro Lopez"), "Maximiliano-Alejandro")
        XCTAssertEqual(HomeGreeting.firstName(from: "Anastasia-Josephine Hart"), "Anastasia-Josephine")
        XCTAssertEqual(HomeGreeting.firstName(from: "  Ben   "), "Ben")
    }

    func testFirstNameEmptyOrUnknownIsNil() {
        XCTAssertNil(HomeGreeting.firstName(from: nil))
        XCTAssertNil(HomeGreeting.firstName(from: ""))
        XCTAssertNil(HomeGreeting.firstName(from: "   "))
        XCTAssertNil(HomeGreeting.firstName(from: "Someone"))
        XCTAssertNil(HomeGreeting.firstName(from: "someone"))
    }

    func testSpokenPhrase() {
        let afternoon = date(hour: 14)
        XCTAssertEqual(
            HomeGreeting.make(displayName: "Ben", at: afternoon, calendar: calendar).spoken,
            "Good afternoon, Ben"
        )
        XCTAssertEqual(
            HomeGreeting.make(displayName: "Maximiliano-Alejandro Lopez", at: afternoon, calendar: calendar).spoken,
            "Good afternoon, Maximiliano-Alejandro"
        )
        XCTAssertEqual(
            HomeGreeting.make(displayName: "", at: afternoon, calendar: calendar).spoken,
            "Good afternoon"
        )
        XCTAssertEqual(
            HomeGreeting.make(displayName: nil, at: afternoon, calendar: calendar).spoken,
            "Good afternoon"
        )
    }

    // MARK: - Layout at default and accessibility sizes

    func testLayoutMatrixForRepresentativeNames() {
        let names: [String?] = ["Ben", "Maximiliano", "Anastasia-Josephine", "Maximiliano-Alejandro", "", nil]
        let afternoon = date(hour: 14)

        for name in names {
            let greeting = HomeGreeting.make(displayName: name, at: afternoon, calendar: calendar)
            let hasName = !(name ?? "").isEmpty
            XCTAssertEqual(greeting.showsNameLine, hasName, "name \(String(describing: name))")
            XCTAssertEqual(greeting.firstName, hasName ? name : nil)

            for accessibility in [false, true] {
                let layout = HomeGreetingLayout.make(greeting: greeting, accessibilitySize: accessibility)
                XCTAssertEqual(layout.stacksWeather, accessibility, "accessibility \(accessibility) for \(String(describing: name))")
                XCTAssertEqual(layout.showsNameLine, hasName)
                XCTAssertEqual(layout.salutationIsLarge, !hasName, "empty name stays large; a name uses the smaller salutation")
                XCTAssertEqual(layout.nameLineLimit, 1)
                XCTAssertEqual(layout.nameMinimumScaleFactor, 0.7)
            }
        }
    }

    func testNameMetricsMatchWhatTheHeaderUses() {
        XCTAssertEqual(HomeGreetingLayout.nameLineLimit, 1)
        XCTAssertEqual(HomeGreetingLayout.nameMinimumScaleFactor, 0.7)
        XCTAssertEqual(HomeGreetingLayout.narrowWidthThreshold, 320)
        XCTAssertFalse(HomeGreetingLayout.stacksWeather(accessibilitySize: false))
        XCTAssertTrue(HomeGreetingLayout.stacksWeather(accessibilitySize: true))
    }

    /// Side-by-side on regular iPhone widths at standard type sizes;
    /// stacked only at 320pt (narrow split) or accessibility type.
    func testStacksWeatherAtStandardAndAccessibilityWidths() {
        let iphoneWidths: [Double] = [375, 393, 430]
        for width in iphoneWidths {
            XCTAssertFalse(
                HomeGreetingLayout.stacksWeather(accessibilitySize: false, availableWidth: width),
                "Standard type at \(Int(width))pt should keep weather beside the greeting"
            )
            XCTAssertTrue(
                HomeGreetingLayout.stacksWeather(accessibilitySize: true, availableWidth: width),
                "Accessibility type at \(Int(width))pt should still stack"
            )
        }

        XCTAssertTrue(
            HomeGreetingLayout.stacksWeather(accessibilitySize: false, availableWidth: 320),
            "A 320pt Split View column should stack so the salutation is not cut off"
        )
        XCTAssertTrue(
            HomeGreetingLayout.stacksWeather(accessibilitySize: false, availableWidth: 280)
        )
        XCTAssertFalse(
            HomeGreetingLayout.stacksWeather(accessibilitySize: false, availableWidth: 321),
            "Just over the narrow threshold stays side-by-side"
        )
        // Compact size class is every iPhone — that alone must not stack.
        XCTAssertFalse(
            HomeGreetingLayout.stacksWeather(accessibilitySize: false, availableWidth: 393)
        )
    }

    // MARK: - Helpers

    private func date(hour: Int, minute: Int = 0) -> Date {
        var components = DateComponents()
        components.year = 2026
        components.month = 12
        components.day = 2
        components.hour = hour
        components.minute = minute
        return calendar.date(from: components)!
    }

    // MARK: - CP-26 round 9 iconography

    func testEventKindsFromTitleKeywords() {
        XCTAssertEqual(HomeIconography.eventKind(for: "Family brunch"), .meal)
        XCTAssertEqual(HomeIconography.eventKind(for: "Dinner prep"), .meal)
        XCTAssertEqual(HomeIconography.eventKind(for: "Park playdate"), .kids)
        XCTAssertEqual(HomeIconography.eventKind(for: "Farmers market"), .errand)
        XCTAssertEqual(HomeIconography.eventKind(for: "Pediatrician checkup"), .appointment)
        XCTAssertEqual(HomeIconography.eventKind(for: "Quarterly planning"), .other)
        XCTAssertNil(HomeIconography.EventKind.other.symbol)
    }

    func testGrocerySymbolsFallBackToCart() {
        XCTAssertEqual(HomeIconography.grocerySymbol(for: "Bananas"), "leaf")
        XCTAssertEqual(HomeIconography.grocerySymbol(for: "Salmon fillets"), "fish")
        XCTAssertEqual(HomeIconography.grocerySymbol(for: "Baby carrots"), "carrot")
        XCTAssertEqual(HomeIconography.grocerySymbol(for: "Whole milk"), "waterbottle")
        XCTAssertEqual(HomeIconography.grocerySymbol(for: "Batteries"), "cart")
    }
}
