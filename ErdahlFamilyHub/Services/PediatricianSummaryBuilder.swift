import Foundation

/// Report windows offered for the pediatrician PDF's feeding/diaper
/// section. Growth, vaccines, and doctor visits stay full-history in that
/// PDF (a pediatrician wants the whole chart), so this only scopes the new
/// feeding/diaper summary — see `SettingsKidsTrackingView`.
enum PediatricianReportPeriod: String, CaseIterable, Identifiable, Sendable {
    case last7Days
    case last30Days
    case last90Days
    case allTime

    var id: String { rawValue }

    var title: String {
        switch self {
        case .last7Days: "Last 7 days"
        case .last30Days: "Last 30 days"
        case .last90Days: "Last 90 days"
        case .allTime: "All logged history"
        }
    }

    /// `start == nil` means unbounded — every entry up to `end` counts.
    func interval(endingAt end: Date, calendar: Calendar) -> (start: Date?, end: Date) {
        switch self {
        case .allTime:
            return (nil, end)
        case .last7Days:
            return (calendar.date(byAdding: .day, value: -7, to: end), end)
        case .last30Days:
            return (calendar.date(byAdding: .day, value: -30, to: end), end)
        case .last90Days:
            return (calendar.date(byAdding: .day, value: -90, to: end), end)
        }
    }
}

/// Feeding counts and totals for the pediatrician PDF. A bottle or nursing
/// feed logged with no amount/duration is counted in `bottleFeeds`/
/// `breastFeeds` but kept out of the ounce/minute totals and out of
/// `*WithAmount`/`*WithDuration` — the total only ever reflects what was
/// actually recorded, never a quantity the app guessed at.
struct PediatricianFeedingSummary: Equatable, Sendable {
    var totalFeeds: Int
    var bottleFeeds: Int
    var breastFeeds: Int
    var solidFeeds: Int
    var bottleFeedsWithAmount: Int
    var bottleFeedsMissingAmount: Int
    var bottleTotalText: String?
    var breastFeedsWithDuration: Int
    var breastFeedsMissingDuration: Int
    var nursingTotalDurationText: String?

    static let empty = PediatricianFeedingSummary(
        totalFeeds: 0,
        bottleFeeds: 0,
        breastFeeds: 0,
        solidFeeds: 0,
        bottleFeedsWithAmount: 0,
        bottleFeedsMissingAmount: 0,
        bottleTotalText: nil,
        breastFeedsWithDuration: 0,
        breastFeedsMissingDuration: 0,
        nursingTotalDurationText: nil
    )

    var isEmpty: Bool { totalFeeds == 0 }
}

/// Diaper counts for the pediatrician PDF. Each `JackDiaperEvent` already
/// carries exactly one `JackDiaperKind`, so `wetOnly + dirtyOnly + both ==
/// total` always holds — a diaper logged as `.both` is counted once, here,
/// never added again into `wetOnly` or `dirtyOnly`. `dry` is tracked
/// separately and left out of `total`, matching the dashboard's
/// `diaperCount` (a dry check isn't a diaper change).
struct PediatricianDiaperSummary: Equatable, Sendable {
    var total: Int
    var wetOnly: Int
    var dirtyOnly: Int
    var both: Int
    var dry: Int

    static let empty = PediatricianDiaperSummary(total: 0, wetOnly: 0, dirtyOnly: 0, both: 0, dry: 0)

    var isEmpty: Bool { total == 0 && dry == 0 }
}

/// One diaper in the window that has an optional Huckleberry-style detail
/// set — used for the pediatrician PDF's "Stool details" entry list. A
/// diaper with no optional details (the common one-tap quick log) never
/// appears here.
struct PediatricianDiaperDetailEntry: Equatable, Sendable, Identifiable {
    var id: String
    var dateText: String
    var kindTitle: String
    var detailsText: String
    var note: String?
}

/// Rollup of the optional Huckleberry-style diaper details logged in a
/// window, for the pediatrician PDF's "Stool details" section. Built
/// separately from `PediatricianDiaperSummary` (which only ever counts
/// wet/dirty/both/dry) so a window with no optional details adds nothing
/// extra to the PDF.
struct PediatricianDiaperDetailSummary: Equatable, Sendable {
    var colorsLogged: [String]
    var consistenciesLogged: [String]
    var rashNotedCount: Int
    /// Whether a red, black, or white-or-gray stool color was logged in the
    /// window — when true, the PDF repeats the same gentle mention the
    /// editor shows for those colors.
    var includesPediatricianColorMention: Bool
    var entries: [PediatricianDiaperDetailEntry]

    static let empty = PediatricianDiaperDetailSummary(
        colorsLogged: [],
        consistenciesLogged: [],
        rashNotedCount: 0,
        includesPediatricianColorMention: false,
        entries: []
    )

    var isEmpty: Bool { entries.isEmpty }
}

enum PediatricianSummaryBuilder {
    /// Picks the unit to total bottles in: the explicit preferred-units
    /// setting if there is one, else the most recently logged bottle's
    /// unit, else a locale-based default — the same fallback order
    /// `JackSummary.preferredUnit`/`JackMonthlyRecap.displayUnit` use.
    static func displayUnit(preferredUnits: String? = nil, feeds: [JackFeedEvent], locale: Locale) -> VolumeUnit {
        if let parsed = VolumeUnit.parse(preferredUnits) { return parsed }
        if let latest = feeds.reversed().compactMap(\.bottleUnit).first { return latest }
        return locale.measurementSystem == .us ? .oz : .ml
    }

    static func feedingSummary(
        feeds: [JackFeedEvent],
        start: Date?,
        end: Date,
        unit: VolumeUnit
    ) -> PediatricianFeedingSummary {
        let windowed = feeds.filter { $0.start <= end && (start == nil || $0.start >= start!) }
        guard !windowed.isEmpty else { return .empty }

        let bottles = windowed.filter { $0.kind == .bottle }
        let breasts = windowed.filter { $0.kind == .breast }
        let solids = windowed.filter { $0.kind == .solids }

        var bottleTotal = 0.0
        var bottleCounted = 0
        for feed in bottles {
            guard let amount = feed.bottleAmount, amount.isFinite, amount >= 0, let source = feed.bottleUnit else { continue }
            bottleTotal += unit.amount(amount, convertedFrom: source)
            bottleCounted += 1
        }

        var nursingSeconds = 0.0
        var nursingCounted = 0
        for feed in breasts {
            let total = (feed.leftSeconds ?? 0) + (feed.rightSeconds ?? 0)
            guard total > 0, total.isFinite else { continue }
            nursingSeconds += total
            nursingCounted += 1
        }

        return PediatricianFeedingSummary(
            totalFeeds: windowed.count,
            bottleFeeds: bottles.count,
            breastFeeds: breasts.count,
            solidFeeds: solids.count,
            bottleFeedsWithAmount: bottleCounted,
            bottleFeedsMissingAmount: bottles.count - bottleCounted,
            bottleTotalText: bottleCounted > 0 ? VolumeText.bothUnits(bottleTotal, unit: unit) : nil,
            breastFeedsWithDuration: nursingCounted,
            breastFeedsMissingDuration: breasts.count - nursingCounted,
            nursingTotalDurationText: nursingCounted > 0 ? durationText(nursingSeconds) : nil
        )
    }

    static func diaperSummary(diapers: [JackDiaperEvent], start: Date?, end: Date) -> PediatricianDiaperSummary {
        let windowed = diapers.filter { $0.start <= end && (start == nil || $0.start >= start!) }
        guard !windowed.isEmpty else { return .empty }

        var wet = 0, dirty = 0, both = 0, dry = 0
        for diaper in windowed {
            switch diaper.kind {
            case .pee: wet += 1
            case .poo: dirty += 1
            case .both: both += 1
            case .dry: dry += 1
            }
        }
        // `total` matches the dashboard's `diaperCount` — wet + dirty +
        // both, not counting dry checks as a diaper change.
        return PediatricianDiaperSummary(total: wet + dirty + both, wetOnly: wet, dirtyOnly: dirty, both: both, dry: dry)
    }

    /// Optional-details rollup for the window, or `.empty` when nothing in
    /// the window has a color, consistency, amount, rash note, or note set
    /// — a window of only plain quick logs adds nothing to the PDF.
    static func diaperDetailSummary(diapers: [JackDiaperEvent], start: Date?, end: Date) -> PediatricianDiaperDetailSummary {
        let windowed = diapers
            .filter { $0.start <= end && (start == nil || $0.start >= start!) && $0.hasAnyDetails }
            .sorted { $0.start < $1.start }
        guard !windowed.isEmpty else { return .empty }

        var colors: [DiaperStoolColor] = []
        var consistencies: [DiaperStoolConsistency] = []
        var rashCount = 0
        var includesPediatricianColorMention = false

        for diaper in windowed {
            if let color = diaper.stoolColor {
                if !colors.contains(color) { colors.append(color) }
                if color.isPediatricianFlag { includesPediatricianColorMention = true }
            }
            if let consistency = diaper.consistency, !consistencies.contains(consistency) {
                consistencies.append(consistency)
            }
            if diaper.hasRash == true { rashCount += 1 }
        }

        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .short
        dateFormatter.timeStyle = .short

        let entries = windowed.map { diaper in
            PediatricianDiaperDetailEntry(
                id: diaper.id,
                dateText: dateFormatter.string(from: diaper.start),
                kindTitle: diaperKindTitle(diaper.kind),
                detailsText: diaper.compactDetailsText ?? "—",
                note: diaper.note?.nilIfBlank
            )
        }

        return PediatricianDiaperDetailSummary(
            colorsLogged: colors.map(\.title),
            consistenciesLogged: consistencies.map(\.title),
            rashNotedCount: rashCount,
            includesPediatricianColorMention: includesPediatricianColorMention,
            entries: entries
        )
    }

    /// Wet / Dirty / Both / Dry — same wording as the PDF's "Diapers by
    /// type" chart, not `JackDiaperKind.title` ("Pee"/"Poo"), so the
    /// detail list and the counts section agree.
    private static func diaperKindTitle(_ kind: JackDiaperKind) -> String {
        switch kind {
        case .pee: "Wet"
        case .poo: "Dirty"
        case .both: "Both"
        case .dry: "Dry"
        }
    }

    /// "1 hr 20 min" style, for the nursing total — distinct from
    /// `JackSummary`'s feed-title duration since this is a sum across many
    /// feeds, not one feed's length.
    private static func durationText(_ seconds: Double) -> String {
        let minutes = max(0, Int((seconds / 60).rounded()))
        let hours = minutes / 60
        let remain = minutes % 60
        if hours == 0 { return "\(remain) min" }
        if remain == 0 { return "\(hours) hr" }
        return "\(hours) hr \(remain) min"
    }
}

/// File names for the exported PDFs. The kid's name goes in the name, so
/// anything that isn't safe in a single path component (a "/" or ":" in a
/// nickname, a leading dot) is replaced — otherwise the write lands in a
/// folder that doesn't exist and the export silently produces nothing.
enum ExportFileName {
    static func pdf(kidName: String, suffix: String) -> String {
        let unsafe = CharacterSet(charactersIn: "/\\:").union(.whitespacesAndNewlines).union(.controlCharacters)
        var name = kidName.unicodeScalars.map { unsafe.contains($0) ? "-" : String($0) }.joined()
        while name.hasPrefix(".") { name.removeFirst() }
        return "BrightDoor-\(name.isEmpty ? "Kid" : name)-\(suffix).pdf"
    }
}
