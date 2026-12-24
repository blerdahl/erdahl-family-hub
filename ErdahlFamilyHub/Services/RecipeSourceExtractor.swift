import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum RecipeLinkKind: Equatable {
    case pinterest
    case tiktok
    case generic

    static func classify(_ url: URL) -> RecipeLinkKind {
        guard let host = url.host?.lowercased() else { return .generic }
        if host == "pin.it" || isPinterestHost(host) {
            return .pinterest
        }
        if host == "tiktok.com" || host.hasSuffix(".tiktok.com") {
            return .tiktok
        }
        return .generic
    }

    private static func isPinterestHost(_ host: String) -> Bool {
        let labels = host.split(separator: ".").map(String.init)
        guard labels.count >= 2 else { return false }
        // Matches pinterest.com, www.pinterest.com, pinterest.co.uk, www.pinterest.ca, br.pinterest.com, etc.
        if labels[labels.count - 2] == "pinterest" { return true }
        if labels.count >= 3 && labels[labels.count - 3] == "pinterest" { return true }
        return false
    }
}

/// Pure HTML / JSON / caption extraction helpers for Pinterest pins, TikTok videos,
/// and generic pages without schema.org Recipe JSON-LD.
enum RecipeSourceExtractor {

    // MARK: - Pinterest

    /// Extracts the outbound recipe URL from a Pinterest pin page.
    /// Checks meta tags (og:see_also, pinterestapp:source), the leaf-snippet
    /// SocialMediaPosting JSON-LD sharedContent.url, and embedded JSON "link" fields.
    static func pinterestSourceURL(in html: String) -> URL? {
        // 1. Meta tags: og:see_also, pinterestapp:source (attribute order varies).
        for key in ["og:see_also", "pinterestapp:source"] {
            if let raw = metaContent(in: html, matching: key),
               let url = validatedOutboundURL(raw, excludingPinterest: true) {
                return url
            }
        }

        // 2. JSON-LD SocialMediaPosting (leaf-snippet) sharedContent.url.
        if let raw = jsonLDSharedContentURL(in: html),
           let url = validatedOutboundURL(raw, excludingPinterest: true) {
            return url
        }

        // 3. Embedded JSON "link":"https://..." (and tracked_link / source_url).
        let patterns = [
            #""link"\s*:\s*"(https?:(?:\\/|/)[^"]+)""#,
            #""source_url"\s*:\s*"(https?:(?:\\/|/)[^"]+)""#,
            #""tracked_link"\s*:\s*"(https?:(?:\\/|/)[^"]+)""#,
        ]
        for pattern in patterns {
            for candidate in regexCaptures(in: html, pattern: pattern) {
                let unescaped = decodeJSONStringEscapes(candidate)
                if let url = validatedOutboundURL(unescaped, excludingPinterest: true) {
                    return url
                }
            }
        }

        return nil
    }

    /// Extracts the pin's title and description text for fallback ingredient parsing
    /// when a pin has no outbound recipe page (or that page has no readable recipe).
    static func pinterestDescription(in html: String) -> (title: String, description: String)? {
        if let snippet = leafSnippetText(in: html), !snippet.description.isEmpty {
            return snippet
        }
        let title = metaContent(in: html, matching: "og:title")
            ?? metaContent(in: html, matching: "twitter:title")
            ?? htmlTitle(in: html)
            ?? ""
        for key in ["og:description", "twitter:description", "description"] {
            if let desc = metaContent(in: html, matching: key), !desc.isEmpty {
                return (IngredientLineParser.cleanTitle(title), desc)
            }
        }
        return nil
    }

    // MARK: - TikTok

    /// Extracts the video caption text from a TikTok page's HTML.
    /// Supports __UNIVERSAL_DATA_FOR_REHYDRATION__ (current mobile & desktop SSR),
    /// legacy SIGI_STATE, and og:description / description meta tags.
    static func tiktokCaption(in html: String) -> String? {
        if let jsonText = scriptContent(in: html, id: "__UNIVERSAL_DATA_FOR_REHYDRATION__"),
           let desc = extractTikTokUniversalDesc(from: jsonText) {
            return desc
        }
        if let jsonText = scriptContent(in: html, id: "SIGI_STATE"),
           let desc = extractTikTokSigiDesc(from: jsonText) {
            return desc
        }
        for key in ["og:description", "description", "twitter:description"] {
            if let desc = metaContent(in: html, matching: key) {
                let trimmed = desc.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
        }
        return nil
    }

    /// Extracts the caption (title) from TikTok's public oEmbed JSON response.
    static func tiktokOEmbedCaption(from jsonData: Data) -> (title: String?, author: String?) {
        guard let object = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return (nil, nil)
        }
        let title = (object["title"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let author = (object["author_name"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (
            title?.isEmpty == false ? title : nil,
            author?.isEmpty == false ? author : nil
        )
    }

    /// Finds the first non-social outbound URL inside a caption (e.g. a recipe blog link).
    /// Phrases like "link in bio" have no URL and return nil.
    static func firstExternalURL(in text: String) -> URL? {
        let pattern = #"https?://[^\s<>")\]']+"#
        for raw in regexMatches(in: text, pattern: pattern) {
            let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)]}"))
            if let url = validatedOutboundURL(trimmed, excludingPinterest: true, excludingTikTok: true) {
                return url
            }
        }
        return nil
    }

    // MARK: - Caption Ingredient Parsing

    /// Parses ingredients out of a social caption or page description.
    /// Guards against false positives (e.g. "Easy dinner tonight! #fyp") by requiring
    /// either an explicit Ingredients header or at least one quantity-led line.
    static func parseCaptionIngredients(_ rawCaption: String, fallbackTitle: String = "") -> ExtractedRecipe? {
        let prepared = prepareCaptionForParsing(rawCaption)
        guard !prepared.isEmpty else { return nil }

        let parsed = IngredientLineParser.parsePasted(prepared)
        let hasExplicitHeader = captionHasIngredientHeader(prepared)

        let filtered: [String]
        if hasExplicitHeader {
            filtered = parsed.ingredients.filter { !isSocialChatter($0) }
        } else {
            // Without an explicit "Ingredients" header, only accept when the text
            // genuinely contains quantity-led ingredient lines (e.g. "2 lbs beef").
            let quantityLines = parsed.ingredients.filter {
                IngredientLineParser.startsWithQuantity($0) && !isSocialChatter($0)
            }
            guard !quantityLines.isEmpty else { return nil }
            filtered = parsed.ingredients.filter { !isSocialChatter($0) }
        }

        guard !filtered.isEmpty else { return nil }
        let name = !parsed.name.isEmpty
            ? parsed.name
            : IngredientLineParser.cleanTitle(fallbackTitle)
        return ExtractedRecipe(name: name, ingredients: filtered)
    }

    /// Normalizes a TikTok/Pinterest caption so IngredientLineParser.parsePasted can split
    /// inline bullets, decorative dividers, hashtags, and single-line quantity lists.
    static func prepareCaptionForParsing(_ raw: String) -> String {
        var text = HTMLText.decode(raw)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        // Remove inline hashtags (#cooking, #fyp, etc.) while keeping words intact.
        text = replacingRegex(in: text, pattern: #"(?<!\S)#[\p{L}\p{N}_]+"#, with: "")

        // Turn decorative dividers (e.g. "INGREDIENTS _______________ 1 lb...") into newlines.
        text = replacingRegex(in: text, pattern: #"[_\-=~*]{3,}"#, with: "\n")

        // Put a newline before "Ingredients" when it appears mid-caption.
        text = replacingRegex(
            in: text,
            pattern: #"(?i)(?<!\n)\s+(ingredients\b\s*:?)"#,
            with: "\n$1\n"
        )

        // Put a newline after "Ingredients:" / "Ingredients" when followed by items on the same line.
        text = replacingRegex(
            in: text,
            pattern: #"(?i)(^|\n)(\s*ingredients\b\s*:?)[ \t]+(?=\S)"#,
            with: "$1$2\n"
        )

        // Convert inline bullet markers (" • ", " * ", " · ", " ▪ ") into newlines.
        text = replacingRegex(in: text, pattern: #"\s+[•·▪●]\s*"#, with: "\n• ")
        text = replacingRegex(in: text, pattern: #"\s+\*\s+"#, with: "\n* ")

        // Split long single lines that pack multiple "1 lb. beef 1 C. onions 3/4 C. pepper" items together.
        let lines = text.components(separatedBy: "\n").flatMap { splitPackedQuantityLine($0) }
        return lines
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    // MARK: - Generic Microdata & Meta Fallback

    /// Extracts a recipe from schema.org Microdata (itemprop="recipeIngredient" or itemprop="ingredients").
    static func microdataRecipe(in html: String) -> ExtractedRecipe? {
        let pattern = #"<([a-zA-Z0-9]+)\b[^>]*\bitemprop\s*=\s*["'](?:recipeIngredient|ingredients)["'][^>]*>(.*?)</\1>"#
        let rawMatches = regexCaptures(in: html, pattern: pattern, group: 2, dotMatchesLineSeparators: true)
        guard !rawMatches.isEmpty else { return nil }

        var ingredients: [String] = []
        for raw in rawMatches {
            let plain = stripHTMLTags(raw)
            guard let cleaned = IngredientLineParser.cleanListedIngredient(plain) else { continue }
            ingredients.append(cleaned)
            if ingredients.count == 100 { break }
        }
        guard !ingredients.isEmpty else { return nil }

        let name = microdataRecipeName(in: html)
            ?? metaContent(in: html, matching: "og:title")
            ?? htmlTitle(in: html)
            ?? ""
        return ExtractedRecipe(name: IngredientLineParser.cleanTitle(name), ingredients: ingredients)
    }

    /// Fallback for generic pages without JSON-LD or microdata: checks og:description
    /// and meta[name="description"] for an ingredient list.
    static func metaDescriptionRecipe(in html: String) -> ExtractedRecipe? {
        let title = metaContent(in: html, matching: "og:title")
            ?? htmlTitle(in: html)
            ?? ""
        for key in ["og:description", "description"] {
            if let desc = metaContent(in: html, matching: key),
               let recipe = parseCaptionIngredients(desc, fallbackTitle: title) {
                return recipe
            }
        }
        return nil
    }

    // MARK: - Internal Helpers

    private static func splitPackedQuantityLine(_ line: String) -> [String] {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        // Only split long lines that aren't already short single ingredients.
        guard trimmed.count > 60 else { return [trimmed] }

        // Look for whitespace followed by a quantity + common measurement/size token.
        let pattern = #"\s+(?=(?:\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?|[½⅓⅔¼¾⅛⅜⅝⅞])\s*(?:lbs?\.?|pounds?|oz\.?|ounces?|cups?|c\.|tbsp\.?|tsp\.?|tablespoons?|teaspoons?|grams?|g\b|kg\b|ml\b|l\b|cloves?|cans?|slices?|ribs?|stalks?|heads?|bunches?|packages?|pkgs?\.?|sticks?|pinch(?:es)?|dash(?:es)?|large|medium|small|whole)\b)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return [trimmed]
        }
        let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        let matches = regex.matches(in: trimmed, options: [], range: range)
        guard matches.count >= 2 else { return [trimmed] }

        var parts: [String] = []
        var cursor = trimmed.startIndex
        for match in matches {
            guard let matchRange = Range(match.range, in: trimmed) else { continue }
            let segment = String(trimmed[cursor..<matchRange.lowerBound]).trimmingCharacters(in: .whitespaces)
            if !segment.isEmpty { parts.append(segment) }
            cursor = matchRange.upperBound
        }
        let tail = String(trimmed[cursor...]).trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty { parts.append(tail) }
        return parts.isEmpty ? [trimmed] : parts
    }

    private static func captionHasIngredientHeader(_ text: String) -> Bool {
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if trimmed == "ingredients" || trimmed == "ingredients:" || trimmed == "ingredient" || trimmed == "ingredient:" {
                return true
            }
            if trimmed.hasPrefix("ingredients:") || trimmed.hasPrefix("ingredients ") {
                return true
            }
        }
        return false
    }

    private static func isSocialChatter(_ line: String) -> Bool {
        let lower = line.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if lower.isEmpty { return true }
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return true }
        let phrases = [
            "link in bio",
            "follow for more",
            "save this",
            "comment ",
            "subscribe",
            "like and follow",
            "full recipe on",
            "recipe in bio",
        ]
        if phrases.contains(where: { lower.contains($0) }) && !IngredientLineParser.startsWithQuantity(line) {
            return true
        }
        return false
    }

    private static func extractTikTokUniversalDesc(from jsonText: String) -> String? {
        guard let data = jsonText.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let scope = root["__DEFAULT_SCOPE__"] as? [String: Any] else {
            return nil
        }
        for key in ["webapp.reflow.video.detail", "webapp.video-detail"] {
            guard let detail = scope[key] as? [String: Any],
                  let itemInfo = detail["itemInfo"] as? [String: Any],
                  let itemStruct = itemInfo["itemStruct"] as? [String: Any] else {
                continue
            }
            if let desc = itemStruct["desc"] as? String {
                let trimmed = desc.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
            if let contents = itemStruct["contents"] as? [[String: Any]] {
                let joined = contents
                    .compactMap { ($0["desc"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: "\n")
                if !joined.isEmpty { return joined }
            }
        }
        return nil
    }

    private static func extractTikTokSigiDesc(from jsonText: String) -> String? {
        guard let data = jsonText.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["ItemModule"] as? [String: Any] else {
            return nil
        }
        for value in items.values {
            if let item = value as? [String: Any],
               let desc = item["desc"] as? String {
                let trimmed = desc.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    private static func jsonLDSharedContentURL(in html: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: #"<script\b[^>]*type\s*=\s*["']application/ld\+json[^"']*["'][^>]*>(.*?)<\/script>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else { return nil }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        for match in regex.matches(in: html, options: [], range: range) {
            guard match.numberOfRanges > 1,
                  let slice = Range(match.range(at: 1), in: html),
                  let data = String(html[slice]).trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            if let shared = obj["sharedContent"] as? [String: Any],
               let url = shared["url"] as? String, !url.isEmpty {
                return url
            }
        }
        return nil
    }

    private static func leafSnippetText(in html: String) -> (title: String, description: String)? {
        guard let regex = try? NSRegularExpression(
            pattern: #"<script\b[^>]*type\s*=\s*["']application/ld\+json[^"']*["'][^>]*>(.*?)<\/script>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else { return nil }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        for match in regex.matches(in: html, options: [], range: range) {
            guard match.numberOfRanges > 1,
                  let slice = Range(match.range(at: 1), in: html),
                  let data = String(html[slice]).trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            let type = (obj["@type"] as? String)?.lowercased() ?? ""
            guard type == "socialmediaposting" else { continue }
            let headline = (obj["headline"] as? String) ?? ""
            let body = (obj["articleBody"] as? String) ?? (obj["description"] as? String) ?? ""
            let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedBody.isEmpty {
                return (IngredientLineParser.cleanTitle(headline), trimmedBody)
            }
        }
        return nil
    }

    private static func microdataRecipeName(in html: String) -> String? {
        let pattern = #"<([a-zA-Z0-9]+)\b[^>]*\bitemprop\s*=\s*["']name["'][^>]*>(.*?)</\1>"#
        guard let first = regexCaptures(in: html, pattern: pattern, group: 2, dotMatchesLineSeparators: true).first else {
            return nil
        }
        let plain = stripHTMLTags(first).trimmingCharacters(in: .whitespacesAndNewlines)
        return plain.isEmpty ? nil : plain
    }

    static func metaContent(in html: String, matching key: String) -> String? {
        guard let metaRegex = try? NSRegularExpression(
            pattern: #"<meta\b[^>]*>"#,
            options: [.caseInsensitive]
        ) else { return nil }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        let target = key.lowercased()
        for match in metaRegex.matches(in: html, options: [], range: range) {
            guard let tagRange = Range(match.range, in: html) else { continue }
            let tag = String(html[tagRange])
            let prop = attributeValue(in: tag, named: "property")?.lowercased()
            let name = attributeValue(in: tag, named: "name")?.lowercased()
            guard prop == target || name == target else { continue }
            if let content = attributeValue(in: tag, named: "content") {
                let decoded = HTMLText.decode(content).trimmingCharacters(in: .whitespacesAndNewlines)
                if !decoded.isEmpty { return decoded }
            }
        }
        return nil
    }

    private static func attributeValue(in tag: String, named attribute: String) -> String? {
        let pattern = #"\b"# + NSRegularExpression.escapedPattern(for: attribute) + #"\s*=\s*(?:"([^"]*)"|'([^']*)')"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(tag.startIndex..<tag.endIndex, in: tag)
        guard let match = regex.firstMatch(in: tag, options: [], range: range) else { return nil }
        for group in [1, 2] where match.numberOfRanges > group {
            if let r = Range(match.range(at: group), in: tag) {
                return String(tag[r])
            }
        }
        return nil
    }

    private static func scriptContent(in html: String, id: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: id)
        let pattern = #"<script\b[^>]*\bid\s*=\s*["']"# + escaped + #"["'][^>]*>(.*?)<\/script>"#
        return regexCaptures(in: html, pattern: pattern, group: 1, dotMatchesLineSeparators: true).first
    }

    private static func htmlTitle(in html: String) -> String? {
        let pattern = #"<title\b[^>]*>(.*?)</title>"#
        guard let raw = regexCaptures(in: html, pattern: pattern, group: 1, dotMatchesLineSeparators: true).first else {
            return nil
        }
        let plain = stripHTMLTags(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        return plain.isEmpty ? nil : plain
    }

    private static func stripHTMLTags(_ raw: String) -> String {
        let withoutTags = replacingRegex(in: raw, pattern: #"<[^>]+>"#, with: " ")
        return HTMLText.decode(withoutTags)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func validatedOutboundURL(
        _ raw: String,
        excludingPinterest: Bool = false,
        excludingTikTok: Bool = false
    ) -> URL? {
        let decoded = HTMLText.decode(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = RecipePageClient.normalizeURL(decoded),
              let host = url.host?.lowercased() else { return nil }

        if excludingPinterest && RecipeLinkKind.classify(url) == .pinterest { return nil }
        if excludingTikTok && RecipeLinkKind.classify(url) == .tiktok { return nil }

        let ignoredHosts = [
            "pinimg.com", "w3.org", "schema.org", "tiktokv.com", "tiktokcdn.com",
            "googleapis.com", "gstatic.com", "doubleclick.net", "googletagmanager.com",
        ]
        if ignoredHosts.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) {
            return nil
        }
        return url
    }

    private static func decodeJSONStringEscapes(_ raw: String) -> String {
        let wrapped = "\"\(raw)\""
        if let data = wrapped.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(String.self, from: data) {
            return decoded
        }
        return raw
            .replacingOccurrences(of: #"\/"#, with: "/")
            .replacingOccurrences(of: #"\u0026"#, with: "&")
            .replacingOccurrences(of: #"\u003d"#, with: "=")
    }

    private static func regexCaptures(
        in text: String,
        pattern: String,
        group: Int = 1,
        dotMatchesLineSeparators: Bool = false
    ) -> [String] {
        var options: NSRegularExpression.Options = [.caseInsensitive]
        if dotMatchesLineSeparators { options.insert(.dotMatchesLineSeparators) }
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, options: [], range: range).compactMap { match in
            guard match.numberOfRanges > group,
                  let r = Range(match.range(at: group), in: text) else { return nil }
            return String(text[r])
        }
    }

    private static func regexMatches(in text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, options: [], range: range).compactMap { match in
            guard let r = Range(match.range, in: text) else { return nil }
            return String(text[r])
        }
    }

    private static func replacingRegex(in text: String, pattern: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return text }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }
}

/// On-device Apple Foundation Models fallback for extracting ingredients from
/// freeform social captions when rule-based parsing finds nothing.
/// Strictly on-device only — returns nil whenever Apple Intelligence isn't available.
@MainActor
enum RecipeCaptionModel {
    static func extract(from caption: String) async -> ExtractedRecipe? {
        #if canImport(FoundationModels)
        guard #available(iOS 26, *) else { return nil }
        return await RecipeCaptionModelSession.extract(from: caption)
        #else
        return nil
        #endif
    }
}

#if canImport(FoundationModels)
@available(iOS 26, *)
@Generable
struct GeneratedCaptionRecipe: Equatable, Sendable {
    @Guide(description: "Short dish name if mentioned in the caption, or empty string.")
    var name: String

    @Guide(description: "Exact ingredient lines explicitly listed in the caption, keeping quantities. Empty list if the caption does not list ingredients.")
    var ingredients: [String]
}

@available(iOS 26, *)
@MainActor
enum RecipeCaptionModelSession {
    static func extract(from caption: String) async -> ExtractedRecipe? {
        guard SystemLanguageModel.default.availability == .available else { return nil }
        let trimmed = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let session = LanguageModelSession(instructions: """
            Extract the recipe name and grocery ingredients explicitly written in this social video caption.
            Keep quantities and units when given. Ignore hashtags, emojis, and cooking steps.
            If the caption does not actually list ingredients, return an empty ingredients list. Never invent ingredients.
            """)
        do {
            let response = try await session.respond(
                to: String(trimmed.prefix(2000)),
                generating: GeneratedCaptionRecipe.self
            )
            let cleaned = response.content.ingredients.compactMap {
                IngredientLineParser.cleanIngredient($0)
            }
            guard !cleaned.isEmpty else { return nil }
            let name = IngredientLineParser.cleanTitle(response.content.name)
            return ExtractedRecipe(name: name, ingredients: Array(cleaned.prefix(100)))
        } catch {
            return nil
        }
    }
}
#endif
