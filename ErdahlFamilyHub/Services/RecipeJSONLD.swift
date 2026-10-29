import Foundation

struct ExtractedRecipe: Equatable {
    var name: String
    var ingredients: [String]
}

/// Reads schema.org `Recipe` JSON-LD (`recipeIngredient`) out of a page.
/// Pages that only describe the recipe in HTML, with no JSON-LD, return nothing.
enum RecipeJSONLD {
    static func extract(from html: String) -> [ExtractedRecipe] {
        var recipes: [ExtractedRecipe] = []
        for block in jsonLDBlocks(in: html) {
            guard let json = parse(block) else { continue }
            collect(from: json, into: &recipes, depth: 0)
        }
        return recipes
    }

    static func firstRecipe(in html: String) -> ExtractedRecipe? {
        extract(from: html).first { !$0.ingredients.isEmpty }
    }

    private static func jsonLDBlocks(in html: String) -> [String] {
        guard let regex = try? NSRegularExpression(
            pattern: #"<script\b[^>]*type\s*=\s*["']application/ld\+json[^"']*["'][^>]*>(.*?)</script>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else { return [] }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        return regex.matches(in: html, options: [], range: range).compactMap { match in
            guard match.numberOfRanges > 1, let slice = Range(match.range(at: 1), in: html) else { return nil }
            return String(html[slice])
        }
    }

    private static func parse(_ raw: String) -> Any? {
        let stripped = stripWrappers(raw)
        if let json = jsonObject(from: stripped) { return json }
        return jsonObject(from: HTMLText.decode(stripped))
    }

    private static func stripWrappers(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        text = text.replacingOccurrences(of: "<!--", with: "")
        text = text.replacingOccurrences(of: "-->", with: "")
        text = text.replacingOccurrences(of: "<![CDATA[", with: "")
        text = text.replacingOccurrences(of: "]]>", with: "")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func jsonObject(from text: String) -> Any? {
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private static func collect(from json: Any, into recipes: inout [ExtractedRecipe], depth: Int) {
        guard depth < 10 else { return }
        if let list = json as? [Any] {
            for item in list {
                collect(from: item, into: &recipes, depth: depth + 1)
            }
            return
        }
        guard let object = json as? [String: Any] else { return }
        if isRecipeType(object["@type"] ?? object["type"]), let recipe = recipe(from: object), !recipes.contains(recipe) {
            recipes.append(recipe)
        }
        for (key, value) in object where key != "@context" && key != "@type" && key != "type" {
            if value is [String: Any] || value is [Any] {
                collect(from: value, into: &recipes, depth: depth + 1)
            }
        }
    }

    private static func recipe(from object: [String: Any]) -> ExtractedRecipe? {
        let name = IngredientLineParser.cleanTitle(stringValue(object["name"]) ?? "")
        var ingredients: [String] = []
        for raw in ingredientValues(object["recipeIngredient"]) {
            guard let cleaned = IngredientLineParser.cleanListedIngredient(raw) else { continue }
            ingredients.append(cleaned)
            if ingredients.count == 100 { break }
        }
        guard !name.isEmpty || !ingredients.isEmpty else { return nil }
        return ExtractedRecipe(name: name, ingredients: ingredients)
    }

    private static func ingredientValues(_ value: Any?) -> [String] {
        switch value {
        case let text as String:
            return text
                .replacingOccurrences(of: "\r\n", with: "\n")
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        case let list as [Any]:
            return list.flatMap { ingredientValues($0) }
        case let object as [String: Any]:
            if let text = stringValue(object["text"]) { return [text] }
            if let name = stringValue(object["name"]) {
                if let amount = stringValue(object["value"]) ?? stringValue(object["amount"]) {
                    return ["\(amount) \(name)"]
                }
                return [name]
            }
            if let value = stringValue(object["@value"]) { return [value] }
            return []
        default:
            return []
        }
    }

    private static func stringValue(_ value: Any?) -> String? {
        switch value {
        case let text as String:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case let object as [String: Any]:
            return stringValue(object["@value"]) ?? stringValue(object["name"]) ?? stringValue(object["text"])
        default:
            return nil
        }
    }

    private static func isRecipeType(_ value: Any?) -> Bool {
        switch value {
        case let text as String:
            return typeName(text) == "recipe"
        case let list as [Any]:
            return list.contains { isRecipeType($0) }
        default:
            return false
        }
    }

    private static func typeName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let last = trimmed.split(separator: "/").last.map(String.init) ?? trimmed
        return last.lowercased()
    }
}
