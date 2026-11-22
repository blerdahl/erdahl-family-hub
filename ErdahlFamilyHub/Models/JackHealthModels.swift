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

extension TemperatureReading {
    /// This reading's value converted to Fahrenheit — the single canonical
    /// scale `FeverClassifier` compares against, so a 38.0°C reading and a
    /// 100.4°F reading classify identically regardless of which unit was
    /// logged.
    var valueInFahrenheit: Double {
        switch unit {
        case .f: value
        case .c: value * 9 / 5 + 32
        }
    }
}

/// How urgently a logged temperature should be flagged. General guidance
/// only, not medical advice — see `HealthSection`'s info button.
enum FeverSeverity: Equatable, Sendable {
    /// Below the 100.4°F / 38.0°C fever threshold.
    case none
    /// At or above 100.4°F / 38.0°C in a baby under 3 months old (or of
    /// unknown age, treated the same, cautious way).
    case callPediatricianNow
    /// Above 104°F / 40°C, at any age.
    case emergency
}

/// Fever thresholds and age-based classification. Pure and unit-testable —
/// `HealthSection` only renders the callout text per case.
enum FeverClassifier {
    static let feverThresholdF: Double = 100.4
    static let emergencyThresholdF: Double = 104
    static let infantCutoffMonths: Double = 3

    /// `ageInMonths` of `nil` is treated the same as "under 3 months" — the
    /// cautious direction — rather than guessing an age to clear the bar.
    static func classify(valueF: Double, ageInMonths: Double?) -> FeverSeverity {
        if valueF > emergencyThresholdF { return .emergency }
        guard valueF >= feverThresholdF else { return .none }
        if let ageInMonths, ageInMonths >= infantCutoffMonths { return .none }
        return .callPediatricianNow
    }

    static func classify(_ reading: TemperatureReading, ageInMonths: Double?) -> FeverSeverity {
        classify(valueF: reading.valueInFahrenheit, ageInMonths: ageInMonths)
    }
}

/// A fractional-week age, for the acetaminophen "under 12 weeks" gate,
/// which the AAP states in weeks rather than months.
enum JackAgeMath {
    static func ageInWeeks(birthdate: Date, now: Date) -> Double {
        max(0, now.timeIntervalSince(birthdate) / (7 * 86400))
    }
}

/// How many doses of one medicine were logged in the last 24 hours, and the
/// check-with-the-pediatrician thresholds — not hard locks, since a parent
/// (or their pediatrician) may have a reason to go over.
enum JackMedicineDoseWarning {
    static func dosesInLast24Hours(_ doses: [MedicineDoseRecord], medicineKey: String, asOf now: Date) -> Int {
        let cutoff = now.addingTimeInterval(-24 * 3600)
        return doses.filter { $0.medicineKey == medicineKey && $0.time > cutoff && $0.time <= now }.count
    }

    /// `nil` for a medicine with no known 24-hour guidance (e.g. a custom
    /// "Other" entry).
    static func maxDosesPer24Hours(forKey key: String) -> Int? {
        switch key {
        case JackMedicineCatalog.acetaminophen.id: 5
        case JackMedicineCatalog.ibuprofen.id: 4
        default: nil
        }
    }

    /// Whether `count` doses in 24 hours is already at (or past) the
    /// check-with-the-pediatrician threshold for this medicine.
    static func shouldWarn(count: Int, forKey key: String) -> Bool {
        guard let max = maxDosesPer24Hours(forKey: key) else { return false }
        return count >= max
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
    /// A second, separate age gate stated in weeks rather than months —
    /// acetaminophen's AAP-recommended "ask your doctor first" age, distinct
    /// from ibuprofen's "not for infants under X months" gate above.
    var ageWarningThresholdWeeks: Double?

    init(
        id: String,
        title: String,
        defaultMinimumIntervalHours: Double,
        minimumAgeMonths: Double? = nil,
        ageWarning: String? = nil,
        ageWarningThresholdWeeks: Double? = nil
    ) {
        self.id = id
        self.title = title
        self.defaultMinimumIntervalHours = defaultMinimumIntervalHours
        self.minimumAgeMonths = minimumAgeMonths
        self.ageWarning = ageWarning
        self.ageWarningThresholdWeeks = ageWarningThresholdWeeks
    }
}

enum JackMedicineCatalog {
    static let acetaminophen = MedicineCatalogItem(
        id: "acetaminophen",
        title: "Acetaminophen",
        defaultMinimumIntervalHours: 4,
        ageWarning: "For a baby under 12 weeks — or any child under 2, per the AAP — ask the pediatrician for the right dose before giving acetaminophen.",
        ageWarningThresholdWeeks: 12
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
    /// time is described in the UI. Cached rather than built per call — this
    /// is read once per dose row every time `HealthSection` renders.
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "h:mm a"
        return formatter
    }()

    static func timeLabel(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }
}
