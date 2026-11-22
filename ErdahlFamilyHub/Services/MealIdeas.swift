import Foundation

#if canImport(FoundationModels)
import FoundationModels
#endif

/// One suggested meal: pantry ingredients it draws on and the few it still needs.
struct MealIdea: Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var usedIngredients: [String]
    var missingIngredients: [String]
}

/// Pantry items ordered soonest-to-expire first, so meal suggestions favor
/// using up what is about to go bad. No due date sorts last.
enum PantryUseByPriority {
    static func ranked(_ items: [ReminderItem]) -> [ReminderItem] {
        items
            .filter { !$0.isCompleted }
            .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
    }
}

private struct BuiltInRecipe {
    var name: String
    var ingredients: [String]
}

/// A small, fixed recipe list used when the on-device model is unavailable.
/// Matching is by ingredient-name overlap with the pantry, the same
/// `PantryName.matchKey` used elsewhere to compare grocery and pantry lines.
private enum MealIdeaBook {
    static let recipes: [BuiltInRecipe] = [
        BuiltInRecipe(name: "Scrambled eggs & toast", ingredients: ["eggs", "butter", "bread", "milk"]),
        BuiltInRecipe(name: "Pasta with tomato sauce", ingredients: ["pasta", "tomatoes", "garlic", "onion", "olive oil"]),
        BuiltInRecipe(name: "Fried rice", ingredients: ["rice", "eggs", "soy sauce", "onion", "carrots", "peas"]),
        BuiltInRecipe(name: "Grilled cheese & soup", ingredients: ["bread", "cheese", "butter", "soup"]),
        BuiltInRecipe(name: "Chicken & rice bowl", ingredients: ["chicken", "rice", "soy sauce", "broccoli"]),
        BuiltInRecipe(name: "Quesadillas", ingredients: ["tortillas", "cheese", "beans", "salsa"]),
        BuiltInRecipe(name: "Baked potatoes", ingredients: ["potatoes", "butter", "cheese", "sour cream"]),
        BuiltInRecipe(name: "Omelet", ingredients: ["eggs", "cheese", "onion", "bell pepper", "milk"]),
        BuiltInRecipe(name: "Tuna salad sandwich", ingredients: ["tuna", "mayonnaise", "bread", "celery"]),
        BuiltInRecipe(name: "Vegetable stir-fry", ingredients: ["rice", "broccoli", "carrots", "soy sauce", "garlic"]),
        BuiltInRecipe(name: "Bean & cheese burritos", ingredients: ["tortillas", "beans", "cheese", "rice", "salsa"]),
        BuiltInRecipe(name: "Pancakes", ingredients: ["flour", "eggs", "milk", "butter", "syrup"]),
        BuiltInRecipe(name: "Chicken soup", ingredients: ["chicken", "carrots", "celery", "onion", "broth"]),
        BuiltInRecipe(name: "Spaghetti & meatballs", ingredients: ["pasta", "ground beef", "tomatoes", "garlic", "onion"]),
        BuiltInRecipe(name: "Yogurt & granola bowl", ingredients: ["yogurt", "granola", "honey", "bananas"]),
        BuiltInRecipe(name: "Peanut butter sandwich", ingredients: ["bread", "peanut butter", "jelly"]),
        BuiltInRecipe(name: "Chili", ingredients: ["ground beef", "beans", "tomatoes", "onion", "garlic"]),
        BuiltInRecipe(name: "Caprese salad", ingredients: ["tomatoes", "mozzarella", "basil", "olive oil"])
    ]

    /// Highest-weighted matches first. A recipe only qualifies when at least
    /// one of its ingredients is actually in the pantry.
    static func suggest(rankedPantryItems: [ReminderItem], limit: Int) -> [MealIdea] {
        var weight: [String: Int] = [:]
        var displayName: [String: String] = [:]
        for (index, item) in rankedPantryItems.enumerated() {
            let key = PantryName.matchKey(item.displayTitle)
            guard !key.isEmpty, weight[key] == nil else { continue }
            weight[key] = max(1, rankedPantryItems.count - index)
            displayName[key] = item.displayTitle
        }
        guard !weight.isEmpty else { return [] }

        let scored = recipes.compactMap { recipe -> (idea: MealIdea, score: Int)? in
            var score = 0
            var used: [String] = []
            var missing: [String] = []
            for ingredient in recipe.ingredients {
                let key = PantryName.matchKey(ingredient)
                if let itemWeight = weight[key] {
                    score += itemWeight
                    used.append(displayName[key] ?? ingredient)
                } else {
                    missing.append(ingredient.localizedCapitalized)
                }
            }
            guard score > 0 else { return nil }
            let idea = MealIdea(name: recipe.name, usedIngredients: used, missingIngredients: missing)
            return (idea, score)
        }
        .sorted { $0.score > $1.score }

        return scored.prefix(limit).map(\.idea)
    }
}

/// Where a batch of suggestions came from, shown as a small caption so the
/// family knows whether these are model-generated or the built-in list.
enum MealIdeaSource: Equatable, Sendable {
    case onDeviceModel
    case builtIn
}

/// Builds the "Meal ideas" suggestions for the Pantry tab: Apple's on-device
/// model when it's ready, otherwise the built-in recipe list. Nothing here
/// uses the network.
@MainActor
enum MealIdeaSuggestions {
    static let suggestionCount = 5

    static func make(pantryItems: [ReminderItem], limit: Int = suggestionCount) async -> (ideas: [MealIdea], source: MealIdeaSource) {
        let ranked = PantryUseByPriority.ranked(pantryItems)
        guard !ranked.isEmpty else { return ([], .builtIn) }

        if let generated = await suggestWithTimeout(rankedPantryItems: ranked, limit: limit) {
            return (generated, .onDeviceModel)
        }
        return (MealIdeaBook.suggest(rankedPantryItems: ranked, limit: limit), .builtIn)
    }

    /// Same guard as `PantryRestockSuggestions`: a hang in the on-device
    /// model can't leave "Meal ideas" spinning forever — after this long
    /// the built-in recipe list shows instead.
    static let modelTimeoutSeconds: UInt64 = 8

    private static func suggestWithTimeout(rankedPantryItems: [ReminderItem], limit: Int) async -> [MealIdea]? {
        await withCheckedContinuation { (continuation: CheckedContinuation<[MealIdea]?, Never>) in
            let resumer = MealIdeaTimeoutResumer(continuation: continuation)
            let modelTask = Task {
                let result = await MealIdeaModel.suggest(rankedPantryItems: rankedPantryItems, limit: limit)
                resumer.resume(with: result)
            }
            Task {
                try? await Task.sleep(nanoseconds: modelTimeoutSeconds * 1_000_000_000)
                modelTask.cancel()
                resumer.resume(with: nil)
            }
        }
    }
}

/// Resumes a `suggestWithTimeout` continuation exactly once, whichever of
/// the model call and the timer finishes first.
private final class MealIdeaTimeoutResumer: @unchecked Sendable {
    private let lock = NSLock()
    private var didResume = false
    private let continuation: CheckedContinuation<[MealIdea]?, Never>

    init(continuation: CheckedContinuation<[MealIdea]?, Never>) {
        self.continuation = continuation
    }

    func resume(with value: [MealIdea]?) {
        lock.lock()
        defer { lock.unlock() }
        guard !didResume else { return }
        didResume = true
        continuation.resume(returning: value)
    }
}

/// Wraps Apple's FoundationModels framework. Returns nil whenever the model
/// isn't usable so the caller falls back to the built-in recipe list.
@MainActor
enum MealIdeaModel {
    static func suggest(rankedPantryItems: [ReminderItem], limit: Int) async -> [MealIdea]? {
        #if canImport(FoundationModels)
        guard #available(iOS 26, *) else { return nil }
        return await MealIdeaModelSession.suggest(rankedPantryItems: rankedPantryItems, limit: limit)
        #else
        return nil
        #endif
    }
}

#if canImport(FoundationModels)
@available(iOS 26, *)
@Generable
struct GeneratedMealIdea: Equatable, Sendable {
    @Guide(description: "A short, appetizing meal name, 2 to 6 words")
    var name: String
    @Guide(description: "Only ingredients from the provided pantry list that this meal uses")
    var usedIngredients: [String]
    @Guide(description: "A handful of other ingredients this meal typically needs that are not already in the pantry")
    var missingIngredients: [String]
}

@available(iOS 26, *)
@Generable
struct GeneratedMealIdeaList: Equatable, Sendable {
    var meals: [GeneratedMealIdea]
}

@available(iOS 26, *)
@MainActor
enum MealIdeaModelSession {
    static func suggest(rankedPantryItems: [ReminderItem], limit: Int) async -> [MealIdea]? {
        guard SystemLanguageModel.default.availability == .available else { return nil }
        let names = rankedPantryItems.prefix(40).map(\.displayTitle)
        guard !names.isEmpty else { return nil }
        let session = LanguageModelSession(instructions: """
            Suggest \(limit) quick, simple meals a family could cook using the pantry items listed in the prompt.
            The pantry items are ordered soonest-to-expire first; prefer meals that use the earlier items.
            In usedIngredients, list only names taken from the pantry list.
            Keep missingIngredients short, a few items at most.
            """)
        do {
            let response = try await session.respond(
                to: "Pantry items, soonest to use first: \(names.joined(separator: ", "))",
                generating: GeneratedMealIdeaList.self
            )
            let meals = response.content.meals.prefix(limit).map { generated in
                MealIdea(
                    name: generated.name,
                    usedIngredients: generated.usedIngredients,
                    missingIngredients: generated.missingIngredients
                )
            }
            return meals.isEmpty ? nil : Array(meals)
        } catch {
            return nil
        }
    }
}
#endif
