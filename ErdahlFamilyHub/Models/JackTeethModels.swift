import Foundation

/// Which arch a tooth sits in.
enum ToothArch: String, Equatable, Sendable {
    case upper
    case lower

    var label: String {
        switch self {
        case .upper: "Upper"
        case .lower: "Lower"
        }
    }
}

enum ToothSide: String, Equatable, Sendable {
    case left
    case right
}

/// The five primary-tooth shapes present on each side of each arch.
enum ToothType: String, Equatable, Sendable, CaseIterable {
    case centralIncisor
    case lateralIncisor
    case canine
    case firstMolar
    case secondMolar

    var label: String {
        switch self {
        case .centralIncisor: "Central incisor"
        case .lateralIncisor: "Lateral incisor"
        case .canine: "Canine"
        case .firstMolar: "First molar"
        case .secondMolar: "Second molar"
        }
    }
}

/// One of the 20 primary ("baby") teeth, with its typical eruption age
/// range. General guidance only — every child's timing varies, and the
/// order teeth arrive in matters more than the exact age.
struct Tooth: Identifiable, Equatable, Sendable {
    var id: String
    var arch: ToothArch
    var side: ToothSide
    var type: ToothType
    var typicalRangeMonths: ClosedRange<Double>

    var name: String {
        "\(arch.label) \(side == .left ? "left" : "right") \(type.label.lowercased())"
    }

    var ageRangeLabel: String {
        "\(Int(typicalRangeMonths.lowerBound))–\(Int(typicalRangeMonths.upperBound)) months"
    }

    var shortAgeRangeLabel: String {
        "\(Int(typicalRangeMonths.lowerBound))–\(Int(typicalRangeMonths.upperBound))mo"
    }
}

/// A recorded eruption date for one `Tooth`, synced through `FamilySyncStore`
/// so either phone can tap a tooth and both see it.
struct ToothEruptionRecord: Codable, Equatable, Sendable {
    var toothID: String
    /// Optional only so a record saved before multi-kid support existed
    /// still decodes; `JackTeethStore` migrates those to the family's
    /// first kid (and re-keys their `FamilySyncStore` record) on load.
    var kidID: String?
    var eruptedDate: Date
}

/// The standard 20-tooth primary ("baby") set, laid out the way a dental
/// chart reads: each arch's two back-to-front halves meeting at the front
/// middle, with general-guidance eruption age ranges per tooth type. Not
/// medical advice — children vary widely in both timing and order.
enum JackToothChart {
    /// Commonly cited general-guidance eruption windows, in months, by arch
    /// and tooth type.
    private static func typicalRange(arch: ToothArch, type: ToothType) -> ClosedRange<Double> {
        switch (arch, type) {
        case (.lower, .centralIncisor): return 6...10
        case (.upper, .centralIncisor): return 8...12
        case (.upper, .lateralIncisor): return 9...13
        case (.lower, .lateralIncisor): return 10...16
        case (.upper, .canine): return 16...22
        case (.lower, .canine): return 17...23
        case (.lower, .firstMolar): return 14...18
        case (.upper, .firstMolar): return 13...19
        case (.lower, .secondMolar): return 23...31
        case (.upper, .secondMolar): return 25...33
        }
    }

    /// Outer-to-inner order for one half of an arch: second molar in back,
    /// central incisor at front.
    private static let outerToInner: [ToothType] = [.secondMolar, .firstMolar, .canine, .lateralIncisor, .centralIncisor]

    private static func row(_ arch: ToothArch) -> [Tooth] {
        let left = outerToInner.map { type in
            Tooth(id: "\(arch.rawValue)-left-\(type.rawValue)", arch: arch, side: .left, type: type, typicalRangeMonths: typicalRange(arch: arch, type: type))
        }
        let right = outerToInner.reversed().map { type in
            Tooth(id: "\(arch.rawValue)-right-\(type.rawValue)", arch: arch, side: .right, type: type, typicalRangeMonths: typicalRange(arch: arch, type: type))
        }
        return left + right
    }

    /// Drawn left-to-right: back-left molar through the front midline to back-right molar.
    static let upperRow: [Tooth] = row(.upper)
    static let lowerRow: [Tooth] = row(.lower)
    static let all: [Tooth] = upperRow + lowerRow
}
