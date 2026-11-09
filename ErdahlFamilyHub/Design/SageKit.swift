import Charts
import SwiftUI
import UIKit

/// Nordic Sage: the refreshed card/typography language applied to every tab
/// except Home — Groceries, Pantry, Schedule, Kids, Settings, and the shared
/// floating tab bar. It builds on `HubColor`'s existing cream/sage/terracotta
/// palette (see `HubTheme.swift`) rather than replacing it, adding the amber
/// accent, 24pt card radii, layered shadows, and the hero/tile/pill/hills
/// components the approved mockup calls for. Nothing here changes a token
/// Home reads, so Home's look is unaffected.
enum SageMetrics {
    static let cardRadius: CGFloat = 24
    static let tileRadius: CGFloat = 20
    /// Breathing room below a tab's last row. The floating `SageTabBar`
    /// itself is inset per tab (see `SageTabBarInset` in `RootTabView`),
    /// so scroll content already stops above the bar; this just keeps the
    /// last card/row from sitting flush against it.
    static let tabBarClearance: CGFloat = 20
}

/// Layered-shadow white/cream card with 24pt corners — the base surface for
/// hero panels and grouped content blocks across the Sage-redesigned tabs.
struct SageCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var radius: CGFloat = SageMetrics.cardRadius
    var fill: Color = HubColor.card

    func body(content: Content) -> some View {
        content
            .background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.35 : 0.05), radius: 2, y: 1)
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.08), radius: 16, y: 8)
    }
}

extension View {
    func sageCard(radius: CGFloat = SageMetrics.cardRadius, fill: Color = HubColor.card) -> some View {
        modifier(SageCardModifier(radius: radius, fill: fill))
    }
}

/// Invisible row appended after a tab's real content — in a `List` as the
/// last `Section`/row, or in a `ScrollView`'s `VStack` as the last child —
/// so the real last row has a little air above the floating `SageTabBar`.
/// See `SageMetrics.tabBarClearance`.
struct SageBottomSpacer: View {
    var body: some View {
        Color.clear
            .frame(height: SageMetrics.tabBarClearance)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .accessibilityHidden(true)
    }
}

/// Compact "BrightDoor" brand mark — the app icon's cropped-square artwork
/// plus a small serif wordmark — used as the leading toolbar item on every
/// main tab now that each tab hides its own navigation title in favor of
/// its in-content header (`SageScreenHeader`/the Kids hero). See
/// `sageBrandToolbar(title:)`.
struct SageBrandMark: View {
    var body: some View {
        HStack(spacing: 6) {
            Image("BrightDoorLogo")
                .resizable()
                .scaledToFill()
                .frame(width: 26, height: 26)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text("BrightDoor")
                .font(.subheadline.weight(.bold))
                .fontDesign(.serif)
                .foregroundStyle(HubColor.ink)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("BrightDoor")
    }
}

extension View {
    /// Puts the shared `SageBrandMark` in the leading toolbar slot and
    /// hides the navigation bar's own centered title, since the screen's
    /// own in-content header already carries its name — `title` is kept
    /// only as the `navigationTitle` string, for the back button on any
    /// screen pushed from here and for accessibility, never shown on
    /// screen. Trailing toolbar items (gear, "…", handoff, etc.) are
    /// unaffected and stay wherever each screen already puts them.
    func sageBrandToolbar(title: String) -> some View {
        self
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    SageBrandMark()
                }
                ToolbarItem(placement: .principal) {
                    // Occupies the principal slot so the inline title
                    // string isn't drawn; an `EmptyView` here can let
                    // UIKit fall back to showing the title.
                    Color.clear
                        .frame(width: 1, height: 1)
                        .accessibilityHidden(true)
                }
            }
    }
}

/// Serif section title used in place of plain List/Form section headers
/// across the Sage-redesigned tabs.
struct SageSectionHeader: View {
    var title: String
    var systemImage: String?

    init(_ title: String, systemImage: String? = nil) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HubColor.muted)
            }
            Text(title)
                .font(.subheadline.weight(.bold))
                .fontDesign(.serif)
                .foregroundStyle(HubColor.ink)
        }
        .textCase(nil)
    }
}

/// Tinted rounded-rect chrome shared by `SageTile` and any custom tile that
/// can't be a plain `Button` (e.g. one with its own nested controls, where
/// nesting a `Button` inside a `Button` would break hit-testing).
struct SageTileBackgroundModifier: ViewModifier {
    var tint: Color

    func body(content: Content) -> some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: SageMetrics.tileRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: SageMetrics.tileRadius, style: .continuous)
                    .strokeBorder(tint.opacity(0.18), lineWidth: 1)
            }
    }
}

extension View {
    func sageTileBackground(tint: Color) -> some View {
        modifier(SageTileBackgroundModifier(tint: tint))
    }
}

/// One tinted quick-log tile — "Feed" / "Diaper" / "Sleep" on Kids, and
/// anywhere else a tappable icon+title+subtitle tile fits the Sage grid.
struct SageTile<Content: View>: View {
    var systemImage: String
    var title: String
    var tint: Color
    var action: () -> Void
    @ViewBuilder var detail: () -> Content

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(tint.opacity(0.18), in: Circle())
                Text(title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HubColor.muted)
                detail()
            }
            .sageTileBackground(tint: tint)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Small rounded stat chip ("8 feeds · 22 oz") used in the Kids "Today" card
/// and anywhere a compact tinted stat summary fits.
struct SageStatPill: View {
    var systemImage: String
    var value: String
    var tint: Color

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.caption2.weight(.bold))
            Text(value)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        // A pill's tint color at full strength (amber/sage/plum) reads
        // close to AA-failing against its own near-white `tint.opacity(0.14)`
        // fill; `readableOnLight()` darkens it just enough to pass while
        // still clearly reading as "this tint" rather than switching to ink.
        .foregroundStyle(tint.readableOnLight())
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(tint.opacity(0.14), in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

/// Frosted inner chip inside a `SageHeroCard` (e.g. "Bottle 4 oz"). Darkens
/// the hero gradient locally rather than lightening it — white text over a
/// translucent *white* wash on top of an already-light sage gradient was
/// reading as low-contrast white-on-white (see `SageHeroCard`'s gradient).
private struct SageHeroChip: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.black.opacity(0.16), in: Capsule())
    }
}

/// Sage gradient hero panel — the "Next feed" card on Kids, reusable for any
/// single-headline-plus-accessory summary.
struct SageHeroCard<Accessory: View>: View {
    var eyebrow: String
    var headline: String
    var chips: [String]
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(eyebrow)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.95))
                Text(headline)
                    .font(.title3.weight(.bold))
                    .fontDesign(.serif)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if !chips.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(chips, id: \.self) { chip in
                            SageHeroChip(text: chip)
                        }
                    }
                }
            }
            Spacer(minLength: 8)
            accessory()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [HubColor.sageHeroStart, HubColor.sageHeroEnd],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: SageMetrics.cardRadius, style: .continuous)
        )
        .shadow(color: HubColor.sage.opacity(0.35), radius: 16, y: 8)
    }
}

/// Countdown ring with a centered label, used inside `SageHeroCard`.
struct SageCountdownRing: View {
    var progress: Double
    var centerText: String
    var tint: Color = HubColor.amber
    var size: CGFloat = 64

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.28), lineWidth: 6)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(centerText)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.7)
                .lineLimit(2)
                .padding(6)
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.45, dampingFraction: 0.82), value: progress)
        .accessibilityHidden(true)
    }
}

/// One soft rolling hill, as a fraction-based shape so it scales with any
/// frame. `baseline` is the hill's resting height (0 = top of frame, 1 =
/// bottom); `amplitude` is how far above baseline its peak rises.
private struct SageHillShape: Shape {
    var amplitude: CGFloat
    var baseline: CGFloat

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let baseY = h * baseline
        let peakY = baseY - h * amplitude
        var path = Path()
        path.move(to: CGPoint(x: 0, y: h))
        path.addLine(to: CGPoint(x: 0, y: baseY))
        path.addCurve(
            to: CGPoint(x: w, y: baseY),
            control1: CGPoint(x: w * 0.32, y: peakY),
            control2: CGPoint(x: w * 0.68, y: peakY)
        )
        path.addLine(to: CGPoint(x: w, y: h))
        path.closeSubpath()
        return path
    }
}

/// Soft hills + dashed sun motif echoing the app icon, used as a subtle
/// background behind screen headers. `showsSun` and `opacity` let lighter
/// headers (Groceries, Schedule, Settings) reuse the same shape at a lower
/// weight than the full Kids header.
struct SageHillsHeader: View {
    var height: CGFloat = 150
    var showsSun: Bool = true
    var opacity: Double = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            GeometryReader { proxy in
                ZStack {
                    SageHillShape(amplitude: 0.22, baseline: 0.62)
                        .fill(HubColor.sage.opacity(0.30))
                    SageHillShape(amplitude: 0.16, baseline: 0.76)
                        .fill(HubColor.terracotta.opacity(0.18))
                    SageHillShape(amplitude: 0.12, baseline: 0.90)
                        .fill(HubColor.plum.opacity(0.16))
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
            if showsSun {
                // Drawn like the app icon's sun: a solid amber disc with a
                // cream dashed ring *inside* it. The old version (a small
                // bare dot inside a faint, nearly invisible cream ring)
                // read as a stray colored dot rather than part of the
                // horizon.
                ZStack {
                    Circle()
                        .fill(HubColor.amber)
                    Circle()
                        .inset(by: 4)
                        .stroke(HubColor.canvas.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 3.5]))
                }
                .frame(width: 34, height: 34)
                .padding(.top, 14)
                .padding(.trailing, 22)
            }
        }
        .frame(height: height)
        .opacity(opacity)
        .clipShape(RoundedRectangle(cornerRadius: SageMetrics.cardRadius, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Lightweight hills header + serif screen title, used atop Groceries,
/// Pantry, and Schedule — a toned-down version of the Kids tab's full
/// `SageHillsHeader` (no sun, lower opacity, shorter), so those tabs read
/// as part of the same world without repeating the Kids tab's full hero.
struct SageScreenHeader: View {
    var title: String
    var subtitle: String?

    init(_ title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            SageHillsHeader(height: 68, showsSun: false, opacity: 0.55)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.title2.weight(.bold))
                    .fontDesign(.serif)
                    .foregroundStyle(HubColor.ink)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HubColor.muted)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
        }
        // 16pt to match the Kids hero's `listRowInsets` leading/trailing —
        // the two headers used to disagree (12 vs 16) and read as slightly
        // misaligned when switching tabs.
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 2)
    }
}

/// Small tinted rounded-square icon — the Settings-row counterpart to
/// `SymbolBadge`'s circle, used as the leading glyph throughout the
/// Sage-redesigned Settings tab.
struct SageRowIcon: View {
    var systemImage: String
    var tint: Color
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// `Label`-shaped row with a `SageRowIcon` instead of a plain SF Symbol —
/// drop-in for `Label(_:systemImage:)` throughout the Sage-redesigned
/// Settings rows so each row's icon reads as part of the tinted-square
/// system instead of a plain glyph.
struct SageLabel: View {
    var title: String
    var systemImage: String
    var tint: Color

    init(_ title: String, systemImage: String, tint: Color) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
    }

    var body: some View {
        HStack(spacing: 12) {
            SageRowIcon(systemImage: systemImage, tint: tint)
            Text(title)
        }
    }
}

/// Polished empty state for the Sage-redesigned tabs (Groceries, Pantry,
/// Store Mode, Schedule) — a tinted icon circle, serif title, optional
/// caption, and a `.sagePrimary` action button. Kept separate from the
/// shared `HubEmptyState` so this look stays scoped to those tabs instead
/// of also changing Todos/Family/Wi-Fi, which still use `HubEmptyState`.
struct SageEmptyState: View {
    var systemImage: String
    var title: String
    var caption: String?
    var tint: Color = HubColor.sage
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 64, height: 64)
                .background(tint.opacity(0.14), in: Circle())
            Text(title)
                .font(.headline.weight(.bold))
                .fontDesign(.serif)
                .foregroundStyle(HubColor.ink)
                .multilineTextAlignment(.center)
            if let caption {
                Text(caption)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.sagePrimary)
                    .frame(maxWidth: 220)
                    .padding(.top, 4)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity)
    }
}

/// Tasteful "upgrade" card standing in for a locked Premium feature, shown
/// instead of the real card when `entitlements.isUnlocked(.smartSuggestions)`
/// is false (`GrocerySuggestionsCard`/`PantryRestockCard`/`MealIdeasCard`).
/// Tapping it opens the paywall.
struct SagePremiumLockedRow: View {
    var title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(HubColor.amber)
                    .frame(width: 34, height: 34)
                    .background(HubColor.amber.opacity(0.18), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    Text("BrightDoor Premium")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(HubColor.amber)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
        }
        .buttonStyle(.plain)
    }
}

/// Round kid photo for the Kids tab header, falling back to a tinted
/// monogram when no photo has been set — mirrors `Avatar`'s thumbnail/
/// initials fallback pattern for `FamilyContact`.
struct SageKidAvatar: View {
    var thumbnail: UIImage?
    var name: String
    var size: CGFloat = 56

    var body: some View {
        Group {
            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    // Solid cream disc + deep-sage initial: the old
                    // sage-18% wash with a sage initial was pale-on-pale and
                    // let the hills show through behind the letter.
                    HubColor.card
                    HubColor.sage.opacity(0.16)
                    Text(initials)
                        .font(.system(size: size * 0.38, weight: .bold, design: .rounded))
                        .foregroundStyle(HubColor.sageHeroEnd)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay {
            Circle().strokeBorder(HubColor.card, lineWidth: 3)
        }
        .shadow(color: Color.black.opacity(0.12), radius: 6, y: 3)
        .accessibilityHidden(true)
    }

    private var initials: String {
        String(name.prefix(1)).uppercased()
    }
}

/// Primary pill button — sage fill, white label.
struct SagePrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(HubColor.sage, in: Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

/// Secondary pill button — tinted sage outline on a sage wash.
struct SageSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.bold))
            .foregroundStyle(HubColor.sage)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(HubColor.sage.opacity(0.12), in: Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

extension ButtonStyle where Self == SagePrimaryButtonStyle {
    static var sagePrimary: SagePrimaryButtonStyle { SagePrimaryButtonStyle() }
}

extension ButtonStyle where Self == SageSecondaryButtonStyle {
    static var sageSecondary: SageSecondaryButtonStyle { SageSecondaryButtonStyle() }
}

/// One point in a `SageTodayAreaChart` series. `value` is expected to
/// already be normalized (0...1) by the caller, since the chart layers
/// several differently-scaled series (counts, minutes) purely for shape,
/// not as a precise analytics readout — the exact numbers already live in
/// the stat pills shown alongside it.
struct SageTodayChartPoint: Identifiable {
    let id = UUID()
    var hour: Int
    var series: String
    var value: Double
}

/// Smooth layered area chart (amber/sage/mauve) summarizing today's logs by
/// hour, used under the Kids "Today" stat pills. Purely decorative/shape —
/// see `SageTodayChartPoint`.
struct SageTodayAreaChart: View {
    var points: [SageTodayChartPoint]
    var seriesColors: [String: Color]

    var body: some View {
        Chart(points) { point in
            AreaMark(
                x: .value("Hour", point.hour),
                y: .value("Level", point.value)
            )
            .interpolationMethod(.catmullRom)
            .foregroundStyle(by: .value("Series", point.series))
            .opacity(0.55)
        }
        .chartForegroundStyleScale(domain: seriesNames, range: seriesNames.map { seriesColors[$0] ?? HubColor.sage })
        .chartLegend(.hidden)
        .chartXAxis {
            AxisMarks(values: [0, 6, 12, 18, 23]) { value in
                if let hour = value.as(Int.self) {
                    AxisValueLabel(hourLabel(hour))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(HubColor.muted)
                }
            }
        }
        .chartYAxis(.hidden)
        .chartYScale(domain: 0.0...1.0)
        .accessibilityHidden(true)
    }

    /// Stable series order for the color scale (Charts wants parallel
    /// domain/range arrays, not a dictionary).
    private var seriesNames: [String] { seriesColors.keys.sorted() }

    private func hourLabel(_ hour: Int) -> String {
        switch hour {
        case 0: return "12a"
        case 6: return "6a"
        case 12: return "12p"
        case 18: return "6p"
        case 23: return "11p"
        default: return "\(hour)"
        }
    }
}
