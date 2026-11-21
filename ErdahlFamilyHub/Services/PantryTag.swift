import Foundation

/// Quantity, unit, category, and the running-low flag live in the reminder
/// notes, one tag per line, the same way `Aisle:` and `Assigned:` do. They
/// sync with the shared Pantry list.
///
/// ```
/// Qty: 2
/// Unit: cup
/// Category: Dairy & Eggs
/// Low: true
/// ```
enum PantryTag {
    static func quantity(in notes: String) -> Double? {
        for line in lines(in: notes) {
            guard let raw = value(after: "qty:", in: line) else { continue }
            if let amount = PantryQuantityText.parse(raw) {
                return amount
            }
        }
        return nil
    }

    static func unit(in notes: String) -> String? {
        for line in lines(in: notes) {
            if let raw = value(after: "unit:", in: line)?.nilIfBlank {
                return raw
            }
        }
        return nil
    }

    static func quantityLabel(in notes: String) -> String? {
        let amount = quantity(in: notes)
        let unitName = unit(in: notes)
        switch (amount, unitName) {
        case let (amount?, unitName?):
            return "\(PantryQuantityText.format(amount)) \(unitName)"
        case let (amount?, nil):
            return PantryQuantityText.format(amount)
        case (nil, let unitName?):
            return unitName
        case (nil, nil):
            return nil
        }
    }

    static func category(in notes: String) -> GroceryAisle? {
        for line in lines(in: notes) {
            guard let raw = value(after: "category:", in: line) else { continue }
            if let aisle = AisleTag.aisle(named: raw) {
                return aisle
            }
        }
        return nil
    }

    static func isLow(in notes: String) -> Bool {
        for line in lines(in: notes) {
            guard let raw = value(after: "low:", in: line) else { continue }
            return raw.lowercased() == "true"
        }
        return false
    }

    static func body(in notes: String) -> String {
        joined(lines(in: notes).filter { kind(of: $0) == nil })
    }

    /// Writes the tags and leaves every other line, including `Aisle:` and
    /// `Assigned:`, in place. Nil removes that tag. `low` false removes the `Low:` line.
    static func notes(quantity: Double?, unit: String?, category: GroceryAisle?, low: Bool = false, body: String) -> String {
        var kept = lines(in: body).filter { kind(of: $0) == nil }
        kept = trimmed(kept)
        if let quantity, quantity.isFinite {
            kept.append("Qty: \(PantryQuantityText.format(quantity))")
        }
        if let unit = unit?.nilIfBlank {
            kept.append("Unit: \(unit)")
        }
        if let category {
            kept.append("Category: \(category.title)")
        }
        if low {
            kept.append("Low: true")
        }
        return kept.joined(separator: "\n")
    }

    private enum Kind {
        case quantity
        case unit
        case category
        case low
    }

    private static func kind(of line: String) -> Kind? {
        let trimmed = line.trimmingCharacters(in: .whitespaces).lowercased()
        if trimmed.hasPrefix("qty:") {
            return .quantity
        }
        if trimmed.hasPrefix("unit:") {
            return .unit
        }
        if trimmed.hasPrefix("category:") {
            return .category
        }
        if trimmed.hasPrefix("low:") {
            return .low
        }
        return nil
    }

    private static func value(after prefix: String, in line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.lowercased().hasPrefix(prefix) else { return nil }
        return trimmed.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
    }

    private static func lines(in notes: String) -> [String] {
        notes
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
    }

    private static func trimmed(_ lines: [String]) -> [String] {
        var kept = lines
        while kept.first?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            kept.removeFirst()
        }
        while kept.last?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            kept.removeLast()
        }
        return kept
    }

    private static func joined(_ lines: [String]) -> String {
        trimmed(lines).joined(separator: "\n")
    }
}

enum PantryQuantityText {
    static func format(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let rounded = value.rounded()
        if abs(value - rounded) < 0.001 {
            return String(Int(rounded))
        }
        if let text = formatter.string(from: NSNumber(value: value)) {
            return text
        }
        return String(value)
    }

    /// Built once; pantry quantities render in every pantry row.
    private static let formatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    static func parse(_ raw: String) -> Double? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.contains("/") {
            let parts = text.split(separator: "/", maxSplits: 1).map(String.init)
            if parts.count == 2,
               let numerator = Double(parts[0].trimmingCharacters(in: .whitespaces)),
               let denominator = Double(parts[1].trimmingCharacters(in: .whitespaces)),
               denominator != 0 {
                return numerator / denominator
            }
        }
        if let first = text.first, let fraction = PantryName.unicodeFractions[first], text.count == 1 {
            return fraction
        }
        return Double(text)
    }
}
