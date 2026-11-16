import UIKit
import Vision

/// On-device read of a flyer or printed schedule photo for Schedule's
/// smart-add. Nothing in the photo leaves this phone.
enum FlyerTextReader {
    static func read(_ image: UIImage) throws -> [String] {
        let prepared = flatten(image)
        guard let cgImage = prepared.cgImage else {
            throw FlyerPhotoError.unreadable
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["en-US"]
        try VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:]).perform([request])
        return (request.results ?? []).compactMap { observation in
            observation.topCandidates(1).first?.string
        }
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

enum FlyerPhotoError: LocalizedError {
    case unreadable

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return "That photo couldn’t be read."
        }
    }
}
