import Foundation

/// One growth check for a child: a date plus whichever measurements were taken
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
        // A junk value already stored (or synced from an older build)
        // must never trap in `Int(...)` every time the chart renders.
        guard ounces.isFinite, abs(ounces) < 1_000_000 else { return "—" }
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

extension GrowthEntry {
    /// This entry's chart point for `metric`, with age in months from `birthdate`.
    /// `nil` if the entry has no value for `metric` or falls outside the
    /// chart's 0–24 month range.
    func chartPoint(metric: WHOGrowthMetric, birthdate: Date) -> GrowthChartPoint? {
        guard let value = metric.tableValue(for: self) else { return nil }
        let ageMonths = WHOGrowthStandards.ageInMonths(birthdate: birthdate, date: date)
        guard ageMonths <= WHOGrowthStandards.maxAgeMonths else { return nil }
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
