import Foundation

/// A degree scale for a logged temperature reading. Stored with the reading
/// so the log can mix °F and °C entries without silently converting one.
enum TemperatureUnit: String, Codable, CaseIterable, Identifiable, Equatable, Sendable {
    case f
    case c

    var id: String { rawValue }

    var label: String {
        switch self {
        case .f: "°F"
        case .c: "°C"
        }
    }
}

/// One logged temperature reading. Synced through `FamilySyncStore`, one
/// record per reading, the same pattern `JackSolidsStore` uses for foods.
struct TemperatureReading: Codable, Equatable, Identifiable, Sendable {
    var id: String
    /// Optional only so a reading logged before multi-kid support existed
    /// still decodes; `JackHealthStore` migrates those to the family's
    /// first kid on load.
    var kidID: String?
    var value: Double
    var unit: TemperatureUnit
    var date: Date

    static func create(kidID: String?, value: Double, unit: TemperatureUnit, date: Date) -> TemperatureReading {
        TemperatureReading(id: UUID().uuidString, kidID: kidID, value: value, unit: unit, date: date)
    }
}

enum TemperatureText {
    static func string(_ reading: TemperatureReading) -> String {
        let number = reading.value.formatted(.number.precision(.fractionLength(0...1)))
        return "\(number)\(reading.unit.label)"
    }
}

/// One logged medicine dose: what was given and when. The app never
/// suggests an amount — `amount` is free text the parent fills in from the
/// package or their pediatrician. Synced through `FamilySyncStore`, one
/// record per dose, keyed by the dose's own id.
struct MedicineDoseRecord: Codable, Equatable, Identifiable, Sendable {
    var id: String
    /// Optional only so a dose logged before multi-kid support existed
    /// still decodes; `JackHealthStore` migrates those to the family's
    /// first kid on load.
    var kidID: String?
    /// Lowercased key used to group doses and look up the minimum interval,
    /// e.g. "acetaminophen", "ibuprofen", or a custom medicine's name.
    var medicineKey: String
    var medicineName: String
    var amount: String
    var time: Date
    var notifyEnabled: Bool

    static func create(
        kidID: String?,
        medicineKey: String,
        medicineName: String,
        amount: String,
        time: Date,
        notifyEnabled: Bool
    ) -> MedicineDoseRecord {
        MedicineDoseRecord(
            id: UUID().uuidString,
            kidID: kidID,
            medicineKey: medicineKey,
            medicineName: medicineName,
            amount: amount,
            time: time,
            notifyEnabled: notifyEnabled
        )
    }
}

/// One entry in the small built-in list of medicines with a known default
/// dosing interval. General guidance only, not medical advice — the actual
/// minimum interval depends on the product and should be confirmed with
/// Jack's pediatrician or the package insert.
struct MedicineCatalogItem: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var defaultMinimumIntervalHours: Double
    var minimumAgeMonths: Double?
    var ageWarning: String?
}

enum JackMedicineCatalog {
    static let acetaminophen = MedicineCatalogItem(
        id: "acetaminophen",
        title: "Acetaminophen",
        defaultMinimumIntervalHours: 4,
        minimumAgeMonths: nil,
        ageWarning: nil
    )

    static let ibuprofen = MedicineCatalogItem(
        id: "ibuprofen",
        title: "Ibuprofen",
        defaultMinimumIntervalHours: 6,
        minimumAgeMonths: 6,
        ageWarning: "Not for infants under 6 months — check with a pediatrician before giving."
    )

    static let known: [MedicineCatalogItem] = [acetaminophen, ibuprofen]

    static func item(forKey key: String) -> MedicineCatalogItem? {
        known.first { $0.id == key }
    }

    static func defaultIntervalHours(forKey key: String) -> Double {
        item(forKey: key)?.defaultMinimumIntervalHours ?? 4
    }
}

/// Timing math for "Next dose OK at h:mm a" — purely the elapsed-interval
/// check, never a suggested amount.
enum JackMedicineSchedule {
    static func nextDoseOK(lastDoseTime: Date, intervalHours: Double) -> Date {
        lastDoseTime.addingTimeInterval(intervalHours * 3600)
    }

    /// Fixed "h:mm a" format regardless of locale, matching how the next-dose
    /// time is described in the UI.
    static func timeLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: date)
    }
}
