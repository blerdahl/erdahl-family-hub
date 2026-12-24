import Foundation
import UIKit
import Vision

enum RecipeImportError: LocalizedError {
    case invalidLink
    case pageUnreadable
    case noRecipeOnPage
    case noIngredientsInTikTok
    case noIngredients
    case photoUnreadable
    case noWordsInPhoto

    var errorDescription: String? {
        switch self {
        case .invalidLink:
            "Enter a recipe link, such as https://example.com/chicken-tikka."
        case .pageUnreadable:
            "That page couldn’t be opened. Check the link and try again, or paste the ingredients."
        case .noRecipeOnPage:
            "That page doesn’t include a recipe this app can read. Paste the ingredient list instead."
        case .noIngredientsInTikTok:
            "This TikTok doesn’t list the ingredients in its caption. Try the recipe’s website link or a photo of the ingredients."
        case .noIngredients:
            "No ingredients turned up. Paste one ingredient per line, or include an Ingredients section."
        case .photoUnreadable:
            "That photo couldn’t be read. Try another one, or paste the recipe."
        case .noWordsInPhoto:
            "No words showed up in that photo. Try a clearer picture, or paste the recipe."
        }
    }
}

enum RecipePageClient {
    private static let mobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    static func normalizeURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard var components = URLComponents(string: withScheme) else { return nil }
        let scheme = components.scheme?.lowercased() ?? ""
        guard scheme == "http" || scheme == "https" else { return nil }
        if scheme == "http" {
            components.scheme = "https"
        }
        guard let host = components.host, !host.isEmpty else { return nil }
        return components.url
    }

    static func fetchHTML(from url: URL) async throws -> String {
        try await fetchHTMLWithFinalURL(from: url).html
    }

    static func fetchHTMLWithFinalURL(from url: URL) async throws -> (html: String, finalURL: URL) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue(mobileUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw RecipeImportError.pageUnreadable
        }
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw RecipeImportError.pageUnreadable
        }
        let slice = data.prefix(2_500_000)
        guard let html = String(data: slice, encoding: .utf8) ?? String(data: slice, encoding: .isoLatin1) else {
            throw RecipeImportError.pageUnreadable
        }
        return (html, response.url ?? url)
    }

    /// End-to-end recipe import from a website, Pinterest pin, or TikTok video URL.
    static func importRecipe(from url: URL) async throws -> ExtractedRecipe {
        switch RecipeLinkKind.classify(url) {
        case .pinterest:
            return try await importPinterest(from: url)
        case .tiktok:
            return try await importTikTok(from: url)
        case .generic:
            let (html, finalURL) = try await fetchHTMLWithFinalURL(from: url)
            switch RecipeLinkKind.classify(finalURL) {
            case .pinterest:
                return try await extractPinterest(html: html)
            case .tiktok:
                return try await importTikTok(from: finalURL, prefetchedHTML: html)
            case .generic:
                if let recipe = extractFromGenericHTML(html) {
                    return recipe
                }
                throw RecipeImportError.noRecipeOnPage
            }
        }
    }

    // MARK: - Site Pipelines

    private static func importPinterest(from url: URL) async throws -> ExtractedRecipe {
        let (html, finalURL) = try await fetchHTMLWithFinalURL(from: url)
        if RecipeLinkKind.classify(finalURL) == .tiktok {
            return try await importTikTok(from: finalURL, prefetchedHTML: html)
        }
        return try await extractPinterest(html: html)
    }

    private static func extractPinterest(html: String) async throws -> ExtractedRecipe {
        // 1. Rich pin with schema.org Recipe JSON-LD directly on Pinterest.
        if let direct = RecipeJSONLD.firstRecipe(in: html) {
            return direct
        }

        // 2. Follow the pin's outbound source recipe URL.
        if let sourceURL = RecipeSourceExtractor.pinterestSourceURL(in: html),
           let sourceHTML = try? await fetchHTML(from: sourceURL),
           let recipe = extractFromGenericHTML(sourceHTML) {
            return recipe
        }

        // 3. Fallback: parse ingredients written in the pin description.
        if let info = RecipeSourceExtractor.pinterestDescription(in: html) {
            if let parsed = RecipeSourceExtractor.parseCaptionIngredients(info.description, fallbackTitle: info.title) {
                return parsed
            }
            if let modelRecipe = await RecipeCaptionModel.extract(from: info.description) {
                return modelRecipe
            }
        }

        throw RecipeImportError.noRecipeOnPage
    }

    private static func importTikTok(from url: URL, prefetchedHTML: String? = nil) async throws -> ExtractedRecipe {
        var resolvedURL = url
        var html: String? = prefetchedHTML
        var htmlFetchFailed = false

        if html == nil {
            do {
                let fetched = try await fetchHTMLWithFinalURL(from: url)
                html = fetched.html
                resolvedURL = fetched.finalURL
            } catch {
                htmlFetchFailed = true
            }
        }

        var caption = html.flatMap { RecipeSourceExtractor.tiktokCaption(in: $0) }
        var fallbackTitle = ""

        if caption == nil {
            let oembed = await fetchTikTokOEmbedCaption(for: resolvedURL)
            if let title = oembed.title {
                caption = title
            }
            if let author = oembed.author {
                fallbackTitle = author
            }
        }

        guard let caption, !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            if htmlFetchFailed {
                throw RecipeImportError.pageUnreadable
            }
            throw RecipeImportError.noIngredientsInTikTok
        }

        // 1. If the caption includes an explicit recipe website URL, try it first.
        if let externalURL = RecipeSourceExtractor.firstExternalURL(in: caption),
           let externalHTML = try? await fetchHTML(from: externalURL),
           let recipe = extractFromGenericHTML(externalHTML) {
            return recipe
        }

        // 2. Parse ingredients directly from the caption text.
        if let parsed = RecipeSourceExtractor.parseCaptionIngredients(caption, fallbackTitle: fallbackTitle) {
            return parsed
        }

        // 3. On-device Apple Foundation Models fallback for freeform captions.
        if let modelRecipe = await RecipeCaptionModel.extract(from: caption) {
            return modelRecipe
        }

        throw RecipeImportError.noIngredientsInTikTok
    }

    private static func fetchTikTokOEmbedCaption(for url: URL) async -> (title: String?, author: String?) {
        var components = URLComponents(string: "https://www.tiktok.com/oembed")
        components?.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
        guard let oembedURL = components?.url else { return (nil, nil) }

        var request = URLRequest(url: oembedURL)
        request.timeoutInterval = 12
        request.setValue(mobileUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            return (nil, nil)
        }
        return RecipeSourceExtractor.tiktokOEmbedCaption(from: data)
    }

    private static func extractFromGenericHTML(_ html: String) -> ExtractedRecipe? {
        if let jsonLD = RecipeJSONLD.firstRecipe(in: html) {
            return jsonLD
        }
        if let microdata = RecipeSourceExtractor.microdataRecipe(in: html) {
            return microdata
        }
        if let meta = RecipeSourceExtractor.metaDescriptionRecipe(in: html) {
            return meta
        }
        return nil
    }
}

/// On-device text recognition. Nothing in the photo is uploaded.
enum RecipeTextRecognizer {
    static func text(in imageData: Data) throws -> String {
        guard let image = UIImage(data: imageData) else {
            throw RecipeImportError.photoUnreadable
        }
        let prepared = flatten(image)
        guard let cgImage = prepared.cgImage else {
            throw RecipeImportError.photoUnreadable
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["en-US"]
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        try handler.perform([request])
        let lines = (request.results ?? []).compactMap { observation in
            observation.topCandidates(1).first?.string
        }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw RecipeImportError.noWordsInPhoto }
        return text
    }

    /// Draws the photo upright and caps the long side so Vision isn’t handed a huge image.
    private static func flatten(_ image: UIImage) -> UIImage {
        let maxSide: CGFloat = 2000
        let longest = max(image.size.width, image.size.height)
        let scale = longest > maxSide && longest > 0 ? maxSide / longest : 1
        let size = CGSize(
            width: max(image.size.width * scale, 1),
            height: max(image.size.height * scale, 1)
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
