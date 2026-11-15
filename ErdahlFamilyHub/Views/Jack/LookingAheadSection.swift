import SwiftUI

/// On-device projections plus two static, general-guidance references
/// (milestones and the well-child visit schedule). Not medical advice.
struct LookingAheadSection: View {
    @Environment(JackStore.self) private var jack
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(EntitlementStore.self) private var entitlements

    @State private var showPaywall = false

    var body: some View {
        if entitlements.isUnlocked(.lookingAhead) {
            unlocked
        } else {
            locked
        }
    }

    private var locked: some View {
        Section {
            Button {
                showPaywall = true
            } label: {
                HStack(spacing: 12) {
                    SymbolBadge(systemName: "chart.line.uptrend.xyaxis", tint: HubColor.sectionKids, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Looking ahead")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("Pace, trends, and milestones to watch for — BrightDoor Premium")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView()
        }
    }

    /// `jack` only ever tracks the family's first kid (`familyProfile.firstKidID`),
    /// so `jack.summary`/`jack.insights` (feeding pace, trends, and the
    /// milestone/visit projections built on that data) only apply to that
    /// kid; every other kid has no native equivalent for these yet, so this
    /// section shows nothing rather than another kid's projections.
    private var usesFirstKidData: Bool {
        familyProfile.isFirstKid(familyProfile.selectedKid?.id)
    }

    private var unlocked: some View {
        Section {
            if usesFirstKidData, familyProfile.kidBirthday == nil {
                MissingBirthdayPrompt(kidName: familyProfile.kidName)
            }

            if usesFirstKidData, let nextFeed = jack.summary?.nextFeed {
                row(symbol: "clock.fill", tint: HubColor.jordyn, title: "Predicted next feed", value: nextFeed.displayText)
            }

            if usesFirstKidData, let projection = jack.insights?.milkProjection {
                row(
                    symbol: "chart.line.uptrend.xyaxis",
                    tint: HubColor.sectionKids,
                    title: "Today’s pace",
                    value: "\(projection.projectedText) so far · \(projection.averageText) usual by now"
                )
            }

            if usesFirstKidData, let trends = jack.insights?.trends, !trends.isEmpty {
                trendRow(trends)
            }

            if usesFirstKidData, let insights = jack.insights, !insights.upcomingMilestones.isEmpty {
                milestoneRow(insights)
            }

            if usesFirstKidData, let visit = jack.insights?.nextVisit {
                visitRow(visit)
            }

            Text("General guidance, not medical advice. Confirm timing with \(familyProfile.kidName)’s pediatrician.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            HStack {
                Text("Looking ahead")
                Spacer()
                InfoButton(
                    title: "Looking ahead",
                    message: "Estimates from \(familyProfile.kidName)’s logged feeding and sleep history, plus a general milestone and well-child visit guide. Not medical advice."
                )
            }
        }
    }

    private func row(symbol: String, tint: Color, title: String, value: String) -> some View {
        HStack(spacing: 12) {
            SymbolBadge(systemName: symbol, tint: tint, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.body.weight(.semibold))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func trendRow(_ trends: [JackTrend]) -> some View {
        HStack(alignment: .top, spacing: 12) {
            SymbolBadge(systemName: "arrow.left.arrow.right", tint: HubColor.ben, size: 32)
            VStack(alignment: .leading, spacing: 6) {
                Text("Last 3 days vs. earlier this week")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(trends, id: \.title) { trend in
                    HStack(spacing: 6) {
                        Image(systemName: trend.direction.symbolName)
                            .foregroundStyle(tint(for: trend.direction))
                            .accessibilityHidden(true)
                        Text(trend.title)
                            .font(.subheadline.weight(.semibold))
                        Text(trend.detailText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func tint(for direction: JackTrendDirection) -> Color {
        switch direction {
        case .up: HubColor.sectionKids
        case .down: HubColor.ben
        case .flat: .secondary
        }
    }

    private func milestoneRow(_ insights: JackInsightsData) -> some View {
        HStack(alignment: .top, spacing: 12) {
            SymbolBadge(systemName: "star.fill", tint: Color("HubHoney"), size: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text("Milestones to watch for · \(insights.milestoneAgeLabel)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(insights.upcomingMilestones, id: \.self) { item in
                    Text("• \(item.text)")
                        .font(.subheadline)
                }
            }
        }
    }

    private func visitRow(_ visit: JackUpcomingVisit) -> some View {
        HStack(alignment: .top, spacing: 12) {
            SymbolBadge(systemName: "stethoscope", tint: HubColor.jordyn, size: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text("Next well-child visit")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("\(visit.title) · ~\(visit.dateText)")
                    .font(.body.weight(.semibold))
                if !visit.vaccines.isEmpty {
                    Text("Vaccines typically due: \(visit.vaccines.joined(separator: ", "))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
