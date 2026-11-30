import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// WHO Child Growth Standards (2006) LMS reference tables for
/// weight-for-age, length-for-age, and head-circumference-for-age, 0–24
/// months, by sex — the published `L`, `M`, `S` parameters, not a rounded
/// approximation. `GrowthSection` uses this for the exact percentile shown
/// next to each measurement; the pediatrician PDF uses it the same way.
/// Values transcribed from the WHO-published LMS data (as distributed by
/// CDC/NCHS, WHO-*-for-age-Percentiles.csv). General guidance only, not
/// medical advice.
enum WHOGrowthStandards {
    struct LMS: Equatable, Sendable {
        var l: Double
        var m: Double
        var s: Double
    }

    enum Metric: Sendable {
        case weight
        case length
        case headCircumference
    }

    static let maxAgeMonths: Double = 24

    /// Fractional months between `birthdate` and `date`, clamped to zero.
    static func ageInMonths(birthdate: Date, date: Date) -> Double {
        let days = date.timeIntervalSince(birthdate) / 86400
        return max(0, days / 30.4368)
    }

    /// `L`, `M`, `S` at `ageMonths`, linearly interpolated between the two
    /// bracketing whole-month rows. `nil` outside the 0...24 month range
    /// the WHO table covers.
    static func lms(sex: ChildSex, metric: Metric, ageMonths: Double) -> LMS? {
        guard ageMonths >= 0, ageMonths <= maxAgeMonths else { return nil }
        let rows = table(sex: sex, metric: metric)
        let lowIndex = Int(ageMonths.rounded(.down))
        let highIndex = min(lowIndex + 1, rows.count - 1)
        let low = rows[lowIndex]
        let high = rows[highIndex]
        let fraction = ageMonths - Double(lowIndex)
        return LMS(
            l: low.l + (high.l - low.l) * fraction,
            m: low.m + (high.m - low.m) * fraction,
            s: low.s + (high.s - low.s) * fraction
        )
    }

    /// The standard LMS z-score: `((X/M)^L - 1) / (L*S)`, or `ln(X/M)/S`
    /// when `L` is (effectively) zero.
    static func zScore(value: Double, lms: LMS) -> Double {
        if abs(lms.l) < 1e-9 {
            return log(value / lms.m) / lms.s
        }
        return (pow(value / lms.m, lms.l) - 1) / (lms.l * lms.s)
    }

    /// Standard normal cumulative distribution function, via `erf`.
    static func normalCDF(_ z: Double) -> Double {
        0.5 * (1 + erf(z / 2.0.squareRoot()))
    }

    /// Percentile rank (0...100) for `value` at `ageMonths`, for `sex` and
    /// `metric`. `nil` outside the 0...24 month range the WHO table covers.
    static func percentile(sex: ChildSex, metric: Metric, ageMonths: Double, value: Double) -> Double? {
        guard let lms = lms(sex: sex, metric: metric, ageMonths: ageMonths) else { return nil }
        return normalCDF(zScore(value: value, lms: lms)) * 100
    }

    /// "62nd percentile", clamped to "<1st percentile" / ">99th percentile"
    /// at the tails rather than printing a near-0 or near-100 number.
    static func percentileLabel(_ percentile: Double) -> String {
        // NaN (a zero/negative measurement through the LMS power) would
        // fall through both comparisons and trap in `Int(...)`.
        guard percentile.isFinite else { return "—" }
        if percentile < 1 { return "<1st percentile" }
        if percentile > 99 { return ">99th percentile" }
        return "\(ordinal(Int(percentile.rounded()))) percentile"
    }

    /// The five percentiles `GrowthSection`'s chart bands draw, and their
    /// fixed z-scores (the inverse normal CDF at each one) — enough to
    /// generate an accurate, sex-specific chart curve from the LMS table
    /// without needing a general inverse-CDF solver.
    static let chartPercentiles: [Int] = [3, 15, 50, 85, 97]
    private static let chartZScores: [Int: Double] = [
        3: -1.880794, 15: -1.036433, 50: 0, 85: 1.036433, 97: 1.880794
    ]

    /// The value at a fixed chart percentile, for drawing WHO reference
    /// curves. `nil` outside 0...24 months, or for a percentile not in
    /// `chartPercentiles`.
    static func chartValue(sex: ChildSex, metric: Metric, ageMonths: Double, percentile: Int) -> Double? {
        guard let lms = lms(sex: sex, metric: metric, ageMonths: ageMonths), let z = chartZScores[percentile] else {
            return nil
        }
        if abs(lms.l) < 1e-9 {
            return lms.m * exp(lms.s * z)
        }
        return lms.m * pow(1 + lms.l * lms.s * z, 1 / lms.l)
    }

    /// Cached rather than built per call — `percentileLabel` runs once per
    /// measurement row every time `GrowthSection` renders.
    private static let ordinalFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.numberStyle = .ordinal
        return formatter
    }()

    private static func ordinal(_ value: Int) -> String {
        ordinalFormatter.string(from: NSNumber(value: value)) ?? "\(value)th"
    }

    private static func table(sex: ChildSex, metric: Metric) -> [LMS] {
        switch (sex, metric) {
        case (.male, .weight): boysWeight
        case (.female, .weight): girlsWeight
        case (.male, .length): boysLength
        case (.female, .length): girlsLength
        case (.male, .headCircumference): boysHead
        case (.female, .headCircumference): girlsHead
        }
    }

    // MARK: - LMS tables, one row per whole month 0...24

    /// Weight-for-age, boys, kilograms.
    private static let boysWeight: [LMS] = [
        LMS(l: 0.3487, m: 3.3464, s: 0.14602),
        LMS(l: 0.2297, m: 4.4709, s: 0.13395),
        LMS(l: 0.197, m: 5.5675, s: 0.12385),
        LMS(l: 0.1738, m: 6.3762, s: 0.11727),
        LMS(l: 0.1553, m: 7.0023, s: 0.11316),
        LMS(l: 0.1395, m: 7.5105, s: 0.1108),
        LMS(l: 0.1257, m: 7.934, s: 0.10958),
        LMS(l: 0.1134, m: 8.297, s: 0.10902),
        LMS(l: 0.1021, m: 8.6151, s: 0.10882),
        LMS(l: 0.0917, m: 8.9014, s: 0.10881),
        LMS(l: 0.082, m: 9.1649, s: 0.10891),
        LMS(l: 0.073, m: 9.4122, s: 0.10906),
        LMS(l: 0.0644, m: 9.6479, s: 0.10925),
        LMS(l: 0.0563, m: 9.8749, s: 0.10949),
        LMS(l: 0.0487, m: 10.0953, s: 0.10976),
        LMS(l: 0.0413, m: 10.3108, s: 0.11007),
        LMS(l: 0.0343, m: 10.5228, s: 0.11041),
        LMS(l: 0.0275, m: 10.7319, s: 0.11079),
        LMS(l: 0.0211, m: 10.9385, s: 0.11119),
        LMS(l: 0.0148, m: 11.143, s: 0.11164),
        LMS(l: 0.0087, m: 11.3462, s: 0.11211),
        LMS(l: 0.0029, m: 11.5486, s: 0.11261),
        LMS(l: -0.0028, m: 11.7504, s: 0.11314),
        LMS(l: -0.0083, m: 11.9514, s: 0.11369),
        LMS(l: -0.0137, m: 12.1515, s: 0.11426)
    ]

    /// Weight-for-age, girls, kilograms.
    private static let girlsWeight: [LMS] = [
        LMS(l: 0.3809, m: 3.2322, s: 0.14171),
        LMS(l: 0.1714, m: 4.1873, s: 0.13724),
        LMS(l: 0.0962, m: 5.1282, s: 0.13),
        LMS(l: 0.0402, m: 5.8458, s: 0.12619),
        LMS(l: -0.005, m: 6.4237, s: 0.12402),
        LMS(l: -0.043, m: 6.8985, s: 0.12274),
        LMS(l: -0.0756, m: 7.297, s: 0.12204),
        LMS(l: -0.1039, m: 7.6422, s: 0.12178),
        LMS(l: -0.1288, m: 7.9487, s: 0.12181),
        LMS(l: -0.1507, m: 8.2254, s: 0.12199),
        LMS(l: -0.17, m: 8.48, s: 0.12223),
        LMS(l: -0.1872, m: 8.7192, s: 0.12247),
        LMS(l: -0.2024, m: 8.9481, s: 0.12268),
        LMS(l: -0.2158, m: 9.1699, s: 0.12283),
        LMS(l: -0.2278, m: 9.387, s: 0.12294),
        LMS(l: -0.2384, m: 9.6008, s: 0.12299),
        LMS(l: -0.2478, m: 9.8124, s: 0.12303),
        LMS(l: -0.2562, m: 10.0226, s: 0.12306),
        LMS(l: -0.2637, m: 10.2315, s: 0.12309),
        LMS(l: -0.2703, m: 10.4393, s: 0.12315),
        LMS(l: -0.2762, m: 10.6464, s: 0.12323),
        LMS(l: -0.2815, m: 10.8534, s: 0.12335),
        LMS(l: -0.2862, m: 11.0608, s: 0.1235),
        LMS(l: -0.2903, m: 11.2688, s: 0.12369),
        LMS(l: -0.2941, m: 11.4775, s: 0.1239)
    ]

    /// Length-for-age, boys, centimeters. `L` is fixed at 1 for length/
    /// head-circumference-for-age in the WHO standard.
    private static let boysLength: [LMS] = [
        LMS(l: 1, m: 49.8842, s: 0.03795),
        LMS(l: 1, m: 54.7244, s: 0.03557),
        LMS(l: 1, m: 58.4249, s: 0.03424),
        LMS(l: 1, m: 61.4292, s: 0.03328),
        LMS(l: 1, m: 63.886, s: 0.03257),
        LMS(l: 1, m: 65.9026, s: 0.03204),
        LMS(l: 1, m: 67.6236, s: 0.03165),
        LMS(l: 1, m: 69.1645, s: 0.03139),
        LMS(l: 1, m: 70.5994, s: 0.03124),
        LMS(l: 1, m: 71.9687, s: 0.03117),
        LMS(l: 1, m: 73.2812, s: 0.03118),
        LMS(l: 1, m: 74.5388, s: 0.03125),
        LMS(l: 1, m: 75.7488, s: 0.03137),
        LMS(l: 1, m: 76.9186, s: 0.03154),
        LMS(l: 1, m: 78.0497, s: 0.03174),
        LMS(l: 1, m: 79.1458, s: 0.03197),
        LMS(l: 1, m: 80.2113, s: 0.03222),
        LMS(l: 1, m: 81.2487, s: 0.0325),
        LMS(l: 1, m: 82.2587, s: 0.03279),
        LMS(l: 1, m: 83.2418, s: 0.0331),
        LMS(l: 1, m: 84.1996, s: 0.03342),
        LMS(l: 1, m: 85.1348, s: 0.03376),
        LMS(l: 1, m: 86.0477, s: 0.0341),
        LMS(l: 1, m: 86.941, s: 0.03445),
        LMS(l: 1, m: 87.8161, s: 0.03479)
    ]

    /// Length-for-age, girls, centimeters.
    private static let girlsLength: [LMS] = [
        LMS(l: 1, m: 49.1477, s: 0.0379),
        LMS(l: 1, m: 53.6872, s: 0.0364),
        LMS(l: 1, m: 57.0673, s: 0.03568),
        LMS(l: 1, m: 59.8029, s: 0.0352),
        LMS(l: 1, m: 62.0899, s: 0.03486),
        LMS(l: 1, m: 64.0301, s: 0.03463),
        LMS(l: 1, m: 65.7311, s: 0.03448),
        LMS(l: 1, m: 67.2873, s: 0.03441),
        LMS(l: 1, m: 68.7498, s: 0.0344),
        LMS(l: 1, m: 70.1435, s: 0.03444),
        LMS(l: 1, m: 71.4818, s: 0.03452),
        LMS(l: 1, m: 72.771, s: 0.03464),
        LMS(l: 1, m: 74.015, s: 0.03479),
        LMS(l: 1, m: 75.2176, s: 0.03496),
        LMS(l: 1, m: 76.3817, s: 0.03514),
        LMS(l: 1, m: 77.5099, s: 0.03534),
        LMS(l: 1, m: 78.6055, s: 0.03555),
        LMS(l: 1, m: 79.671, s: 0.03576),
        LMS(l: 1, m: 80.7079, s: 0.03598),
        LMS(l: 1, m: 81.7182, s: 0.0362),
        LMS(l: 1, m: 82.7036, s: 0.03643),
        LMS(l: 1, m: 83.6654, s: 0.03666),
        LMS(l: 1, m: 84.604, s: 0.03688),
        LMS(l: 1, m: 85.5202, s: 0.03711),
        LMS(l: 1, m: 86.4153, s: 0.03734)
    ]

    /// Head-circumference-for-age, boys, centimeters.
    private static let boysHead: [LMS] = [
        LMS(l: 1, m: 34.4618, s: 0.03686),
        LMS(l: 1, m: 37.2759, s: 0.03133),
        LMS(l: 1, m: 39.1285, s: 0.02997),
        LMS(l: 1, m: 40.5135, s: 0.02918),
        LMS(l: 1, m: 41.6317, s: 0.02868),
        LMS(l: 1, m: 42.5576, s: 0.02837),
        LMS(l: 1, m: 43.3306, s: 0.02817),
        LMS(l: 1, m: 43.9803, s: 0.02804),
        LMS(l: 1, m: 44.53, s: 0.02796),
        LMS(l: 1, m: 44.9998, s: 0.02792),
        LMS(l: 1, m: 45.4051, s: 0.0279),
        LMS(l: 1, m: 45.7573, s: 0.02789),
        LMS(l: 1, m: 46.0661, s: 0.02789),
        LMS(l: 1, m: 46.3395, s: 0.02789),
        LMS(l: 1, m: 46.5844, s: 0.02791),
        LMS(l: 1, m: 46.806, s: 0.02792),
        LMS(l: 1, m: 47.0088, s: 0.02795),
        LMS(l: 1, m: 47.1962, s: 0.02797),
        LMS(l: 1, m: 47.3711, s: 0.028),
        LMS(l: 1, m: 47.5357, s: 0.02803),
        LMS(l: 1, m: 47.6919, s: 0.02806),
        LMS(l: 1, m: 47.8408, s: 0.0281),
        LMS(l: 1, m: 47.9833, s: 0.02813),
        LMS(l: 1, m: 48.1201, s: 0.02817),
        LMS(l: 1, m: 48.2515, s: 0.02821)
    ]

    /// Head-circumference-for-age, girls, centimeters.
    private static let girlsHead: [LMS] = [
        LMS(l: 1, m: 33.8787, s: 0.03496),
        LMS(l: 1, m: 36.5463, s: 0.0321),
        LMS(l: 1, m: 38.2521, s: 0.03168),
        LMS(l: 1, m: 39.5328, s: 0.0314),
        LMS(l: 1, m: 40.5817, s: 0.03119),
        LMS(l: 1, m: 41.459, s: 0.03102),
        LMS(l: 1, m: 42.1995, s: 0.03087),
        LMS(l: 1, m: 42.829, s: 0.03075),
        LMS(l: 1, m: 43.3671, s: 0.03063),
        LMS(l: 1, m: 43.83, s: 0.03053),
        LMS(l: 1, m: 44.2319, s: 0.03044),
        LMS(l: 1, m: 44.5844, s: 0.03035),
        LMS(l: 1, m: 44.8965, s: 0.03027),
        LMS(l: 1, m: 45.1752, s: 0.03019),
        LMS(l: 1, m: 45.4265, s: 0.03012),
        LMS(l: 1, m: 45.6551, s: 0.03006),
        LMS(l: 1, m: 45.865, s: 0.02999),
        LMS(l: 1, m: 46.0598, s: 0.02993),
        LMS(l: 1, m: 46.2424, s: 0.02987),
        LMS(l: 1, m: 46.4152, s: 0.02982),
        LMS(l: 1, m: 46.5801, s: 0.02977),
        LMS(l: 1, m: 46.7384, s: 0.02972),
        LMS(l: 1, m: 46.8913, s: 0.02967),
        LMS(l: 1, m: 47.0391, s: 0.02962),
        LMS(l: 1, m: 47.1822, s: 0.02957)
    ]
}
