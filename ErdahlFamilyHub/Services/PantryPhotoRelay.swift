import UIKit

/// Sends a pantry or fridge photo to BrightDoor's online relay so food can be
/// identified from the picture itself, not just on-device text and barcodes.
/// The photo is resized and compressed before it leaves the phone; the relay
/// does not store it.
enum PantryPhotoRelay {
    static let endpoint = URL(string: "https://brightdoor-pantry-photo.brightdoor.workers.dev/v1/pantry-photo")
        ?? URL(fileURLWithPath: "/")
    static let appHeaderValue = "brightdoor-ios-1"
    static let maxImageSide: CGFloat = 1280
    static let maxBodyBytes = 1_572_864

    static func identify(_ image: UIImage, session: URLSession = .shared) async throws -> PantryPhotoRelaySuccess {
        guard let body = encodedJPEG(for: image) else {
            throw PantryPhotoRelayError.other("That photo was too large to send.")
        }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        request.setValue(appHeaderValue, forHTTPHeaderField: "X-BrightDoor-App")
        request.setValue(PantryPhotoRelayInstallID.current(), forHTTPHeaderField: "X-BrightDoor-Install")
        request.httpBody = body
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw PantryPhotoRelayError.offline
        }
        guard let http = response as? HTTPURLResponse else {
            throw PantryPhotoRelayError.offline
        }
        guard (200..<300).contains(http.statusCode) else {
            throw parseError(status: http.statusCode, data: data)
        }
        return try parseSuccess(data)
    }

    /// Maps relay items into the same `PhotoCandidate` model the on-device
    /// readers use, so one review list and one dedupe pass covers both.
    static func candidates(from success: PantryPhotoRelaySuccess) -> [PhotoCandidate] {
        success.items.map { PhotoCandidate(name: $0.name, source: .relay, confidence: $0.confidence) }
    }

    /// One calm line for the review screen when the relay couldn't be used.
    static func fallbackMessage(for error: Error) -> String {
        let suffix = "Showing what the phone could find instead."
        if let relayError = error as? PantryPhotoRelayError, let message = relayError.serverMessage {
            return "\(message) \(suffix)"
        }
        return "Couldn’t reach photo checking. \(suffix)"
    }

    // MARK: - JPEG encoding

    static func encodedJPEG(for image: UIImage, maxSide: CGFloat = maxImageSide, maxBytes: Int = maxBodyBytes) -> Data? {
        let prepared = resized(image, maxSide: maxSide)
        var quality: CGFloat = 0.7
        while quality >= 0.1 {
            if let data = prepared.jpegData(compressionQuality: quality), data.count <= maxBytes {
                return data
            }
            quality -= 0.1
        }
        return nil
    }

    private static func resized(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        guard longest > maxSide, longest > 0 else { return image }
        let scale = maxSide / longest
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

    // MARK: - Parsing

    static func parseSuccess(_ data: Data) throws -> PantryPhotoRelaySuccess {
        let payload = try JSONDecoder().decode(SuccessPayload.self, from: data)
        let items: [PantryPhotoRelayItem] = (payload.items ?? []).compactMap { raw in
            guard let name = raw.name?.nilIfBlank else { return nil }
            let confidence = min(max(raw.confidence ?? 0, 0), 1)
            return PantryPhotoRelayItem(
                name: name,
                quantity: raw.quantity?.nilIfBlank,
                brand: raw.brand?.nilIfBlank,
                confidence: confidence
            )
        }
        return PantryPhotoRelaySuccess(items: items, remainingToday: payload.remainingToday)
    }

    static func parseError(status: Int, data: Data) -> PantryPhotoRelayError {
        guard let payload = try? JSONDecoder().decode(ErrorPayload.self, from: data) else {
            return mapped(code: nil, status: status, message: defaultMessage(for: status))
        }
        let message = payload.error.message?.nilIfBlank ?? defaultMessage(for: status)
        return mapped(code: payload.error.code, status: status, message: message)
    }

    private static func mapped(code: String?, status: Int, message: String) -> PantryPhotoRelayError {
        switch code {
        case "daily_limit":
            return .dailyLimit(message)
        case "busy", "daily_cap":
            return .busy(message)
        case "too_large":
            return .tooLarge(message)
        case "bad_image", "bad_install_id", "forbidden", "unsupported_type", "upstream_error":
            return .other(message)
        default:
            switch status {
            case 429: return .dailyLimit(message)
            case 503: return .busy(message)
            case 413: return .tooLarge(message)
            default: return .other(message)
            }
        }
    }

    private static func defaultMessage(for status: Int) -> String {
        "Couldn’t check that photo online."
    }

    private struct SuccessPayload: Decodable {
        var items: [ItemPayload]?
        var remainingToday: Int?
    }

    private struct ItemPayload: Decodable {
        var name: String?
        var quantity: String?
        var brand: String?
        var confidence: Double?
    }

    private struct ErrorPayload: Decodable {
        var error: ErrorBody
    }

    private struct ErrorBody: Decodable {
        var code: String?
        var message: String?
    }
}

struct PantryPhotoRelayItem: Equatable {
    var name: String
    var quantity: String?
    var brand: String?
    var confidence: Double
}

struct PantryPhotoRelaySuccess: Equatable {
    var items: [PantryPhotoRelayItem]
    var remainingToday: Int?
}

enum PantryPhotoRelayError: Error, Equatable {
    case dailyLimit(String)
    case busy(String)
    case tooLarge(String)
    case other(String)
    case offline

    var serverMessage: String? {
        switch self {
        case .dailyLimit(let message), .busy(let message), .tooLarge(let message), .other(let message):
            return message
        case .offline:
            return nil
        }
    }
}

/// Anonymous per-install id sent with each relay request so the server can
/// enforce its daily photo limit. Generated once, stored locally, and not
/// tied to any account or device identifier.
enum PantryPhotoRelayInstallID {
    private static let key = "pantryPhotoRelay.installID"

    static func current(defaults: UserDefaults = .standard) -> String {
        if let existing = defaults.string(forKey: key)?.nilIfBlank {
            return existing
        }
        let id = UUID().uuidString
        defaults.set(id, forKey: key)
        return id
    }
}
