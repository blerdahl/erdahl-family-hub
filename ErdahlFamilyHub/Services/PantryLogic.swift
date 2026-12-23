import Foundation

/// One open pantry reminder. Quantity and unit are optional. The id is the
/// Reminders identifier, or empty when the row has not been saved yet.
struct PantryStock: Equatable {
    var id: String
    var name: String
    var quantity: Double?
    var unit: String?
    var category: GroceryAisle?
    var isLow: Bool = false
}

/// Where a pantry item’s use-by date stands today. Drives the chip color and
/// the “Use soon” section.
enum UseByStatus: Equatable {
    case expired
    case soon
    case ok

    static func evaluate(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> UseByStatus {
        let today = calendar.startOfDay(for: now)
        let day = calendar.startOfDay(for: date)
        if day < today {
            return .expired
        }
        guard let soonCutoff = calendar.date(byAdding: .day, value: 2, to: today) else {
            return .ok
        }
        return day <= soonCutoff ? .soon : .ok
    }
}

struct PantryUsage: Equatable {
    var name: String
    var quantity: Double?
    var unit: String?
}

struct PantryChangeResult: Equatable {
    var removed: Int
    var updated: Int
    var added: Int

    var message: String {
        if removed == 0 && updated == 0 && added == 0 {
            return "Nothing in the pantry matched."
        }
        var parts: [String] = []
        if removed > 0 {
            parts.append(removed == 1 ? "Removed 1" : "Removed \(removed)")
        }
        if updated > 0 {
            parts.append(updated == 1 ? "Updated 1" : "Updated \(updated)")
        }
        if added > 0 {
            parts.append(added == 1 ? "Added 1" : "Added \(added)")
        }
        return parts.joined(separator: ". ") + "."
    }
}

struct GroceryIntakeLine: Equatable {
    var title: String
    var notes: String
    var inPantry: Bool
    var alreadyOnList: Bool
}

/// Turns “2 cups milk” and “Eggs.” into the same key the grocery list already
/// uses (`IngredientLineParser.matchKey`), after a leading quantity is set aside.
enum PantryName {
    /// Whether `title` matches one of `openTitles` by `matchKey`.
    static func isAlreadyListed(_ title: String, openTitles: [String]) -> Bool {
        let key = matchKey(title)
        guard !key.isEmpty else { return false }
        return openTitles.contains { matchKey($0) == key }
    }

    struct Parsed: Equatable {
        var name: String
        var quantity: Double?
        var unit: String?
    }

    static let unicodeFractions: [Character: Double] = [
        "½": 0.5,
        "⅓": 1.0 / 3.0,
        "⅔": 2.0 / 3.0,
        "¼": 0.25,
        "¾": 0.75,
        "⅛": 0.125,
        "⅜": 0.375,
        "⅝": 0.625,
        "⅞": 0.875
    ]

    static func matchKey(_ raw: String) -> String {
        let name = droppingTrailingCount(parse(raw).name)
        guard !name.isEmpty else { return "" }
        return IngredientLineParser.matchKey(name)
    }

    /// "milk x2", "milk ×2", "milk (2)", "milk (x2)" name the same item as
    /// "milk" for duplicate checks. Only used for matching, never display.
    static func droppingTrailingCount(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let pattern = #"^(.*\S)\s*(?:[x×]\s*\d+|\(\s*[x×]?\s*\d+\s*\))$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return trimmed }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        guard let match = regex.firstMatch(in: trimmed, range: range),
              let r = Range(match.range(at: 1), in: trimmed) else { return trimmed }
        return String(trimmed[r])
    }

    static func parse(_ raw: String) -> Parsed {
        let collapsed = raw
            .replacingOccurrences(of: "\n", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !collapsed.isEmpty else {
            return Parsed(name: "", quantity: nil, unit: nil)
        }
        guard let leading = leadingAmount(in: collapsed) else {
            return Parsed(name: stripPeriod(collapsed), quantity: nil, unit: nil)
        }
        // A number glued to letters or a hyphen is part of the name, not a
        // count: "7up", "7-up". Glued units ("2lb milk") still count.
        if let first = leading.rest.first, first.isLetter || first == "-" {
            let word = String(leading.rest.prefix(while: \.isLetter))
            let isUnit = PantryUnits.canonical(word) != nil
            let isTimes = ["x", "X", "×"].contains(word) && leading.rest.dropFirst(word.count).first?.isWhitespace == true
            if !isUnit && !isTimes {
                return Parsed(name: stripPeriod(collapsed), quantity: nil, unit: nil)
            }
        }
        var afterAmount = leading.rest.trimmingCharacters(in: .whitespaces)
        // "2x milk" / "2 x milk" / "2× milk": the x is a count marker.
        if let marker = afterAmount.first, marker == "x" || marker == "X" || marker == "×" {
            let rest = afterAmount.dropFirst()
            if rest.first?.isWhitespace == true {
                let name = cleanName(String(rest))
                if !name.isEmpty {
                    return Parsed(name: name, quantity: leading.value, unit: nil)
                }
            }
        }
        if let unit = leadingUnit(in: afterAmount) {
            let name = cleanName(unit.rest)
            if !name.isEmpty {
                return Parsed(name: name, quantity: leading.value, unit: unit.unit)
            }
        }
        let name = cleanName(afterAmount)
        if name.isEmpty {
            return Parsed(name: stripPeriod(collapsed), quantity: nil, unit: nil)
        }
        return Parsed(name: name, quantity: leading.value, unit: nil)
    }

    private static func cleanName(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("of ") {
            text = String(text.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return stripPeriod(text)
    }

    private static func stripPeriod(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix(".") {
            text.removeLast()
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    private static func leadingAmount(in text: String) -> (value: Double, rest: String)? {
        if let first = text.first, let fraction = unicodeFractions[first] {
            return (fraction, String(text.dropFirst()))
        }
        guard let (whole, rest) = decimalOrInteger(in: text) else { return nil }
        return mixed(whole: whole, rest: rest)
    }

    /// Reads `2`, `2.5`, or `1/2` from the front. `2%` is not a quantity.
    private static func decimalOrInteger(in text: String) -> (Double, String)? {
        var index = text.startIndex
        guard index < text.endIndex, text[index].isNumber else { return nil }
        let start = index
        while index < text.endIndex, text[index].isNumber {
            index = text.index(after: index)
        }
        if index < text.endIndex, text[index] == "/" {
            let slash = text.index(after: index)
            var end = slash
            while end < text.endIndex, text[end].isNumber {
                end = text.index(after: end)
            }
            if slash < end,
               let numerator = Double(text[start..<index]),
               let denominator = Double(text[slash..<end]),
               denominator != 0 {
                return (numerator / denominator, String(text[end...]))
            }
            return nil
        }
        if index < text.endIndex, text[index] == "." {
            let dot = index
            var fraction = text.index(after: dot)
            guard fraction < text.endIndex, text[fraction].isNumber else { return nil }
            index = fraction
            while index < text.endIndex, text[index].isNumber {
                index = text.index(after: index)
            }
        }
        if index < text.endIndex, text[index] == "%" {
            return nil
        }
        guard let value = Double(text[start..<index]) else { return nil }
        return (value, String(text[index...]))
    }

    private static func mixed(whole: Double, rest: String) -> (value: Double, rest: String) {
        guard whole == whole.rounded() else { return (whole, rest) }
        let spaces = rest.prefix(while: \.isWhitespace)
        guard !spaces.isEmpty else { return (whole, rest) }
        let tail = String(rest.dropFirst(spaces.count))
        guard let fraction = pureFraction(tail) else { return (whole, rest) }
        return (whole + fraction.value, fraction.rest)
    }

    private static func pureFraction(_ text: String) -> (value: Double, rest: String)? {
        if let first = text.first, let value = unicodeFractions[first] {
            let rest = String(text.dropFirst())
            if rest.isEmpty || rest.first?.isWhitespace == true {
                return (value, rest)
            }
            return nil
        }
        var index = text.startIndex
        guard index < text.endIndex, text[index].isNumber else { return nil }
        let start = index
        while index < text.endIndex, text[index].isNumber {
            index = text.index(after: index)
        }
        guard index < text.endIndex, text[index] == "/" else { return nil }
        let slash = text.index(after: index)
        var end = slash
        while end < text.endIndex, text[end].isNumber {
            end = text.index(after: end)
        }
        guard slash < end else { return nil }
        if end < text.endIndex, text[end].isWhitespace == false, text[end] != "." {
            return nil
        }
        guard let numerator = Double(text[start..<index]),
              let denominator = Double(text[slash..<end]),
              denominator != 0 else {
            return nil
        }
        return (numerator / denominator, String(text[end...]))
    }

    private static func leadingUnit(in text: String) -> (unit: String, rest: String)? {
        let trimmed = text.drop(while: \.isWhitespace)
        guard let first = trimmed.first, first.isLetter else { return nil }
        var end = trimmed.startIndex
        while end < trimmed.endIndex, trimmed[end].isLetter {
            end = trimmed.index(after: end)
        }
        let word = String(trimmed[..<end])
        guard let unit = PantryUnits.canonical(word) else { return nil }
        return (unit, String(trimmed[end...]))
    }
}

enum PantryUnits {
    static func canonical(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let word = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        guard !word.isEmpty else { return nil }
        return aliases[word]
    }

    /// Nil matches any unit. Two known units match when they share a canonical form.
    static func compatible(_ lhs: String?, _ rhs: String?) -> Bool {
        let left = canonical(lhs)
        let right = canonical(rhs)
        if left == nil || right == nil {
            return true
        }
        return left == right
    }

    private static let aliases: [String: String] = [
        "cup": "cup", "cups": "cup",
        "tbsp": "tbsp", "tablespoon": "tbsp", "tablespoons": "tbsp",
        "tsp": "tsp", "teaspoon": "tsp", "teaspoons": "tsp",
        "oz": "oz", "ounce": "oz", "ounces": "oz",
        "lb": "lb", "lbs": "lb", "pound": "lb", "pounds": "lb",
        "g": "g", "gram": "g", "grams": "g",
        "kg": "kg", "kilogram": "kg", "kilograms": "kg",
        "ml": "ml", "milliliter": "ml", "milliliters": "ml",
        "l": "l", "liter": "l", "liters": "l", "litre": "l", "litres": "l",
        "can": "can", "cans": "can",
        "jar": "jar", "jars": "jar",
        "bottle": "bottle", "bottles": "bottle",
        "package": "package", "packages": "package", "pkg": "package",
        "bag": "bag", "bags": "bag",
        "box": "box", "boxes": "box",
        "bunch": "bunch", "bunches": "bunch",
        "clove": "clove", "cloves": "clove",
        "slice": "slice", "slices": "slice",
        "piece": "piece", "pieces": "piece",
        "pint": "pint", "pints": "pint",
        "quart": "quart", "quarts": "quart",
        "gallon": "gallon", "gallons": "gallon",
        "stick": "stick", "sticks": "stick",
        "head": "head", "heads": "head",
        "pack": "pack", "packs": "pack",
        "dozen": "dozen"
    ]
}

enum PantryMath {
    /// Adds `incoming` to an open row with the same item key, or appends it.
    /// Quantities add when the units match. A counted row plus a line with no
    /// quantity counts as one more. Different units leave the count alone.
    static func merge(_ stocks: [PantryStock], incoming: PantryStock) -> [PantryStock] {
        guard let incoming = normalized(incoming) else { return stocks }
        let key = PantryName.matchKey(incoming.name)
        guard !key.isEmpty else { return stocks }
        guard let index = stocks.firstIndex(where: { PantryName.matchKey($0.name) == key }) else {
            return stocks + [incoming]
        }
        var next = stocks
        var stock = next[index]
        if PantryUnits.compatible(stock.unit, incoming.unit) {
            switch (stock.quantity, incoming.quantity) {
            case let (left?, right?):
                stock.quantity = left + right
            case (nil, let right?):
                stock.quantity = right
            case (let left?, nil):
                stock.quantity = left + 1
            case (nil, nil):
                break
            }
            if stock.unit?.nilIfBlank == nil {
                stock.unit = incoming.unit
            }
        }
        if stock.category == nil {
            stock.category = incoming.category
        }
        // Restocking clears the running-low flag.
        stock.isLow = false
        next[index] = stock
        return next
    }

    /// Subtracts each usage from the first matching row. A row with no quantity
    /// is removed. A counted row is removed when the remainder is zero.
    /// A cup is not subtracted from a can.
    static func decrement(_ stocks: [PantryStock], usages: [PantryUsage]) -> [PantryStock] {
        var next = stocks
        for usage in usages {
            let key = PantryName.matchKey(usage.name)
            guard !key.isEmpty else { continue }
            guard let index = next.firstIndex(where: { PantryName.matchKey($0.name) == key }) else { continue }
            var stock = next[index]
            if !PantryUnits.compatible(stock.unit, usage.unit) {
                continue
            }
            guard let current = stock.quantity else {
                next.remove(at: index)
                continue
            }
            let amount = usage.quantity ?? 1
            let remain = current - amount
            if remain <= 0.001 {
                next.remove(at: index)
            } else {
                stock.quantity = remain
                next[index] = stock
            }
        }
        return next
    }

    static func normalized(_ stock: PantryStock) -> PantryStock? {
        let parsed = PantryName.parse(stock.name)
        let name = parsed.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        var next = stock
        next.name = name
        if next.quantity == nil {
            next.quantity = parsed.quantity
        }
        if next.unit?.nilIfBlank == nil {
            next.unit = parsed.unit
        }
        return next
    }
}

/// Splits a grocery batch into lines already on the open list, lines already
/// in the pantry, and lines that should be added. Comparison uses `PantryName.matchKey`.
enum GroceryIntake {
    static func plan(
        additions: [GroceryAddition],
        openGroceryTitles: [String],
        pantryNames: [String]
    ) -> [GroceryIntakeLine] {
        var seen = Set(openGroceryTitles.compactMap { key(for: $0) })
        let pantry = Set(pantryNames.compactMap { key(for: $0) })
        var lines: [GroceryIntakeLine] = []
        for addition in additions {
            let title = addition.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, let itemKey = key(for: title) else { continue }
            let onList = seen.contains(itemKey)
            let inPantry = pantry.contains(itemKey)
            if !onList {
                seen.insert(itemKey)
            }
            lines.append(
                GroceryIntakeLine(
                    title: title,
                    notes: addition.notes,
                    inPantry: inPantry,
                    alreadyOnList: onList
                )
            )
        }
        return lines
    }

    private static func key(for title: String) -> String? {
        let key = PantryName.matchKey(title)
        return key.isEmpty ? nil : key
    }
}
