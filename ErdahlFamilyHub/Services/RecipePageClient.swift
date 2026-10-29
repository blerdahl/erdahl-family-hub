import Foundation
import UIKit
import Vision

enum RecipeImportError: LocalizedError {
    case invalidLink
    case pageUnreadable
    case noRecipeOnPage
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
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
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
        let slice = data.prefix(2_000_000)
        guard let html = String(data: slice, encoding: .utf8) ?? String(data: slice, encoding: .isoLatin1) else {
            throw RecipeImportError.pageUnreadable
        }
        return html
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
