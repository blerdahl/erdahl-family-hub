import UIKit
import Vision

/// On-device read of a fridge or cabinet photo. Text, barcodes, and coarse food
/// labels stay on this phone. Barcode numbers are looked up separately.
enum ShelfPhotoReader {
    struct Raw: Equatable {
        var lines: [String]
        var barcodes: [String]
        var labels: [(identifier: String, confidence: Float)]

        static func == (lhs: Raw, rhs: Raw) -> Bool {
            if lhs.lines != rhs.lines || lhs.barcodes != rhs.barcodes {
                return false
            }
            guard lhs.labels.count == rhs.labels.count else { return false }
            for index in lhs.labels.indices {
                if lhs.labels[index].identifier != rhs.labels[index].identifier {
                    return false
                }
                if lhs.labels[index].confidence != rhs.labels[index].confidence {
                    return false
                }
            }
            return true
        }
    }

    /// Fraction of image height. Low on purpose: fridge and pantry shelves put
    /// small ingredient and brand text far from the camera.
    private static let minimumTextHeight: Float = 1.0 / 64.0

    static func read(_ image: UIImage) throws -> Raw {
        let prepared = flatten(image)
        guard let cgImage = prepared.cgImage else {
            throw ShelfPhotoError.unreadable
        }
        // Fast and accurate disagree on different shots (glare, angle, tiny print),
        // so both run and their lines are combined rather than picking one.
        let accurateRequest = VNRecognizeTextRequest()
        accurateRequest.recognitionLevel = .accurate
        accurateRequest.usesLanguageCorrection = true
        accurateRequest.recognitionLanguages = ["en-US"]
        accurateRequest.minimumTextHeight = minimumTextHeight
        let fastRequest = VNRecognizeTextRequest()
        fastRequest.recognitionLevel = .fast
        fastRequest.usesLanguageCorrection = true
        fastRequest.recognitionLanguages = ["en-US"]
        fastRequest.minimumTextHeight = minimumTextHeight
        try VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
            .perform([accurateRequest, fastRequest])
        let barcodeRequest = VNDetectBarcodesRequest()
        try? VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:]).perform([barcodeRequest])
        let labelRequest = VNClassifyImageRequest()
        try? VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:]).perform([labelRequest])
        let lines = (accurateRequest.results ?? []).compactMap { observation in
            observation.topCandidates(1).first?.string
        } + (fastRequest.results ?? []).compactMap { observation in
            observation.topCandidates(1).first?.string
        }
        var barcodes: [String] = []
        var seenCodes = Set<String>()
        for observation in barcodeRequest.results ?? [] {
            guard let code = observation.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !code.isEmpty else {
                continue
            }
            if seenCodes.insert(code).inserted {
                barcodes.append(code)
            }
        }
        let labels = (labelRequest.results ?? []).map { observation in
            (identifier: observation.identifier, confidence: observation.confidence)
        }
        return Raw(lines: lines, barcodes: barcodes, labels: labels)
    }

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

enum ShelfPhotoError: LocalizedError {
    case unreadable

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return "That photo couldn’t be read."
        }
    }
}
