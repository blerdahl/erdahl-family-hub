import Foundation

struct ParsedRecipeText: Equatable {
    var name: String
    var ingredients: [String]
}

struct GroceryAddition: Equatable {
    var title: String
    var notes: String
}

struct GroceryAddResult: Equatable {
    var added: Int
    var skipped: Int
    /// Ids of the reminders actually created, in the same order as `additions`
    /// was walked — lets a caller (Ask's undo) delete exactly what it just
    /// added rather than guessing by title.
    var addedIDs: [String] = []

    var message: String {
        switch (added, skipped) {
        case (0, 0):
            return "Nothing new to add."
        case (0, 1):
            return "That item is already on the list."
        case (0, _):
            return "Those items are already on the list."
        case (1, 0):
            return "Added 1 item to Groceries."
        case (_, 0):
            return "Added \(added) items to Groceries."
        default:
            return "Added \(added). Skipped \(skipped) already on the list."
        }
    }
}

/// Turns a pasted recipe, a photo’s text, or one schema.org ingredient into
/// grocery lines. Quantity stays in the line. A numbered step such as
/// “1. Preheat the oven” is not an item. “1. 2 cups milk” keeps the quantity.
enum IngredientLineParser {
    static func matchKey(_ title: String) -> String {
        var text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix(".") {
            text.removeLast()
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let collapsed = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return collapsed.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
    }

    /// One ingredient from a list the page already called an ingredient.
    /// Instruction-shaped lines are kept so a real `recipeIngredient` entry
    /// is not thrown away. The review screen can drop it.
    static func cleanListedIngredient(_ raw: String) -> String? {
        guard let line = normalizeLine(raw), !isSectionHeader(line) else { return nil }
        return line
    }

    /// One line from pasted text or a photo. Steps and section titles are dropped.
    static func cleanIngredient(_ raw: String) -> String? {
        guard let line = cleanListedIngredient(raw), !isInstruction(line) else { return nil }
        return line
    }

    static func parsePasted(_ text: String) -> ParsedRecipeText {
        let rawLines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{2028}", with: "\n")
            .replacingOccurrences(of: "\u{2029}", with: "\n")
            .components(separatedBy: "\n")
            .flatMap { splitSideBySideColumns($0) }
            .map { $0.trimmingCharacters(in: .whitespaces) }

        let headerIndex = rawLines.firstIndex(where: isIngredientHeader)
        let title: String
        var source: [String]
        var skipFirstContentLine = false
        if let headerIndex {
            title = titleBefore(headerIndex, in: rawLines)
            source = Array(rawLines[(headerIndex + 1)...])
            // "Ingredients: 2 cups flour, 1 cup milk" keeps the ingredients
            // that share the header's line (common in photo text).
            if let inline = inlineIngredientsOnHeader(rawLines[headerIndex]) {
                source.insert(inline, at: 0)
            }
        } else {
            let content = rawLines.filter { !$0.isEmpty }
            if let first = content.first,
               !startsWithQuantity(normalizeLine(first) ?? first),
               content.dropFirst().contains(where: { startsWithQuantity(normalizeLine($0) ?? $0) }) {
                title = cleanTitle(first)
                source = Array(rawLines[...])
                skipFirstContentLine = true
            } else {
                title = ""
                source = Array(rawLines[...])
            }
        }

        var ingredients: [String] = []
        for line in source {
            if skipFirstContentLine {
                if line.isEmpty { continue }
                skipFirstContentLine = false
                continue
            }
            if isEndHeader(line) { break }
            guard let cleaned = cleanIngredient(line) else { continue }
            ingredients.append(cleaned)
            if ingredients.count == 100 { break }
        }
        return ParsedRecipeText(name: title, ingredients: ingredients)
    }

    static func cleanTitle(_ raw: String) -> String {
        var line = HTMLText.decode(raw)
        line = line.replacingOccurrences(of: "\n", with: " ")
        while line.first == "#" {
            line.removeFirst()
        }
        line = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if line.count > 80 {
            line = String(line.prefix(80)).trimmingCharacters(in: .whitespaces)
        }
        return line
    }

    private static func titleBefore(_ headerIndex: Int, in lines: [String]) -> String {
        var index = headerIndex - 1
        while index >= 0 {
            let line = lines[index]
            index -= 1
            if line.isEmpty { continue }
            if isSectionHeader(normalizeLine(line) ?? line) { continue }
            if isIngredientHeader(line) { continue }
            return cleanTitle(line)
        }
        return ""
    }

    private static func normalizeLine(_ raw: String) -> String? {
        var line = HTMLText.decode(raw)
        line = line.replacingOccurrences(of: "\t", with: " ")
        line = line.replacingOccurrences(of: "\n", with: " ")
        line = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while line.first == "#" {
            line.removeFirst()
        }
        line = line.trimmingCharacters(in: .whitespaces)
        line = stripBullet(line)
        line = stripCheckbox(line)
        line = dropListIndex(line)
        if line.hasSuffix(":") || line.hasSuffix(".") {
            line.removeLast()
        }
        line = line.trimmingCharacters(in: .whitespaces)
        return line.isEmpty ? nil : line
    }

    private static func stripBullet(_ line: String) -> String {
        let bullets = ["- ", "* ", "• ", "– ", "— ", "· ", "● ", "▪ ", "•", "·", "●", "▪"]
        for bullet in bullets where line.hasPrefix(bullet) {
            return line.dropFirst(bullet.count).trimmingCharacters(in: .whitespaces)
        }
        return line
    }

    private static func stripCheckbox(_ line: String) -> String {
        let boxes = ["[ ]", "[x]", "[X]"]
        for box in boxes where line.hasPrefix(box) {
            return line.dropFirst(box.count).trimmingCharacters(in: .whitespaces)
        }
        return line
    }

    /// “1. 2 cups milk” keeps “2 cups milk”. “1. Salt” keeps “Salt”.
    /// “2 eggs” has no list punctuation, so the 2 stays.
    private static func dropListIndex(_ line: String) -> String {
        var index = line.startIndex
        guard index < line.endIndex, line[index].isNumber else { return line }
        while index < line.endIndex, line[index].isNumber {
            index = line.index(after: index)
        }
        guard index < line.endIndex else { return line }
        let mark = line[index]
        guard mark == "." || mark == ")" else { return line }
        let afterMark = line.index(after: index)
        guard afterMark < line.endIndex, line[afterMark].isWhitespace else { return line }
        let remainder = line[afterMark...].drop(while: \.isWhitespace)
        return String(remainder)
    }

    static func startsWithQuantity(_ line: String) -> Bool {
        guard let first = line.first else { return false }
        if first.isNumber { return true }
        let fractions: Set<Character> = ["½", "⅓", "⅔", "¼", "¾", "⅛", "⅜", "⅝", "⅞"]
        return fractions.contains(first)
    }

    /// Photos of two-column ingredient lists often come back from text
    /// recognition as one line per row, with a bullet between the left and
    /// right item: "2 Tbsp olive oil • 1 lb ziti". Splits those back into
    /// one item per piece. A single leading bullet is left for `stripBullet`.
    static func splitSideBySideColumns(_ raw: String) -> [String] {
        let bullets: Set<Character> = ["•", "●", "▪"]
        guard raw.contains(where: { bullets.contains($0) }) else { return [raw] }
        var pieces: [String] = []
        var current = ""
        for character in raw {
            if bullets.contains(character) {
                pieces.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        pieces.append(current)
        let kept = pieces
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return kept.isEmpty ? [raw] : kept
    }

    /// The ingredient text written on the same line as an "Ingredients:"
    /// header, or nil when the header stands alone.
    private static func inlineIngredientsOnHeader(_ line: String) -> String? {
        let decoded = HTMLText.decode(line)
        if let colon = decoded.firstIndex(where: { $0 == ":" }) {
            let rest = decoded[decoded.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            return rest.isEmpty ? nil : rest
        }
        // "Ingredients 2 cups flour, 1 cup milk": text after the header word.
        let words = decoded.split(whereSeparator: \.isWhitespace)
        guard words.count > 1 else { return nil }
        let rest = words.dropFirst().joined(separator: " ")
        return startsWithQuantity(rest) ? rest : nil
    }

    private static func isIngredientHeader(_ line: String) -> Bool {
        guard let normalized = normalizeLine(line) else { return false }
        let word = firstWord(normalized)
        return word == "ingredient" || word == "ingredients"
    }

    private static func isEndHeader(_ line: String) -> Bool {
        guard let normalized = normalizeLine(line) else { return false }
        if isIngredientHeader(line) { return false }
        let word = firstWord(normalized)
        let ends: Set<String> = [
            "instruction", "instructions", "direction", "directions", "method", "methods",
            "step", "steps", "preparation", "prep", "nutrition", "equipment", "tool", "tools",
            "note", "notes", "serving", "servings", "yield"
        ]
        if ends.contains(word) && normalized.split(separator: " ").count <= 6 {
            return true
        }
        return false
    }

    private static func isSectionHeader(_ line: String) -> Bool {
        let word = firstWord(line)
        let headers: Set<String> = [
            "ingredient", "ingredients", "instruction", "instructions", "direction", "directions",
            "method", "methods", "step", "steps", "preparation", "prep", "nutrition",
            "equipment", "tool", "tools", "note", "notes", "serving", "servings", "yield", "recipe"
        ]
        if headers.contains(word) && line.split(separator: " ").count <= 6 && !startsWithQuantity(line) {
            return true
        }
        let lower = line.lowercased()
        if lower.hasPrefix("for the ") && line.split(separator: " ").count <= 5 {
            return true
        }
        if lower.hasPrefix("for assembly") {
            return true
        }
        return false
    }

    private static func isInstruction(_ line: String) -> Bool {
        guard !startsWithQuantity(line) else { return false }
        let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = words.first else { return false }
        let verb = first.lowercased()
        if alwaysInstructions.contains(verb) { return true }
        guard softInstructions.contains(verb) else { return false }
        if line.hasSuffix(".") || line.hasSuffix("!") || line.hasSuffix("?") { return true }
        if words.count >= 2, functionWords.contains(words[1].lowercased()) {
            return true
        }
        return words.count >= 8
    }

    private static func firstWord(_ line: String) -> String {
        let word = line.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        return word.trimmingCharacters(in: CharacterSet.punctuationCharacters).lowercased()
    }

    private static let alwaysInstructions: Set<String> = [
        "preheat", "refrigerate", "bake", "roast", "broil", "simmer", "boil", "saute", "sauté"
    ]

    private static let softInstructions: Set<String> = [
        "add", "mix", "stir", "heat", "cook", "combine", "place", "pour", "whisk", "chop",
        "slice", "dice", "serve", "let", "set", "bring", "cover", "remove", "transfer",
        "season", "repeat", "enjoy", "store", "drain", "rinse", "pat", "toss", "spread",
        "grease", "line", "arrange", "garnish", "cool", "chill", "rest", "knead", "roll",
        "fold", "beat", "cream", "melt", "reduce", "turn", "flip", "wait", "allow", "cut",
        "peel", "fry", "grill", "blend", "process", "scrape", "sprinkle", "drizzle", "brush"
    ]

    private static let functionWords: Set<String> = [
        "the", "a", "an", "to", "until", "for", "and", "in", "with", "on", "over", "into",
        "it", "them", "this", "that", "your"
    ]
}

enum HTMLText {
    static func decode(_ raw: String) -> String {
        var text = raw
        let named: [(String, String)] = [
            ("&nbsp;", " "),
            ("&quot;", "\""),
            ("&apos;", "'"),
            ("&#39;", "'"),
            ("&#34;", "\""),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&amp;", "&")
        ]
        for (entity, replacement) in named {
            text = text.replacingOccurrences(of: entity, with: replacement, options: .caseInsensitive)
        }
        text = decodeNumericEntities(text)
        return text
    }

    private static func decodeNumericEntities(_ text: String) -> String {
        guard text.contains("&#") else { return text }
        var result = ""
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == "&",
               text.index(after: index) < text.endIndex,
               text[text.index(after: index)] == "#" {
                let numberStart = text.index(index, offsetBy: 2)
                var hex = false
                var cursor = numberStart
                if cursor < text.endIndex, text[cursor] == "x" || text[cursor] == "X" {
                    hex = true
                    cursor = text.index(after: cursor)
                }
                let digitsStart = cursor
                while cursor < text.endIndex, text[cursor].isHexDigit {
                    cursor = text.index(after: cursor)
                }
                if cursor < text.endIndex, text[cursor] == ";", digitsStart < cursor,
                   let value = Int(text[digitsStart..<cursor], radix: hex ? 16 : 10),
                   let scalar = UnicodeScalar(value) {
                    result.append(Character(scalar))
                    index = text.index(after: cursor)
                    continue
                }
            }
            result.append(text[index])
            index = text.index(after: index)
        }
        return result
    }
}
