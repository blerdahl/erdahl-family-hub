import SwiftUI

extension GroceryAisle {
    /// Shared aisle color for the glance chips, the trip ring, and grocery
    /// aisle headers. Muted Sage-palette tones so the chart and chips stay
    /// soft next to the rest of the app while each aisle stays distinct.
    var glanceTint: Color {
        switch self {
        case .produce: HubColor.sage
        case .meat: HubColor.clay
        case .dairy: HubColor.dustyBlue
        case .bakery: HubColor.ochre
        case .pantry: HubColor.moss
        case .frozen: HubColor.dustyBlue.opacity(0.65)
        case .beverages: HubColor.amber
        case .household: HubColor.muted
        case .baby: HubColor.plum
        case .other: HubColor.textTertiary
        }
    }
}

struct SageSegmentedBar: View {
    var segments: [(fraction: Double, tint: Color)]
    var height: CGFloat = 10

    var body: some View {
        GeometryReader { proxy in
            let widths = segmentWidths(in: proxy.size.width)
            HStack(spacing: 2) {
                ForEach(Array(widths.enumerated()), id: \.offset) { index, width in
                    Capsule()
                        .fill(segments[index].tint)
                        .frame(width: max(width, 0), height: height)
                }
            }
        }
        .frame(height: height)
        .hubAnimation(Motion.gentle, value: segments.map { $0.fraction })
        .accessibilityHidden(true)
    }

    private func segmentWidths(in total: CGFloat) -> [CGFloat] {
        let gap = 2 * CGFloat(max(segments.count - 1, 0))
        let usable = max(total - gap, 0)
        let raw: [CGFloat] = segments.map { usable * CGFloat(max($0.fraction, 0)) }
        let sum = raw.reduce(0, +)
        guard sum > 0 else { return raw }
        let scale = usable / sum
        return raw.map { $0 * scale }
    }
}

/// Thin single-color progress bar (checked vs total) for light/dark cards.
struct SageThinProgressBar: View {
    var progress: Double
    var tint: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            let clamped = CGFloat(min(max(progress, 0), 1))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(tint.opacity(0.16))
                Capsule()
                    .fill(tint)
                    .frame(width: proxy.size.width * clamped)
            }
        }
        .frame(height: height)
        .hubAnimation(Motion.gentle, value: progress)
        .accessibilityHidden(true)
    }
}

/// Compact Groceries trip summary: a big "N items to get" headline, a thin
/// checked-off progress bar, readable aisle chips (tap to filter the list),
/// and a "See trip details" affordance. Tapping the card opens the trip
/// detail sheet.
struct GroceryGlanceCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var aisleFilter
    var summary: GroceryTripSummary.Content
    var selectedAisle: GroceryAisle?
    var onSelectAisle: (GroceryAisle) -> Void
    var onClearFilter: () -> Void
    var onInsights: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headline

            if let progressLabel = summary.progressLabel, summary.totalCount > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    SageThinProgressBar(progress: summary.progress, tint: HubColor.sectionGroceries)
                    Text(progressLabel)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(HubColor.textSecondary)
                        .monospacedDigit()
                        .hubNumericText()
                        .hubAnimation(Motion.standard, value: summary.checkedCount)
                }
                .accessibilityElement(children: .combine)
            }

            if !summary.slices.isEmpty {
                GlanceWrappingHStack(spacing: 8, runSpacing: 8) {
                    ForEach(summary.slices, id: \.aisle) { slice in
                        aisleLegendButton(slice)
                    }
                    if selectedAisle != nil {
                        SageClearFilterChip(action: onClearFilter)
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .hubAnimation(Motion.standard, value: selectedAisle, fadeWhenReduced: true)
            }

            Button(action: onInsights) {
                HStack(spacing: 6) {
                    Image(systemName: "chart.pie.fill")
                        .font(.subheadline.weight(.semibold))
                        .accessibilityHidden(true)
                    Text("See trip details")
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.bold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(HubColor.sectionGroceries)
                .padding(.top, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("See trip details")
            .accessibilityHint("Shows the store route, meals, essentials, and trip history")
            .accessibilityIdentifier("groceries.insightsButton")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture(perform: onInsights)
        .sageCard()
        .accessibilityIdentifier("groceries.summary")
    }

    private var headline: some View {
        Group {
            if summary.remainingCount > 0 {
                (
                    Text("\(summary.remainingCount)")
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        .foregroundColor(HubColor.ink)
                    + Text(summary.remainingCount == 1 ? " item to get" : " items to get")
                        .font(.title3.weight(.semibold))
                        .foregroundColor(HubColor.ink)
                )
                .monospacedDigit()
            } else {
                Text(summary.remainingLabel)
                    .font(.system(.title2, design: .rounded).weight(.bold))
                    .foregroundStyle(HubColor.ink)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubAnimation(Motion.standard, value: summary.remainingCount)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary.remainingLabel)
        .accessibilityIdentifier("groceries.summary.left")
    }

    private func aisleLegendButton(_ slice: GroceryTripSummary.Slice) -> some View {
        let isSelected = selectedAisle == slice.aisle
        let tint = slice.aisle.glanceTint
        return Button {
            onSelectAisle(slice.aisle)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: slice.aisle.symbolName)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text("\(slice.count) \(slice.aisle.title)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(HubColor.ink)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 32)
            .background {
                ZStack {
                    if isSelected, !reduceMotion {
                        Capsule()
                            .fill(tint.opacity(0.24))
                            .matchedGeometryEffect(id: "aisleFilter", in: aisleFilter)
                    } else {
                        Capsule()
                            .fill(isSelected ? tint.opacity(0.24) : HubColor.canvas)
                    }
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(isSelected ? tint.opacity(0.8) : HubColor.cardStroke, lineWidth: isSelected ? 1.5 : 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(slice.aisle.title), \(slice.count)")
        .accessibilityHint(isSelected ? "Shows every aisle" : "Shows only this aisle")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Compact Pantry summary: total items, running low, and expiring soon.
struct PantryGlanceCard: View {
    var summary: PantryGlanceSummary.Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.headline)
                    .font(.system(.title2, design: .rounded).weight(.bold))
                    .foregroundStyle(.primary)
                    .minimumScaleFactor(0.8)
                    .lineLimit(1)
                    .hubNumericText()
                    .hubAnimation(Motion.standard, value: summary.totalCount)
                Text(summary.statusLabel)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HubColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !summary.bar.isEmpty {
                SageSegmentedBar(segments: summary.bar.map { ($0.fraction, tint(for: $0.kind)) })
            }

            GlanceWrappingHStack(spacing: 8, runSpacing: 8) {
                legendChip(systemImage: "exclamationmark.triangle.fill", title: "Running low", count: summary.lowCount, tint: HubColor.amber)
                legendChip(systemImage: "calendar.badge.exclamationmark", title: "Use soon", count: summary.expiringSoonCount, tint: HubColor.terracotta)
                legendChip(systemImage: "archivebox.fill", title: "Total", count: summary.totalCount, tint: HubColor.moss)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .sageCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(summary.headline), \(summary.statusLabel)")
    }

    private func tint(for kind: PantryGlanceSummary.BarSegment.Kind) -> Color {
        switch kind {
        case .expiring: HubColor.terracotta
        case .low: HubColor.amber
        case .ok: HubColor.moss
        }
    }

    private func legendChip(systemImage: String, title: String, count: Int, tint: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
            Text("\(count)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.primary)
                .monospacedDigit()
                .hubNumericText()
                .hubAnimation(Motion.standard, value: count)
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(HubColor.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(tint.opacity(0.12), in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(count)")
    }
}

/// Left-aligned wrapping row for glance legends.
private struct GlanceWrappingHStack: Layout {
    var spacing: CGFloat = 8
    var runSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal: proposal, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(proposal: ProposedViewSize(width: bounds.width, height: bounds.height), subviews: subviews)
        for (subview, frame) in zip(subviews, result.frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        let maxWidth = proposal.width ?? .infinity
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, maxWidth.isFinite, x + size.width > maxWidth {
                x = 0
                y += rowHeight + runSpacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
            usedWidth = max(usedWidth, x - spacing)
        }
        let height = y + rowHeight
        let width = maxWidth.isFinite ? maxWidth : usedWidth
        return (CGSize(width: width, height: height), frames)
    }
}
