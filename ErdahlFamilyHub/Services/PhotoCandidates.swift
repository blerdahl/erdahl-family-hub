import Foundation

enum PhotoCandidateSource: Int, Equatable, Comparable {
    case label = 0
    case ocr = 1
    case model = 2
    case relay = 3
    case barcode = 4

    static func < (lhs: PhotoCandidateSource, rhs: PhotoCandidateSource) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

struct PhotoCandidate: Equatable {
    var name: String
    var source: PhotoCandidateSource
    var confidence: Double
}

/// Combines barcode names, package text, and coarse food labels into one list.
/// A barcode name wins over cleaned text, which wins over a food label.
enum PhotoCandidates {
    /// Food labels below this confidence are dropped. The on-device classifier
    /// is only a fallback now that the photo relay does the real recognition,
    /// so this stays high enough to cut the "a bunch of things" guesses.
    static let minimumLabelConfidence: Double = 0.5

    /// Cap on OCR-derived names used only when the on-device language model
    /// (Apple Intelligence) isn't available to clean the package text.
    static let maxOCRFallbackNames = 12

    static func assemble(
        barcodeNames: [String],
        modelNames: [String]?,
        ocrLines: [String],
        labels: [(identifier: String, confidence: Float)]
    ) -> [PhotoCandidate] {
        var items: [PhotoCandidate] = []
        for name in barcodeNames {
            items.append(PhotoCandidate(name: name, source: .barcode, confidence: 1))
        }
        if let modelNames {
            for name in modelNames {
                items.append(PhotoCandidate(name: name, source: .model, confidence: 0.9))
            }
        } else {
            for name in namesFromOCR(ocrLines) {
                items.append(PhotoCandidate(name: name, source: .ocr, confidence: 0.5))
            }
        }
        items.append(contentsOf: foodLabels(from: labels))
        return dedupe(items)
    }

    /// When the online relay answered: barcode products plus the relay's food
    /// items only. The on-device text and labels are skipped so the list
    /// doesn't fill up with guesses.
    static func combine(barcodeNames: [String], relay: [PhotoCandidate]) -> [PhotoCandidate] {
        let barcodes = barcodeNames.map { PhotoCandidate(name: $0, source: .barcode, confidence: 1) }
        return dedupe(barcodes + relay)
    }

    static func dedupe(_ items: [PhotoCandidate]) -> [PhotoCandidate] {
        var orderedKeys: [String] = []
        var best: [String: PhotoCandidate] = [:]
        for item in items {
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let key = PantryName.matchKey(name)
            guard !key.isEmpty else { continue }
            let candidate = PhotoCandidate(name: name, source: item.source, confidence: item.confidence)
            if let current = best[key] {
                if prefers(candidate, over: current) {
                    best[key] = candidate
                }
            } else {
                best[key] = candidate
                orderedKeys.append(key)
            }
        }
        return orderedKeys.compactMap { best[$0] }
    }

    static func foodLabels(from labels: [(identifier: String, confidence: Float)]) -> [PhotoCandidate] {
        var items: [PhotoCandidate] = []
        for label in labels {
            let confidence = Double(label.confidence)
            guard confidence >= minimumLabelConfidence else { continue }
            guard let name = FoodLabelMap.friendlyName(for: label.identifier) else { continue }
            items.append(PhotoCandidate(name: name, source: .label, confidence: confidence))
        }
        return items
    }

    /// Package text with the nutrition panel and slogans removed. Used when the
    /// on-device model is not available to clean the lines.
    static func namesFromOCR(_ lines: [String]) -> [String] {
        var names: [String] = []
        var seen = Set<String>()
        for raw in lines {
            guard let name = cleanOCRLine(raw) else { continue }
            let key = PantryName.matchKey(name)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            names.append(name)
            if names.count == maxOCRFallbackNames {
                break
            }
        }
        return names
    }

    static func prefers(_ candidate: PhotoCandidate, over current: PhotoCandidate) -> Bool {
        if candidate.source != current.source {
            return candidate.source > current.source
        }
        return candidate.confidence > current.confidence
    }

    private static func cleanOCRLine(_ raw: String) -> String? {
        var line = raw.replacingOccurrences(of: "\n", with: " ")
        line = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.count >= 3, line.count <= 40 else { return nil }
        let folded = line.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        if noise.contains(where: { folded.contains($0) }) {
            return nil
        }
        let letters = line.filter(\.isLetter).count
        let digits = line.filter(\.isNumber).count
        guard letters >= 3 else { return nil }
        if digits > letters {
            return nil
        }
        return line
    }

    private static let noise: [String] = [
        "nutrition", "ingredients", "serving", "calories", "daily value",
        "keep refrigerated", "best by", "best before", "net wt", "net weight",
        "distributed by", "manufactured", "percent daily", "amount per serving",
        "total fat", "saturated", "trans fat", "cholesterol", "sodium",
        "total carbohydrate", "dietary fiber", "total sugars", "added sugars",
        "protein", "vitamin", "calcium", "iron", "potassium", "barcode",
        "scan me", "see side", "allergen", "contains:", "may contain",
        "www", "%"
    ]
}

/// Identifiers from the on-device image classifier that are food, mapped to a
/// short grocery name. Anything else is ignored, including plates, stores, and cars.
enum FoodLabelMap {
    static func friendlyName(for identifier: String) -> String? {
        let key = identifier
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        guard !key.isEmpty else { return nil }
        return names[key]
    }

    private static let names: [String: String] = [
        "banana": "Banana",
        "orange": "Orange",
        "lemon": "Lemon",
        "pineapple": "Pineapple",
        "pomegranate": "Pomegranate",
        "strawberry": "Strawberry",
        "fig": "Fig",
        "granny smith": "Apple",
        "jackfruit": "Jackfruit",
        "custard apple": "Custard apple",
        "bell pepper": "Bell pepper",
        "broccoli": "Broccoli",
        "cauliflower": "Cauliflower",
        "head cabbage": "Cabbage",
        "cucumber": "Cucumber",
        "zucchini": "Zucchini",
        "artichoke": "Artichoke",
        "mushroom": "Mushroom",
        "cardoon": "Cardoon",
        "corn": "Corn",
        "ear of corn": "Corn",
        "spaghetti squash": "Squash",
        "acorn squash": "Squash",
        "butternut squash": "Squash",
        "mashed potato": "Potato",
        "bagel": "Bagel",
        "pretzel": "Pretzel",
        "dough": "Dough",
        "french fries": "French fries",
        "cheeseburger": "Cheeseburger",
        "hamburger": "Hamburger",
        "hotdog": "Hot dog",
        "hot dog": "Hot dog",
        "pizza": "Pizza",
        "burrito": "Burrito",
        "taco": "Taco",
        "guacamole": "Guacamole",
        "carbonara": "Carbonara",
        "meat loaf": "Meatloaf",
        "potpie": "Pot pie",
        "hot pot": "Hot pot",
        "consomme": "Soup",
        "soup": "Soup",
        "trifle": "Trifle",
        "ice cream": "Ice cream",
        "ice lolly": "Popsicle",
        "chocolate sauce": "Chocolate sauce",
        "chocolate": "Chocolate",
        "espresso": "Espresso",
        "coffee": "Coffee",
        "red wine": "Red wine",
        "wine": "Wine",
        "beer": "Beer",
        "bread": "Bread",
        "cheese": "Cheese",
        "egg": "Eggs",
        "eggs": "Eggs",
        "milk": "Milk",
        "yogurt": "Yogurt",
        "butter": "Butter",
        "chicken": "Chicken",
        "steak": "Steak",
        "salmon": "Salmon",
        "shrimp": "Shrimp",
        "bacon": "Bacon",
        "apple": "Apple",
        "carrot": "Carrot",
        "tomato": "Tomato",
        "lettuce": "Lettuce",
        "salad": "Salad",
        "sandwich": "Sandwich",
        "cookie": "Cookie",
        "cake": "Cake",
        "pie": "Pie",
        "donut": "Donut",
        "doughnut": "Donut",
        "muffin": "Muffin",
        "croissant": "Croissant",
        "waffle": "Waffle",
        "pancake": "Pancake",
        "pasta": "Pasta",
        "spaghetti": "Spaghetti",
        "rice": "Rice",
        "cereal": "Cereal",
        "popcorn": "Popcorn",
        "cracker": "Crackers",
        "crackers": "Crackers",
        "condiment": "Condiment",
        "ketchup": "Ketchup",
        "mustard": "Mustard",
        "mayonnaise": "Mayonnaise",
        "juice": "Juice",
        "orange juice": "Orange juice",
        "soda": "Soda",
        "soft drink": "Soda",
        "soda can": "Soda"
    ]
}
