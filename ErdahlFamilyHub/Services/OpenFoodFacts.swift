import Foundation

struct OpenFoodFactsProduct: Equatable {
    var name: String
    var quantity: String?
    var brands: String?
}

enum OpenFoodFactsParser {
    /// `nil` when the payload is valid JSON but the product was not found or has no name.
    static func product(from data: Data) throws -> OpenFoodFactsProduct? {
        let decoded = try JSONDecoder().decode(Payload.self, from: data)
        if let status = decoded.status, status == 0 {
            return nil
        }
        guard let product = decoded.product else { return nil }
        guard let name = firstName(in: product) else { return nil }
        return OpenFoodFactsProduct(
            name: name,
            quantity: product.quantity?.nilIfBlank,
            brands: product.brands?.nilIfBlank
        )
    }

    private static func firstName(in product: Product) -> String? {
        let candidates = [
            product.productNameEn,
            product.productName,
            product.genericNameEn,
            product.genericName
        ]
        for candidate in candidates {
            if let name = collapsed(candidate) {
                return name
            }
        }
        return nil
    }

    private static func collapsed(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let text = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return text.nilIfBlank
    }

    private struct Payload: Decodable {
        var status: Int?
        var product: Product?
    }

    private struct Product: Decodable {
        var productName: String?
        var productNameEn: String?
        var genericName: String?
        var genericNameEn: String?
        var brands: String?
        var quantity: String?

        enum CodingKeys: String, CodingKey {
            case productName = "product_name"
            case productNameEn = "product_name_en"
            case genericName = "generic_name"
            case genericNameEn = "generic_name_en"
            case brands
            case quantity
        }
    }
}

/// Keyless product lookup. Open Food Facts asks for a descriptive User-Agent.
enum OpenFoodFactsClient {
    static let userAgent = "ErdahlFamilyHub/1.0 (com.erdahl.familyhub; family pantry lookup)"

    static func lookup(code: String, session: URLSession = .shared) async throws -> OpenFoodFactsProduct? {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(encoded).json") else {
            return nil
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw OpenFoodFactsError.unreachable
        }
        guard let http = response as? HTTPURLResponse else {
            throw OpenFoodFactsError.unreachable
        }
        if http.statusCode == 404 {
            return nil
        }
        guard (200..<300).contains(http.statusCode) else {
            throw OpenFoodFactsError.unreachable
        }
        return try OpenFoodFactsParser.product(from: data)
    }
}

enum OpenFoodFactsError: LocalizedError {
    case unreachable

    var errorDescription: String? {
        switch self {
        case .unreachable:
            return "Couldn’t look up that barcode."
        }
    }
}
