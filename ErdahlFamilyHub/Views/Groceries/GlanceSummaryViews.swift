import SwiftUI

extension GroceryAisle {
    /// Shared aisle color for the glance bar, legend, and grocery aisle headers.
    var glanceTint: Color {
        switch self {
        case .produce: Color.accentColor
        case .meat: Color("HubHoney")
        case .dairy: HubColor.ben
        case .bakery: HubColor.ochre
        case .pantry: HubColor.clay
        case .frozen: HubColor.dustyBlue
        case .beverages: HubColor.jordyn
        case .household: Color.accentColor.opacity(0.75)
        case .baby: HubColor.jordyn.opacity(0.85)
        case .other: Color.secondary
        }
    }
}

/// Compact progress ring for light/dark cards (unlike `SageCountdownRing`,
/// which is drawn for the dark hero gradient).
struct SageGlanceRing: View {
    var progress: Double
    var label: String
    var tint: Color
    var size: CGFloat = 52

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.18), lineWidth: 5)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(label)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.7)
                .lineLimit(2)
                .padding(6)
        }
        .frame(width: size, height: size)
        .hubAnimation(Motion.gentle, value: progress)
        .accessibilityHidden(true)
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

/// Compact Groceries trip summary: items left, a checked-vs-total ring,
/// an aisle bar, and a wrapping legend. Tapping an aisle filters the list.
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
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(summary.remainingCount)")
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        .foregroundStyle(.primary)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                        .monospacedDigit()
                        .hubNumericText()
                        .hubAnimation(Motion.standard, value: summary.remainingCount)
                        .accessibilityHidden(true)
                    Text(summary.remainingLabel)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HubColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("groceries.summary.left")

                Spacer(minLength: 8)

                if let progressLabel = summary.progressLabel, summary.totalCount > 0 {
                    SageGlanceRing(
                        progress: summary.progress,
                        label: "\(summary.checkedCount)/\(summary.totalCount)",
                        tint: HubColor.sectionGroceries
                    )
                    .accessibilityLabel(progressLabel)
                }

                Button(action: onInsights) {
                    Image(systemName: "chart.pie.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(HubColor.sectionGroceries)
                        .frame(width: 36, height: 36)
                        .background(HubColor.sectionGroceries.opacity(0.16), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Insights")
                .accessibilityIdentifier("groceries.insightsButton")
            }

            if !summary.slices.isEmpty {
                SageSegmentedBar(segments: summary.slices.map { ($0.fraction, $0.aisle.glanceTint) })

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
        }
        .padding(14)
        .sageCard()
        .accessibilityIdentifier("groceries.summary")
    }

    private func aisleLegendButton(_ slice: GroceryTripSummary.Slice) -> some View {
        let isSelected = selectedAisle == slice.aisle
        return Button {
            onSelectAisle(slice.aisle)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: slice.aisle.symbolName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(slice.aisle.glanceTint)
                Text("\(slice.count)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.primary)
                Text(slice.aisle.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HubColor.textSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background {
                ZStack {
                    if isSelected, !reduceMotion {
                        Capsule()
                            .fill(slice.aisle.glanceTint.opacity(0.22))
                            .matchedGeometryEffect(id: "aisleFilter", in: aisleFilter)
                    } else {
                        Capsule()
                            .fill(slice.aisle.glanceTint.opacity(isSelected ? 0.22 : 0.12))
                    }
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(slice.aisle.glanceTint.opacity(isSelected ? 0.7 : 0), lineWidth: 1.5)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(slice.aisle.title), \(slice.count)")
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
