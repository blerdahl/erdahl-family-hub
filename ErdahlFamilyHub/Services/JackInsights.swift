import Foundation

enum JackTrendDirection: Equatable, Sendable {
    case up
    case down
    case flat

    var symbolName: String {
        switch self {
        case .up: "arrow.up.right"
        case .down: "arrow.down.right"
        case .flat: "arrow.right"
        }
    }
}

struct JackTrend: Equatable, Sendable {
    var title: String
    var direction: JackTrendDirection
    var detailText: String
}

/// `projectedText` is today's bottle total so far; `averageText` is the
/// prior days' usual total by this same clock time — see
/// `JackInsightsData.milkProjection`.
struct JackMilkProjection: Equatable, Sendable {
    var projectedText: String
    var averageText: String
}

struct JackUpcomingVisit: Equatable, Sendable {
    var title: String
    var dateText: String
    var vaccines: [String]
}

/// The CDC's "Learn the Signs. Act Early." developmental domains, used to
/// pick a consistent icon and color for each checkpoint item.
enum MilestoneDomain: String, Equatable, Hashable, Sendable {
    case motor
    case social
    case language
    case cognitive
    case health

    var symbolName: String {
        switch self {
        case .motor: "figure.walk"
        case .social: "face.smiling.fill"
        case .language: "bubble.left.and.bubble.right.fill"
        case .cognitive: "brain.head.profile"
        case .health: "heart.text.square.fill"
        }
    }
}

struct JackMilestoneGuideItem: Equatable, Hashable, Sendable {
    var domain: MilestoneDomain
    var text: String
}

/// "Looking ahead" card for the Kids tab: a same-pace projection for today,
/// short trend arrows, and two static, general-guidance references
/// (developmental checkpoints and the well-child visit schedule). None of
/// this is medical advice, and all of it is computed on-device from the
/// feed/sleep history already loaded for the dashboard.
struct JackInsightsData: Equatable, Sendable {
    var milkProjection: JackMilkProjection?
    var trends: [JackTrend]
    var milestoneAgeLabel: String
    var upcomingMilestones: [JackMilestoneGuideItem]
    var nextVisit: JackUpcomingVisit?

    /// `nil` when the child's birthdate hasn't been recorded yet — the
    /// milestone checkpoint and well-child visit are both age-based, so
    /// they're simply left empty/`nil` rather than guessed from any stand-in
    /// date. `MissingBirthdayPrompt` is what asks for the real one.
    static func make(
        birthdate: Date?,
        dashboard: JackDashboardData,
        feeds: [JackFeedEvent],
        now: Date,
        calendar: Calendar
    ) -> JackInsightsData {
        let checkpoint = birthdate.map { bd in
            JackMilestoneGuide.upcoming(forAgeInMonths: ageInMonths(birthdate: bd, now: now, calendar: calendar))
        }
        return JackInsightsData(
            milkProjection: milkProjection(dashboard: dashboard, feeds: feeds, now: now, calendar: calendar),
            trends: trends(dashboard),
            milestoneAgeLabel: checkpoint?.ageLabel ?? "",
            upcomingMilestones: checkpoint?.items ?? [],
            nextVisit: birthdate.flatMap { JackWellChildSchedule.nextVisit(birthdate: $0, now: now, calendar: calendar) }
        )
    }

    /// Today's bottle total so far, compared against prior *completed*
    /// days' totals by that same clock time — not a full-day extrapolation,
    /// since a single early feed shouldn't read as "on pace" for a whole
    /// day's worth of bottles. Hidden before about 6 AM (too little of the
    /// day has happened to mean anything yet) and when there are fewer than
    /// 2 prior days with any bottle history to compare against.
    private static func milkProjection(
        dashboard: JackDashboardData,
        feeds: [JackFeedEvent],
        now: Date,
        calendar: Calendar
    ) -> JackMilkProjection? {
        guard dashboard.showsMilk, let unit = dashboard.milkUnit else { return nil }
        guard calendar.component(.hour, from: now) >= 6 else { return nil }

        let today = calendar.startOfDay(for: now)
        let priorDayStarts = dashboard.days
            .filter { $0.milk > 0 && !calendar.isDate($0.start, inSameDayAs: today) }
            .map(\.start)
        guard priorDayStarts.count >= 2 else { return nil }

        let nowFraction = clockFraction(now, calendar: calendar)
        let todaysFeeds = feeds.filter { calendar.isDate($0.start, inSameDayAs: today) }
        let todaysSoFar = bottleTotal(todaysFeeds, upToClockFraction: nowFraction, unit: unit, calendar: calendar)

        let priorTotals = priorDayStarts.map { dayStart in
            let dayFeeds = feeds.filter { calendar.isDate($0.start, inSameDayAs: dayStart) }
            return bottleTotal(dayFeeds, upToClockFraction: nowFraction, unit: unit, calendar: calendar)
        }
        let average = priorTotals.reduce(0, +) / Double(priorTotals.count)

        return JackMilkProjection(
            projectedText: VolumeText.string(todaysSoFar, unit: unit, maximumFractionDigits: 1),
            averageText: VolumeText.string(average, unit: unit, maximumFractionDigits: 1)
        )
    }

    /// Hour-of-day as a `0...24` fraction, read from `calendar`'s wall-clock
    /// components rather than elapsed seconds, so two instants on different
    /// calendar days with the same displayed clock time compare as equal
    /// even across a DST transition.
    private static func clockFraction(_ date: Date, calendar: Calendar) -> Double {
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let second = calendar.component(.second, from: date)
        return Double(hour) + Double(minute) / 60 + Double(second) / 3600
    }

    /// Sum of `feeds`' bottle amounts (in `unit`) for the ones that happened
    /// at or before `upToClockFraction` on their own day — the same-time-of-
    /// day cutoff `milkProjection` compares today against prior days with.
    private static func bottleTotal(_ feeds: [JackFeedEvent], upToClockFraction: Double, unit: VolumeUnit, calendar: Calendar) -> Double {
        var total = 0.0
        for feed in feeds {
            guard feed.kind == .bottle, let amount = feed.bottleAmount, amount.isFinite, amount >= 0, let source = feed.bottleUnit else { continue }
            guard clockFraction(feed.start, calendar: calendar) <= upToClockFraction else { continue }
            total += unit.amount(amount, convertedFrom: source)
        }
        return total
    }

    /// The dashboard only keeps seven days on-device, so "last 3 days" is
    /// compared against the earlier four rather than a full prior week.
    /// Today is dropped first — it's still in progress, so it isn't a
    /// "completed day" to average into either bucket.
    private static func trends(_ dashboard: JackDashboardData) -> [JackTrend] {
        let completedDays = Array(dashboard.days.dropLast())
        guard completedDays.count >= 4 else { return [] }
        let recent = Array(completedDays.suffix(3))
        let earlier = Array(completedDays.dropLast(3))
        return [
            trend(
                title: "Feeds/day",
                recent: recent.map { Double($0.feedCount) },
                earlier: earlier.map { Double($0.feedCount) }
            ),
            trend(
                title: "Sleep",
                recent: recent.map(\.sleepMinutes),
                earlier: earlier.map(\.sleepMinutes),
                isDuration: true
            ),
            trend(
                title: "Diapers",
                recent: recent.map { Double($0.diaperCount) },
                earlier: earlier.map { Double($0.diaperCount) }
            )
        ]
    }

    private static func trend(title: String, recent: [Double], earlier: [Double], isDuration: Bool = false) -> JackTrend {
        let recentAverage = average(recent)
        let earlierAverage = average(earlier)
        let direction = direction(recent: recentAverage, earlier: earlierAverage)
        let detail: String
        if isDuration {
            detail = "\(durationLabel(recentAverage))/day vs \(durationLabel(earlierAverage))/day earlier"
        } else {
            detail = "\(oneDecimal(recentAverage))/day vs \(oneDecimal(earlierAverage))/day earlier"
        }
        return JackTrend(title: title, direction: direction, detailText: detail)
    }

    /// Mean of only the days that actually logged this metric — a day with
    /// nothing logged is excluded rather than averaged in as a zero, so a
    /// sparse week doesn't read as the pace dropping to near-nothing.
    private static func average(_ values: [Double]) -> Double {
        let logged = values.filter { $0 > 0 }
        guard !logged.isEmpty else { return 0 }
        return logged.reduce(0, +) / Double(logged.count)
    }

    /// A flat 15% band keeps ordinary day-to-day noise from flipping the arrow.
    private static func direction(recent: Double, earlier: Double) -> JackTrendDirection {
        guard earlier > 0.01 else {
            return recent > 0.01 ? .up : .flat
        }
        let change = (recent - earlier) / earlier
        if change >= 0.15 { return .up }
        if change <= -0.15 { return .down }
        return .flat
    }

    private static func oneDecimal(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    private static func durationLabel(_ minutes: Double) -> String {
        let total = Int(minutes.rounded())
        let hours = total / 60
        let remain = total % 60
        if hours == 0 { return "\(remain)m" }
        if remain == 0 { return "\(hours)h" }
        return "\(hours)h \(remain)m"
    }

    static func ageInMonths(birthdate: Date, now: Date, calendar: Calendar) -> Int {
        let birthDay = calendar.startOfDay(for: birthdate)
        let today = calendar.startOfDay(for: now)
        guard birthDay <= today else { return 0 }
        return max(0, calendar.dateComponents([.month], from: birthDay, to: today).month ?? 0)
    }
}

/// Condensed, general-guidance checkpoints adapted from the CDC's
/// "Learn the Signs. Act Early." milestone checklists. Not exhaustive, and
/// not a substitute for a pediatrician's assessment.
enum JackMilestoneGuide {
    struct Checkpoint {
        var ageInMonths: Int
        var ageLabel: String
        var items: [JackMilestoneGuideItem]
    }

    static let checkpoints: [Checkpoint] = [
        Checkpoint(ageInMonths: 2, ageLabel: "2 months", items: [
            JackMilestoneGuideItem(domain: .social, text: "Calms down when spoken to or picked up"),
            JackMilestoneGuideItem(domain: .social, text: "Smiles when you talk to or smile at them"),
            JackMilestoneGuideItem(domain: .motor, text: "Holds head up during tummy time")
        ]),
        Checkpoint(ageInMonths: 4, ageLabel: "4 months", items: [
            JackMilestoneGuideItem(domain: .social, text: "Smiles on their own to get your attention"),
            JackMilestoneGuideItem(domain: .motor, text: "Holds head steady without support"),
            JackMilestoneGuideItem(domain: .motor, text: "Pushes up onto elbows during tummy time")
        ]),
        Checkpoint(ageInMonths: 6, ageLabel: "6 months", items: [
            JackMilestoneGuideItem(domain: .social, text: "Smiles or laughs when you play peek-a-boo"),
            JackMilestoneGuideItem(domain: .language, text: "Takes turns making sounds with you"),
            JackMilestoneGuideItem(domain: .motor, text: "Rolls from tummy to back")
        ]),
        Checkpoint(ageInMonths: 9, ageLabel: "9 months", items: [
            JackMilestoneGuideItem(domain: .social, text: "Looks when you call their name"),
            JackMilestoneGuideItem(domain: .language, text: "Makes sounds like \u{201c}mamamama\u{201d} and \u{201c}bababa\u{201d}"),
            JackMilestoneGuideItem(domain: .motor, text: "Sits without support")
        ]),
        Checkpoint(ageInMonths: 12, ageLabel: "12 months", items: [
            JackMilestoneGuideItem(domain: .social, text: "Waves bye-bye"),
            JackMilestoneGuideItem(domain: .language, text: "Calls a parent \u{201c}mama\u{201d} or \u{201c}dada\u{201d} or another special name"),
            JackMilestoneGuideItem(domain: .motor, text: "Pulls up to stand, holding onto furniture")
        ]),
        Checkpoint(ageInMonths: 15, ageLabel: "15 months", items: [
            JackMilestoneGuideItem(domain: .language, text: "Tries to say one or two words besides \u{201c}mama\u{201d} or \u{201c}dada\u{201d}"),
            JackMilestoneGuideItem(domain: .cognitive, text: "Tries to use things the right way, like a cup or phone"),
            JackMilestoneGuideItem(domain: .motor, text: "Takes a few steps on their own")
        ]),
        Checkpoint(ageInMonths: 18, ageLabel: "18 months", items: [
            JackMilestoneGuideItem(domain: .social, text: "Points to show you something interesting"),
            JackMilestoneGuideItem(domain: .motor, text: "Walks without holding onto anything"),
            JackMilestoneGuideItem(domain: .cognitive, text: "Tries to use a spoon")
        ]),
        Checkpoint(ageInMonths: 24, ageLabel: "2 years", items: [
            JackMilestoneGuideItem(domain: .language, text: "Points to things in a book when asked"),
            JackMilestoneGuideItem(domain: .language, text: "Says at least two words together"),
            JackMilestoneGuideItem(domain: .motor, text: "Kicks a ball")
        ])
    ]

    /// The first checkpoint at or after the current age, so the card always
    /// shows what to watch for next rather than milestones already passed.
    static func upcoming(forAgeInMonths months: Int) -> Checkpoint {
        checkpoints.first { $0.ageInMonths >= months } ?? checkpoints[checkpoints.count - 1]
    }
}

/// Condensed, general-guidance AAP well-child visit schedule and the CDC
/// vaccines typically due at each one. Confirm timing and vaccines with
/// a pediatrician — this is not medical advice.
enum JackWellChildSchedule {
    struct Visit {
        var title: String
        var vaccines: [String]
        var due: (Date, Calendar) -> Date?
    }

    static let visits: [Visit] = [
        Visit(
            title: "3\u{2013}5 day visit",
            vaccines: ["Hepatitis B (if not given at birth)"],
            due: { birth, calendar in calendar.date(byAdding: .day, value: 4, to: birth) }
        ),
        Visit(
            title: "1 month visit",
            vaccines: ["Hepatitis B (dose 2)"],
            due: { birth, calendar in calendar.date(byAdding: .month, value: 1, to: birth) }
        ),
        Visit(
            title: "2 month visit",
            vaccines: ["DTaP", "Hib", "Polio (IPV)", "Pneumococcal (PCV)", "Rotavirus"],
            due: { birth, calendar in calendar.date(byAdding: .month, value: 2, to: birth) }
        ),
        Visit(
            title: "4 month visit",
            vaccines: ["DTaP", "Hib", "Polio (IPV)", "Pneumococcal (PCV)", "Rotavirus"],
            due: { birth, calendar in calendar.date(byAdding: .month, value: 4, to: birth) }
        ),
        Visit(
            title: "6 month visit",
            vaccines: ["DTaP", "Hib (depends on brand)", "Polio (IPV)", "Pneumococcal (PCV)", "Rotavirus (depends on brand)", "Hepatitis B (dose 3, by 18 months)", "Influenza (seasonal, 6mo+)"],
            due: { birth, calendar in calendar.date(byAdding: .month, value: 6, to: birth) }
        ),
        Visit(
            title: "9 month visit",
            vaccines: [],
            due: { birth, calendar in calendar.date(byAdding: .month, value: 9, to: birth) }
        ),
        Visit(
            title: "12 month visit",
            vaccines: ["MMR", "Varicella", "Hepatitis A", "Pneumococcal (PCV) booster", "Hib booster"],
            due: { birth, calendar in calendar.date(byAdding: .month, value: 12, to: birth) }
        ),
        Visit(
            title: "15 month visit",
            vaccines: ["DTaP booster"],
            due: { birth, calendar in calendar.date(byAdding: .month, value: 15, to: birth) }
        ),
        Visit(
            title: "18 month visit",
            vaccines: ["Hepatitis A (2nd dose)"],
            due: { birth, calendar in calendar.date(byAdding: .month, value: 18, to: birth) }
        ),
        Visit(
            title: "24 month visit",
            vaccines: [],
            due: { birth, calendar in calendar.date(byAdding: .month, value: 24, to: birth) }
        ),
        Visit(
            title: "30 month visit",
            vaccines: [],
            due: { birth, calendar in calendar.date(byAdding: .month, value: 30, to: birth) }
        )
    ]

    static func nextVisit(birthdate: Date, now: Date, calendar: Calendar) -> JackUpcomingVisit? {
        let today = calendar.startOfDay(for: now)
        for visit in visits {
            guard let due = visit.due(birthdate, calendar), due >= today else { continue }
            return JackUpcomingVisit(title: visit.title, dateText: dateLabel(due, calendar: calendar), vaccines: visit.vaccines)
        }
        return nil
    }

    private static func dateLabel(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter.string(from: date)
    }
}
