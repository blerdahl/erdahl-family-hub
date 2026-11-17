import Foundation

/// Store sections for the Groceries list. Display order matches a typical
/// walk through the store. The classifier uses a different priority so
/// “frozen broccoli” stays in Frozen and “chicken broth” stays in Pantry.
enum GroceryAisle: String, CaseIterable, Identifiable, Equatable, Hashable {
    case produce = "Produce"
    case meat = "Meat & Seafood"
    case dairy = "Dairy & Eggs"
    case bakery = "Bakery"
    case pantry = "Pantry"
    case frozen = "Frozen"
    case beverages = "Beverages"
    case household = "Household"
    case baby = "Baby"
    case other = "Other"

    var id: String { rawValue }
    var title: String { rawValue }

    var symbolName: String {
        switch self {
        case .produce:
            return "leaf.fill"
        case .meat:
            return "fish.fill"
        case .dairy:
            return "cup.and.saucer.fill"
        case .bakery:
            return "birthday.cake.fill"
        case .pantry:
            return "archivebox.fill"
        case .frozen:
            return "snowflake"
        case .beverages:
            return "mug.fill"
        case .household:
            return "sparkles"
        case .baby:
            return "figure.and.child.holdinghands"
        case .other:
            return "square.grid.2x2"
        }
    }
}

/// Keyword guess for a grocery title. Recipe lines keep their quantities;
/// matching is on words, so “eggplant” is produce and “eggs” are dairy.
enum AisleClassifier {
    static func classify(_ title: String) -> GroceryAisle {
        let text = folded(title)
        let tokens = words(in: text)
        for rule in rules {
            for term in rule.terms {
                if matches(term, text: text, words: tokens) {
                    return rule.aisle
                }
            }
        }
        return .other
    }

    private struct Rule {
        var aisle: GroceryAisle
        var terms: [String]
    }

    /// First match wins. More specific phrases come before broader words.
    private static let rules: [Rule] = [
        Rule(aisle: .frozen, terms: [
            "ice cream", "popsicle", "popsicles", "sorbet", "gelato", "frozen"
        ]),
        Rule(aisle: .baby, terms: [
            "diaper", "wipes", "formula", "baby food", "pacifier", "ointment",
            "rash cream", "baby wash", "sippy"
        ]),
        Rule(aisle: .household, terms: [
            "paper towel", "paper towels", "toilet paper", "detergent", "dish soap",
            "hand soap", "soap", "trash bag", "trash bags", "sponge", "foil",
            "battery", "shampoo", "toothpaste", "conditioner", "lotion", "cleaner",
            "bleach", "napkin", "tissue", "laundry", "dishwasher"
        ]),
        Rule(aisle: .pantry, terms: [
            "chicken broth", "beef broth", "vegetable broth", "chicken stock",
            "beef stock", "bone broth", "coconut milk", "peanut butter", "almond butter",
            "black pepper", "peppercorn", "olive oil", "vegetable oil", "canola oil",
            "sesame oil", "cooking spray", "tomato sauce", "pasta sauce", "applesauce",
            "soy sauce", "hot sauce", "fish sauce", "egg noodle", "egg noodles",
            "potato chip", "potato chips", "tortilla chip", "chip", "cracker"
        ]),
        Rule(aisle: .beverages, terms: [
            "juice", "coffee", "soda", "tea", "water", "kombucha", "lemonade",
            "seltzer", "sparkling", "cola", "beer", "wine"
        ]),
        Rule(aisle: .bakery, terms: [
            "bread", "bagel", "tortilla", "bun", "muffin", "croissant", "roll",
            "pita", "baguette", "naan", "donut", "doughnut", "pastry", "sourdough",
            "brioche", "focaccia"
        ]),
        Rule(aisle: .dairy, terms: [
            "milk", "cheese", "yogurt", "yoghurt", "egg", "butter", "cream",
            "cheddar", "mozzarella", "parmesan", "feta", "ricotta", "gouda",
            "cottage cheese", "sour cream", "half and half", "creamer", "kefir"
        ]),
        Rule(aisle: .meat, terms: [
            "chicken", "beef", "pork", "steak", "fish", "salmon", "shrimp", "turkey",
            "bacon", "sausage", "meatball", "seafood", "cod", "tilapia", "ham",
            "lamb", "tuna", "crab", "lobster", "scallop", "bratwurst", "chorizo",
            "salami", "pepperoni", "meat", "roast", "ribs", "wing", "thigh",
            "drumstick", "hamburger", "burger", "hot dog"
        ]),
        Rule(aisle: .produce, terms: [
            "apple", "banana", "lettuce", "onion", "tomato", "spinach", "broccoli",
            "carrot", "potato", "garlic", "lemon", "lime", "avocado", "berry",
            "berries", "grape", "pepper", "cucumber", "celery", "kale", "mushroom",
            "cilantro", "basil", "parsley", "zucchini", "squash", "corn", "salad",
            "orange", "peach", "pear", "mango", "pineapple", "watermelon", "melon",
            "strawberry", "blueberry", "raspberry", "cabbage", "cauliflower",
            "asparagus", "green bean", "snap pea", "herb", "ginger", "scallion",
            "leek", "radish", "beet", "sweet potato", "yam", "plantain", "eggplant",
            "arugula", "romaine", "fruit", "vegetable", "veggie", "produce",
            "cherry", "plum", "kiwi", "grapefruit", "clementine", "jalapeno", "jalapeño"
        ]),
        Rule(aisle: .pantry, terms: [
            "pasta", "rice", "flour", "sugar", "sauce", "bean", "cereal", "oat",
            "oatmeal", "soup", "spice", "salt", "vinegar", "honey", "peanut",
            "almond", "walnut", "cashew", "noodle", "granola", "syrup", "jam",
            "jelly", "ketchup", "mustard", "mayo", "mayonnaise", "salsa", "taco",
            "quinoa", "lentil", "breadcrumb", "panko", "cornstarch", "yeast",
            "cocoa", "chocolate", "vanilla", "cinnamon", "paprika", "cumin",
            "oregano", "seasoning", "popcorn", "pretzel", "macaroni", "spaghetti",
            "penne", "ramen", "bouillon"
        ])
    ]

    private static func matches(_ term: String, text: String, words: [String]) -> Bool {
        if term.contains(" ") {
            return text.contains(term)
        }
        for word in words {
            if wordMatches(word, term: term) {
                return true
            }
        }
        return false
    }

    /// “eggs” matches “egg”. “eggplant” does not, because the leftover letters
    /// are more than a simple plural.
    private static func wordMatches(_ word: String, term: String) -> Bool {
        if word == term {
            return true
        }
        guard word.hasPrefix(term) else { return false }
        let extra = word.count - term.count
        return extra > 0 && extra <= 2
    }

    private static func words(in text: String) -> [String] {
        text.split { character in
            !character.isLetter && !character.isNumber
        }.map(String.init)
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}

/// An aisle override is one line in the reminder notes, for example
/// `Aisle: Produce`. It syncs with the shared Groceries list the same way
/// `Assigned: <name>` does. No line means the classifier chooses the section.
enum AisleTag {
    static func aisle(in notes: String) -> GroceryAisle? {
        for line in lines(in: notes) {
            if let aisle = aisle(on: line) {
                return aisle
            }
        }
        return nil
    }

    static func body(in notes: String) -> String {
        joined(lines(in: notes).filter { aisle(on: $0) == nil })
    }

    /// Puts `aisle` on a single `Aisle:` line and leaves every other line,
    /// including `Assigned:`, in place. Passing nil removes the override.
    static func notes(applying aisle: GroceryAisle?, to notes: String) -> String {
        var kept = lines(in: notes).filter { self.aisle(on: $0) == nil }
        kept = trimmed(kept)
        if let aisle {
            kept.append("Aisle: \(aisle.title)")
        }
        return kept.joined(separator: "\n")
    }

    static func aisle(named raw: String) -> GroceryAisle? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        switch name {
        case "produce":
            return .produce
        case "meat & seafood", "meat and seafood", "meat", "seafood":
            return .meat
        case "dairy & eggs", "dairy and eggs", "dairy":
            return .dairy
        case "bakery":
            return .bakery
        case "pantry":
            return .pantry
        case "frozen":
            return .frozen
        case "beverages", "drinks":
            return .beverages
        case "household":
            return .household
        case "baby":
            return .baby
        case "other":
            return .other
        default:
            return nil
        }
    }

    private static func aisle(on line: String) -> GroceryAisle? {
        guard let name = value(after: "aisle:", in: line) else { return nil }
        return aisle(named: name)
    }

    private static func value(after prefix: String, in line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.lowercased().hasPrefix(prefix) else { return nil }
        return trimmed.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
    }

    private static func lines(in notes: String) -> [String] {
        notes
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
    }

    private static func trimmed(_ lines: [String]) -> [String] {
        var kept = lines
        while kept.first?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            kept.removeFirst()
        }
        while kept.last?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            kept.removeLast()
        }
        return kept
    }

    private static func joined(_ lines: [String]) -> String {
        trimmed(lines).joined(separator: "\n")
    }
}

enum GroceryAisleResolver {
    static func aisle(title: String, notes: String) -> GroceryAisle {
        if let override = AisleTag.aisle(in: notes) {
            return override
        }
        return AisleClassifier.classify(title)
    }
}

extension ReminderItem {
    var aisle: GroceryAisle {
        GroceryAisleResolver.aisle(title: displayTitle, notes: notes)
    }

    var aisleIsOverride: Bool {
        AisleTag.aisle(in: notes) != nil
    }
}
