import Foundation

enum SolidFoodReaction: String, Codable, CaseIterable, Identifiable, Equatable, Sendable {
    case loved
    case ok
    case disliked
    case reaction

    var id: String { rawValue }

    var title: String {
        switch self {
        case .loved: "Loved it"
        case .ok: "Ok with it"
        case .disliked: "Disliked it"
        case .reaction: "Had a reaction"
        }
    }

    var symbolName: String {
        switch self {
        case .loved: "heart.fill"
        case .ok: "hand.thumbsup.fill"
        case .disliked: "hand.thumbsdown.fill"
        case .reaction: "exclamationmark.triangle.fill"
        }
    }
}

/// One food Jack has tried: when, and how it went. Synced through
/// `FamilySyncStore`, one record per food, so either phone can log a food
/// and both end up with the same list.
struct SolidFoodEntry: Codable, Equatable, Identifiable, Sendable {
    var id: String
    /// Which kid tried this food. Optional only so a food logged before
    /// multi-kid support existed still decodes; `JackSolidsStore` migrates
    /// those to the family's first kid on load.
    var kidID: String?
    var name: String
    var firstTriedDate: Date
    var reaction: SolidFoodReaction
    var note: String

    static func create(kidID: String?, name: String = "", date: Date = Date()) -> SolidFoodEntry {
        SolidFoodEntry(id: UUID().uuidString, kidID: kidID, name: name, firstTriedDate: date, reaction: .ok, note: "")
    }
}

/// The foods most often called out for early, deliberate introduction in
/// general pediatric guidance. General guidance only, not medical advice —
/// talk to Jack's pediatrician before introducing allergens.
enum CommonAllergen: String, CaseIterable, Identifiable, Equatable, Sendable {
    case peanut
    case egg
    case dairy
    case treeNuts
    case wheat
    case soy
    case fish
    case shellfish
    case sesame

    var id: String { rawValue }

    var title: String {
        switch self {
        case .peanut: "Peanut"
        case .egg: "Egg"
        case .dairy: "Dairy"
        case .treeNuts: "Tree nuts"
        case .wheat: "Wheat"
        case .soy: "Soy"
        case .fish: "Fish"
        case .shellfish: "Shellfish"
        case .sesame: "Sesame"
        }
    }

    /// Matched case-insensitively against logged food names, so a food like
    /// "peanut butter" marks peanut as tried without a separate toggle that
    /// would need to be kept in sync with the food log by hand.
    fileprivate var keywords: [String] {
        switch self {
        case .peanut: ["peanut"]
        case .egg: ["egg"]
        case .dairy: ["dairy", "milk", "cheese", "yogurt", "yoghurt"]
        case .treeNuts: ["almond", "cashew", "walnut", "pecan", "pistachio", "hazelnut", "tree nut"]
        case .wheat: ["wheat", "bread", "pasta", "cracker"]
        case .soy: ["soy", "tofu", "edamame"]
        case .fish: ["fish", "salmon", "tuna", "cod"]
        case .shellfish: ["shrimp", "crab", "lobster", "shellfish"]
        case .sesame: ["sesame", "tahini"]
        }
    }
}

struct AllergenStatus: Identifiable, Equatable, Sendable {
    var allergen: CommonAllergen
    var isTried: Bool
    var firstTriedDate: Date?

    var id: String { allergen.id }
}

enum AllergenTracker {
    /// Food names that mention a keyword only as part of a non-allergen
    /// alternative name or feeding term, not an actual allergen food —
    /// masked out of the name before keyword matching so, for example,
    /// "oat milk" doesn't mark dairy and "almond milk" doesn't mark dairy
    /// or tree nuts. Whole-word matching alone (below) already keeps
    /// "eggplant", "crabapple", and "Goldfish" from false-positiving on
    /// egg/shellfish/fish, since those keywords aren't separate words there.
    private static let excludedPhrases = [
        "breast milk", "oat milk", "almond milk", "soy milk", "coconut milk"
    ]

    /// Tried/not-tried status for each common allergen, inferred from
    /// whether any logged food's name matches it as a whole word.
    static func statuses(foods: [SolidFoodEntry]) -> [AllergenStatus] {
        CommonAllergen.allCases.map { allergen in
            let matches = foods
                .filter { food in
                    let name = maskedName(food.name)
                    return allergen.keywords.contains { containsWholeWord($0, in: name) }
                }
                .sorted { $0.firstTriedDate < $1.firstTriedDate }
            return AllergenStatus(
                allergen: allergen,
                isTried: !matches.isEmpty,
                firstTriedDate: matches.first?.firstTriedDate
            )
        }
    }

    private static func maskedName(_ name: String) -> String {
        var result = name
        for phrase in excludedPhrases {
            result = result.replacingOccurrences(of: phrase, with: "", options: [.caseInsensitive, .diacriticInsensitive])
        }
        return result
    }

    /// `s?` before the closing boundary so a simple plural ("eggs", "crabs")
    /// still counts as the same whole word, without opening the door to a
    /// compound word like "eggplant" or "crabapple" — those fail because
    /// nothing follows the keyword there except more letters, not "s" then
    /// a boundary.
    private static func containsWholeWord(_ keyword: String, in name: String) -> Bool {
        let pattern = "\\b\(NSRegularExpression.escapedPattern(for: keyword))s?\\b"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return false }
        let range = NSRange(name.startIndex..<name.endIndex, in: name)
        return regex.firstMatch(in: name, options: [], range: range) != nil
    }
}

/// Babies are typically ready to start solids around 6 months old; the
/// "Starting solids" card stays collapsed until then unless opened by hand.
enum SolidsReadiness {
    static let readyAgeMonths: Double = 6

    static func isTypicallyReady(ageInMonths: Double) -> Bool {
        ageInMonths >= readyAgeMonths
    }
}
