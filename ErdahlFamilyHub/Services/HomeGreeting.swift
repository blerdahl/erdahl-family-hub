import Foundation

/// Morning, afternoon, or evening — drives the salutation, a small SF
/// Symbol, and a HubTheme accent so the Home greeting has a bit of
/// time-of-day warmth.
enum HomeGreetingPeriod: String, Equatable, Sendable, CaseIterable {
    case morning
    case afternoon
    case evening

    var salutation: String {
        switch self {
        case .morning: return "Good morning"
        case .afternoon: return "Good afternoon"
        case .evening: return "Good evening"
        }
    }

    /// Subtle mark next to the salutation. These symbols already appear
    /// elsewhere on Home (Now, Tonight, on-duty).
    var symbolName: String {
        switch self {
        case .morning: return "sunrise.fill"
        case .afternoon: return "sun.max.fill"
        case .evening: return "moon.stars.fill"
        }
    }

    /// `HubColor` token the view uses (ochre at sunrise, sage in the day,
    /// plum at dusk). Kept as a name so tests can check the mapping
    /// without SwiftUI.
    var accentName: String {
        switch self {
        case .morning: return "ochre"
        case .afternoon: return "sage"
        case .evening: return "plum"
        }
    }

    static func at(_ date: Date, calendar: Calendar = .current) -> HomeGreetingPeriod {
        switch calendar.component(.hour, from: date) {
        case 0..<12: return .morning
        case 12..<17: return .afternoon
        default: return .evening
        }
    }
}

/// The Home header's time-of-day greeting and, when we have one, the
/// person's first name — split onto two lines so a long name never wraps
/// the salutation ("Good" / "afternoon, …").
struct HomeGreeting: Equatable, Sendable {
    var salutation: String
    var firstName: String?
    var period: HomeGreetingPeriod

    var showsNameLine: Bool { firstName != nil }

    /// VoiceOver reads this as one phrase: "Good afternoon, Sam" or just
    /// "Good afternoon" when there is no name.
    var spoken: String {
        if let firstName { return "\(salutation), \(firstName)" }
        return salutation
    }

    static func salutation(at date: Date, calendar: Calendar = .current) -> String {
        HomeGreetingPeriod.at(date, calendar: calendar).salutation
    }

    /// First whitespace-separated token of a display name. Hyphenated given
    /// names stay in one piece. Blank values and the "Someone" fallback
    /// (used when a stored person is no longer in the profile) are treated
    /// as no name, so the salutation is shown alone at large size.
    static func firstName(from displayName: String?) -> String? {
        guard let displayName else { return nil }
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.caseInsensitiveCompare("Someone") == .orderedSame { return nil }
        guard let token = trimmed.split(whereSeparator: { $0.isWhitespace }).first else { return nil }
        let name = String(token)
        return name.isEmpty ? nil : name
    }

    static func make(
        displayName: String?,
        at date: Date = Date(),
        calendar: Calendar = .current
    ) -> HomeGreeting {
        let period = HomeGreetingPeriod.at(date, calendar: calendar)
        return HomeGreeting(
            salutation: period.salutation,
            firstName: firstName(from: displayName),
            period: period
        )
    }
}

/// Layout rules the Home header follows, kept here so tests can cover
/// short, long, and empty names at default and accessibility sizes
/// without rendering SwiftUI.
struct HomeGreetingLayout: Equatable, Sendable {
    var showsNameLine: Bool
    var stacksWeather: Bool
    var salutationIsLarge: Bool
    var nameLineLimit: Int
    var nameMinimumScaleFactor: Double

    /// The name shrinks to this fraction of large-title before the tail
    /// is truncated.
    static let nameLineLimit = 1
    static let nameMinimumScaleFactor = 0.7

    /// Weather and the mic sit beside the greeting at standard Dynamic
    /// Type sizes. They drop under it only at accessibility sizes, or in a
    /// very narrow column such as a 320pt iPad Split View / Slide Over —
    /// not on a regular iPhone (compact size class, 375–430pt), where
    /// stacking left a big empty gap beside the greeting.
    static let narrowWidthThreshold: Double = 320

    static func stacksWeather(accessibilitySize: Bool, availableWidth: Double? = nil) -> Bool {
        if accessibilitySize { return true }
        if let availableWidth, availableWidth <= narrowWidthThreshold { return true }
        return false
    }

    static func make(
        greeting: HomeGreeting,
        accessibilitySize: Bool,
        availableWidth: Double? = nil
    ) -> HomeGreetingLayout {
        HomeGreetingLayout(
            showsNameLine: greeting.showsNameLine,
            stacksWeather: stacksWeather(accessibilitySize: accessibilitySize, availableWidth: availableWidth),
            salutationIsLarge: !greeting.showsNameLine,
            nameLineLimit: nameLineLimit,
            nameMinimumScaleFactor: nameMinimumScaleFactor
        )
    }
}

/// CP-26 round 9: quiet monochrome SF Symbols that let Home's icons do the
/// work instead of words. Pure keyword matching on titles already shown.
enum HomeIconography {
    enum EventKind: String, Equatable {
        case meal, kids, appointment, errand, other

        var symbol: String? {
            switch self {
            case .meal: return "fork.knife"
            case .kids: return "figure.and.child.holdinghands"
            case .appointment: return "stethoscope"
            case .errand: return "bag"
            case .other: return nil // drawn as a small calendar dot
            }
        }

        var spokenName: String {
            switch self {
            case .meal: return "Meal"
            case .kids: return "Kids"
            case .appointment: return "Appointment"
            case .errand: return "Errand"
            case .other: return "Event"
            }
        }
    }

    private static let appointmentWords = ["doctor", "dentist", "appt", "appointment", "checkup", "check-up", "pediatric", "vet", "haircut", "clinic", "therapy", "meeting", "call"]
    private static let mealWords = ["breakfast", "brunch", "lunch", "dinner", "supper", "meal", "prep", "cook", "restaurant", "pizza", "coffee", "bbq"]
    private static let kidsWords = ["playdate", "park", "school", "daycare", "swim", "practice", "class", "lesson", "soccer", "story", "library", "zoo", "nap", "kids", "baby"]
    private static let errandWords = ["market", "store", "pickup", "pick up", "grocer", "shop", "errand", "return", "post office", "pharmacy", "target", "costco", "drop off", "drop-off"]

    static func eventKind(for title: String) -> EventKind {
        let t = title.lowercased()
        func has(_ words: [String]) -> Bool { words.contains { t.contains($0) } }
        if has(appointmentWords) { return .appointment }
        if has(mealWords) { return .meal }
        if has(kidsWords) { return .kids }
        if has(errandWords) { return .errand }
        return .other
    }

    private static let grocerySymbols: [(words: [String], symbol: String)] = [
        (["carrot", "potato", "onion", "pepper", "broccoli", "veg", "tomato", "cucumber", "celery", "squash"], "carrot"),
        (["fish", "salmon", "tuna", "shrimp", "cod"], "fish"),
        (["spinach", "lettuce", "kale", "herb", "basil", "cilantro", "avocado", "apple", "banana", "berr", "fruit", "lemon", "lime", "orange", "grape", "salad"], "leaf"),
        (["chicken", "beef", "pork", "turkey", "steak", "pasta", "rice", "cheese", "sauce"], "fork.knife"),
        (["coffee", "tea"], "cup.and.saucer"),
        (["milk", "juice", "water", "oat", "formula", "yogurt", "cream"], "waterbottle"),
        (["egg", "bacon", "butter"], "frying.pan"),
        (["bread", "bagel", "tortilla", "cake", "muffin", "flour", "cookie"], "birthday.cake"),
        (["dog", "cat", "pet", "treat", "kibble"], "pawprint"),
        (["soap", "detergent", "towel", "tissue", "wipes", "diaper", "sponge", "clean", "toilet"], "bubbles.and.sparkles")
    ]

    static func grocerySymbol(for title: String) -> String {
        let t = title.lowercased()
        for entry in grocerySymbols where entry.words.contains(where: { t.contains($0) }) {
            return entry.symbol
        }
        return "cart"
    }
}
