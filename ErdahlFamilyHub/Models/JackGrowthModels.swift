import Foundation

/// One growth check for Jack: a date plus whichever measurements were taken
/// that day. Stored through `FamilySyncStore`, one record per entry, so
/// either phone can add a measurement and both end up with the same list.
struct GrowthEntry: Codable, Equatable, Identifiable, Sendable {
    var id: String
    /// Which kid this entry belongs to. Optional only so an entry logged
    /// before multi-kid support existed still decodes; `JackGrowthStore`
    /// migrates those to the family's first kid on load.
    var kidID: String?
    var date: Date
    var weightOunces: Double?
    var lengthInches: Double?
    var headCircumferenceInches: Double?
    /// The id of a "doctor" milestone entry logged on the same day, if any.
    var linkedMilestoneID: String?
    var note: String

    static func create(kidID: String?, date: Date = Date()) -> GrowthEntry {
        GrowthEntry(
            id: UUID().uuidString,
            kidID: kidID,
            date: date,
            weightOunces: nil,
            lengthInches: nil,
            headCircumferenceInches: nil,
            linkedMilestoneID: nil,
            note: ""
        )
    }
}

/// Unit conversions and display text for the dual-unit measurements the
/// growth chart shows (lb/oz with kg, and in with cm).
enum GrowthUnits {
    static let ouncesPerKilogram = 35.27396195
    static let centimetersPerInch = 2.54

    static func kilograms(fromOunces ounces: Double) -> Double {
        ounces / ouncesPerKilogram
    }

    static func centimeters(fromInches inches: Double) -> Double {
        inches * centimetersPerInch
    }

    static func weightText(ounces: Double) -> String {
        // Round to the displayed precision first, then split into
        // pounds/ounces — splitting the unrounded total first let e.g.
        // 127.96oz's 15.96oz remainder round up to "16.0 oz" on display,
        // reading as "7 lb 16.0 oz" instead of "8 lb 0.0 oz".
        let roundedOunces = (ounces * 10).rounded() / 10
        let pounds = Int(roundedOunces / 16)
        let remainderOunces = roundedOunces - Double(pounds * 16)
        let kg = kilograms(fromOunces: ounces)
        return String(format: "%d lb %.1f oz · %.2f kg", pounds, remainderOunces, kg)
    }

    static func lengthText(inches: Double) -> String {
        String(format: "%.1f in · %.1f cm", inches, centimeters(fromInches: inches))
    }

    static func headCircumferenceText(inches: Double) -> String {
        lengthText(inches: inches)
    }
}

/// The three measurements the growth chart tracks, each backed by its own
/// WHO percentile table.
enum WHOGrowthMetric: String, CaseIterable, Identifiable, Equatable {
    case weight
    case length
    case headCircumference

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weight: "Weight"
        case .length: "Length"
        case .headCircumference: "Head"
        }
    }

    /// The unit the WHO table and chart y-axis are in.
    var unitLabel: String {
        switch self {
        case .weight: "kg"
        case .length, .headCircumference: "cm"
        }
    }

    var table: [[Double]] {
        switch self {
        case .weight: WHOBoysGrowthTable.weightKg
        case .length: WHOBoysGrowthTable.lengthCm
        case .headCircumference: WHOBoysGrowthTable.headCircumferenceCm
        }
    }

    /// `entry`'s value for this metric, converted into the table's unit.
    func tableValue(for entry: GrowthEntry) -> Double? {
        switch self {
        case .weight:
            return entry.weightOunces.map(GrowthUnits.kilograms(fromOunces:))
        case .length:
            return entry.lengthInches.map(GrowthUnits.centimeters(fromInches:))
        case .headCircumference:
            return entry.headCircumferenceInches.map(GrowthUnits.centimeters(fromInches:))
        }
    }

    /// This metric's counterpart in `WHOGrowthStandards`' precise LMS tables.
    var whoMetric: WHOGrowthStandards.Metric {
        switch self {
        case .weight: .weight
        case .length: .length
        case .headCircumference: .headCircumference
        }
    }
}

struct GrowthChartPoint: Identifiable, Equatable {
    var id: String
    var ageMonths: Double
    var value: Double
}

/// A handful of WHO Child Growth Standards percentile curves for boys,
/// 0–24 months, condensed to one row per whole month and five percentiles
/// (3rd, 15th, 50th, 85th, 97th). These are rounded reference values meant
/// for a general-guidance chart, not the full LMS tables WHO publishes —
/// enough to show roughly where Jack falls on the curve, not to diagnose
/// anything. Always confirm growth concerns with his pediatrician.
enum WHOBoysGrowthTable {
    static let percentiles: [Int] = [3, 15, 50, 85, 97]

    /// kilograms, one row per month 0...24, each ordered to match `percentiles`.
    static let weightKg: [[Double]] = [
        [2.5, 2.9, 3.3, 3.9, 4.4],
        [3.4, 3.9, 4.5, 5.1, 5.8],
        [4.3, 4.9, 5.6, 6.3, 7.1],
        [5.0, 5.7, 6.4, 7.2, 8.0],
        [5.6, 6.2, 7.0, 7.8, 8.7],
        [6.0, 6.7, 7.5, 8.4, 9.3],
        [6.4, 7.1, 7.9, 8.8, 9.8],
        [6.7, 7.4, 8.3, 9.2, 10.3],
        [6.9, 7.7, 8.6, 9.6, 10.7],
        [7.1, 7.9, 8.9, 9.9, 11.0],
        [7.4, 8.2, 9.2, 10.2, 11.4],
        [7.6, 8.4, 9.4, 10.5, 11.7],
        [7.7, 8.6, 9.6, 10.8, 12.0],
        [7.9, 8.8, 9.9, 11.0, 12.3],
        [8.1, 9.0, 10.1, 11.3, 12.6],
        [8.3, 9.2, 10.3, 11.5, 12.8],
        [8.4, 9.4, 10.5, 11.7, 13.1],
        [8.6, 9.6, 10.7, 12.0, 13.4],
        [8.8, 9.8, 10.9, 12.2, 13.7],
        [8.9, 9.9, 11.1, 12.5, 13.9],
        [9.1, 10.1, 11.3, 12.7, 14.2],
        [9.2, 10.3, 11.5, 12.9, 14.5],
        [9.4, 10.5, 11.8, 13.2, 14.8],
        [9.5, 10.7, 12.0, 13.4, 15.0],
        [9.7, 10.8, 12.2, 13.6, 15.3]
    ]

    /// centimeters, one row per month 0...24, each ordered to match `percentiles`.
    static let lengthCm: [[Double]] = [
        [46.1, 47.5, 49.9, 52.3, 53.7],
        [50.8, 52.4, 54.7, 57.0, 58.6],
        [54.4, 56.1, 58.4, 60.7, 62.4],
        [57.3, 59.0, 61.4, 63.8, 65.6],
        [59.7, 61.4, 63.9, 66.4, 68.2],
        [61.7, 63.5, 65.9, 68.5, 70.3],
        [63.3, 65.1, 67.6, 70.2, 72.0],
        [64.8, 66.6, 69.2, 71.8, 73.7],
        [66.2, 68.0, 70.6, 73.3, 75.2],
        [67.5, 69.4, 72.0, 74.7, 76.7],
        [68.7, 70.6, 73.3, 76.1, 78.1],
        [69.9, 71.8, 74.5, 77.4, 79.4],
        [71.0, 73.0, 75.7, 78.6, 80.7],
        [72.1, 74.1, 76.9, 79.8, 82.0],
        [73.1, 75.1, 78.0, 81.0, 83.2],
        [74.0, 76.1, 79.1, 82.1, 84.4],
        [75.0, 77.1, 80.2, 83.2, 85.6],
        [75.9, 78.0, 81.2, 84.3, 86.7],
        [76.7, 78.9, 82.3, 85.4, 87.7],
        [77.5, 79.8, 83.2, 86.4, 88.8],
        [78.4, 80.7, 84.2, 87.4, 89.8],
        [79.2, 81.5, 85.1, 88.4, 90.9],
        [79.9, 82.3, 86.0, 89.4, 91.9],
        [80.7, 83.1, 86.9, 90.3, 92.8],
        [81.5, 83.9, 87.8, 91.2, 93.8]
    ]

    /// centimeters, one row per month 0...24, each ordered to match `percentiles`.
    static let headCircumferenceCm: [[Double]] = [
        [32.6, 33.6, 34.5, 35.4, 36.4],
        [35.1, 36.1, 37.3, 38.4, 39.5],
        [36.9, 38.0, 39.1, 40.3, 41.4],
        [38.3, 39.3, 40.5, 41.7, 42.8],
        [39.3, 40.4, 41.6, 42.8, 43.9],
        [40.2, 41.3, 42.5, 43.7, 44.9],
        [40.9, 42.0, 43.3, 44.5, 45.6],
        [41.5, 42.6, 43.9, 45.1, 46.3],
        [42.0, 43.1, 44.4, 45.6, 46.9],
        [42.4, 43.6, 44.9, 46.1, 47.4],
        [42.8, 44.0, 45.3, 46.6, 47.8],
        [43.1, 44.3, 45.6, 46.9, 48.2],
        [43.5, 44.7, 46.0, 47.2, 48.5],
        [43.8, 45.0, 46.3, 47.5, 48.8],
        [44.0, 45.2, 46.5, 47.8, 49.0],
        [44.2, 45.4, 46.8, 48.0, 49.3],
        [44.4, 45.6, 47.0, 48.3, 49.5],
        [44.6, 45.8, 47.2, 48.5, 49.7],
        [44.8, 46.0, 47.4, 48.6, 49.9],
        [45.0, 46.2, 47.5, 48.8, 50.1],
        [45.1, 46.3, 47.7, 49.0, 50.2],
        [45.2, 46.5, 47.8, 49.1, 50.4],
        [45.4, 46.6, 48.0, 49.3, 50.5],
        [45.5, 46.7, 48.1, 49.4, 50.7],
        [45.6, 46.8, 48.2, 49.6, 50.8]
    ]
}

/// Interpolation across `WHOBoysGrowthTable`'s monthly rows, so a measurement
/// taken between two whole months still plots and ranks sensibly.
enum WHOGrowthCurve {
    static let maxAgeMonths: Double = 24

    /// Fractional months between `birthdate` and `date`, clamped to zero.
    static func ageInMonths(birthdate: Date, date: Date) -> Double {
        let days = date.timeIntervalSince(birthdate) / 86400
        return max(0, days / 30.4368)
    }

    /// The five percentile values at `ageMonths`, linearly interpolated
    /// between the two bracketing whole-month rows. `nil` outside 0...24 months.
    static func row(_ table: [[Double]], ageMonths: Double) -> [Double]? {
        guard ageMonths >= 0, ageMonths <= maxAgeMonths else { return nil }
        let lowIndex = Int(ageMonths.rounded(.down))
        let highIndex = min(lowIndex + 1, table.count - 1)
        let low = table[lowIndex]
        let high = table[highIndex]
        let fraction = ageMonths - Double(lowIndex)
        return zip(low, high).map { $0 + ($1 - $0) * fraction }
    }

    /// The estimated percentile rank for `value` at `ageMonths`, linearly
    /// interpolated between the five known percentile curves and clamped to
    /// the 3rd/97th curve beyond either edge rather than extrapolated.
    static func percentileRank(_ table: [[Double]], ageMonths: Double, value: Double) -> Double? {
        guard let row = row(table, ageMonths: ageMonths), let lowest = row.first, let highest = row.last else {
            return nil
        }
        let percentiles = WHOBoysGrowthTable.percentiles.map(Double.init)
        if value <= lowest { return percentiles.first }
        if value >= highest { return percentiles.last }
        for index in 0..<(row.count - 1) {
            let low = row[index]
            let high = row[index + 1]
            guard value >= low, value <= high else { continue }
            let fraction = high > low ? (value - low) / (high - low) : 0
            return percentiles[index] + (percentiles[index + 1] - percentiles[index]) * fraction
        }
        return nil
    }
}

extension GrowthEntry {
    /// This entry's chart point for `metric`, with age in months from `birthdate`.
    /// `nil` if the entry has no value for `metric` or falls outside the
    /// chart's 0–24 month range.
    func chartPoint(metric: WHOGrowthMetric, birthdate: Date) -> GrowthChartPoint? {
        guard let value = metric.tableValue(for: self) else { return nil }
        let ageMonths = WHOGrowthCurve.ageInMonths(birthdate: birthdate, date: date)
        guard ageMonths <= WHOGrowthCurve.maxAgeMonths else { return nil }
        return GrowthChartPoint(id: id, ageMonths: ageMonths, value: value)
    }

    /// "62nd percentile", from the exact WHO LMS tables for `metric` and
    /// `sex`. `nil` if `sex` is unknown, the entry has no value for
    /// `metric`, or this entry falls outside the WHO table's 0–24 month
    /// range.
    func percentileLabel(metric: WHOGrowthMetric, sex: ChildSex?, birthdate: Date) -> String? {
        guard let sex, let value = metric.tableValue(for: self) else { return nil }
        let ageMonths = WHOGrowthStandards.ageInMonths(birthdate: birthdate, date: date)
        guard let percentile = WHOGrowthStandards.percentile(sex: sex, metric: metric.whoMetric, ageMonths: ageMonths, value: value) else {
            return nil
        }
        return WHOGrowthStandards.percentileLabel(percentile)
    }
}
