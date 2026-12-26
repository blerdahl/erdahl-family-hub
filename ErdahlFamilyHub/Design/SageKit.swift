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
    /// Fixed outer height for every `SageTile` (Feed/Sleep/Diaper on Home
    /// and Kids) so Diaper can never read as taller than its neighbors no
    /// matter how much its content wraps — TestFlight 8401 still showed
    /// Diaper visibly taller after 8301's "two content rows" fix, because a
    /// long "Last: 19 hr 37 min ago" subtitle could still wrap to a second
    /// line and grow the tile past the old `minHeight`-only frame. Sized a
    /// little above that previous 104pt minimum to give a wrapped subtitle
    /// line room before anything clips.
    static let tileHeight: CGFloat = 116
    /// First-layout fallback for the floating tab bar's reserved height
    /// (pill + 6pt gap + typical home-indicator padding) until
    /// `SageTabBarInset` measures the real rendered height and pads each
    /// tab's `NavigationStack` by that amount. Not used as a per-scroll
    /// constant — a fixed inset on the inner `ScrollView`/`List` did not
    /// shrink first-paint at Accessibility XL (ui10).
    static let tabBarClearance: CGFloat = 112
    /// Small gap between a tab's last row and the floating bar, on top of
    /// the measured stack padding in `SageTabBarInset`.
    static let tabBarBreathingRoom: CGFloat = 16
}

/// Layered-shadow white/cream card with 24pt corners — the base surface for
/// hero panels and grouped content blocks across the Sage-redesigned tabs.
struct SageCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.hubFillCardHeight) private var fillCardHeight
    var radius: CGFloat = SageMetrics.cardRadius
    var fill: Color = HubColor.card

    func body(content: Content) -> some View {
        content
            .frame(maxHeight: fillCardHeight ? .infinity : nil)
            .background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                // Dark-only hairline so this card reads as a distinct
                // surface at night instead of relying on the shadow alone
                // (Nov 15 feedback) — see `HearthCardModifier`'s matching stroke.
                if colorScheme == .dark {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(HubColor.cardStroke, lineWidth: 1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            // Near-zero in dark mode — see `HearthCardModifier`'s doc
            // comment; a black shadow on the dark charcoal canvas just
            // reads as a smudge, so cards separate by the canvas/card tone
            // step alone at night instead.
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.02 : 0.05), radius: 2, y: 1)
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.02 : 0.08), radius: 16, y: 8)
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
/// The bar's own height is reserved by `SageTabBarInset`; this is only
/// breathing room. See `SageMetrics.tabBarBreathingRoom`.
struct SageBottomSpacer: View {
    var body: some View {
        Color.clear
            .frame(height: SageMetrics.tabBarBreathingRoom)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .accessibilityHidden(true)
    }
}

extension View {
    /// A little air between a tab's last row and the floating bar. The
    /// bar's actual height is reserved by `SageTabBarInset` padding the
    /// tab's `NavigationStack`; this modifier is only breathing room.
    func sageTabBarClearance() -> some View {
        modifier(SageTabBarClearanceModifier())
    }
}

private struct SageTabBarClearanceModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear
                .frame(height: SageMetrics.tabBarBreathingRoom)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// Measured height of the floating tab bar, including its bottom gap and
/// home-indicator padding. `SageTabBarInset` reports this via a preference
/// and also publishes it on the environment.
struct SageTabBarHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

private struct SageTabBarHeightEnvironmentKey: EnvironmentKey {
    static let defaultValue: CGFloat = SageMetrics.tabBarClearance
}

extension EnvironmentValues {
    var sageTabBarHeight: CGFloat {
        get { self[SageTabBarHeightEnvironmentKey.self] }
        set { self[SageTabBarHeightEnvironmentKey.self] = newValue }
    }
}

/// Compact "BrightDoor" brand mark — the app icon's cropped-square artwork
/// plus a small serif wordmark — used as the leading toolbar item on every
/// main tab now that each tab hides its own navigation title in favor of
/// its in-content header (`SageScreenHeader`/the Kids hero). See
/// `sageBrandToolbar(title:)`.
struct SageBrandMark: View {
    @Environment(\.skyToolbarLight) private var skyLight
    @Environment(\.skyToolbarScrolled) private var skyScrolled
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        HStack(spacing: 8) {
            // Circular crop (matches the app icon's own circular sun/hills
            // mark in every mockup) at ~34pt, not the old 26pt rounded
            // square — both the size and the shape were smaller/squarer
            // than the approved look.
            Image("BrightDoorLogo")
                .resizable()
                .scaledToFill()
                .frame(width: 34, height: 34)
                .clipShape(Circle())
            Text("BrightDoor")
                .font(.title3.weight(.semibold))
                .fontDesign(.serif)
                .foregroundStyle(skyLight ? Color.white : HubColor.ink)
                // iOS 26 can keep the dark-toolbar (white) rendering of a
                // toolbar item after the Sky hero scrolls away. When the bar
                // is on the canvas in light mode, paint the ink wordmark
                // over it so it never stays white on cream.
                .overlay {
                    if skyScrolled && colorScheme == .light {
                        Text("BrightDoor")
                            .font(.title3.weight(.semibold))
                            .fontDesign(.serif)
                            .foregroundStyle(HubColor.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .lineLimit(1)
                // A last-resort shrink for xxxLarge Dynamic Type, so the
                // wordmark never truncates/clips — see `sageBrandToolbar`.
                .minimumScaleFactor(0.6)
        }
        // Reports its own full ideal width to the toolbar's layout instead
        // of accepting whatever sliver iOS 26's shared glass capsule leaves
        // it after sizing the trailing items first — the exact 7801 bug
        // (icon plus a sliver of "BrightDoor"). Combined with
        // `sharedBackgroundVisibility(.hidden)` in `sageBrandToolbar` on
        // iOS 26, which keeps this item out of that shared capsule
        // entirely.
        .fixedSize()
        .layoutPriority(1)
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
    ///
    /// On iOS 26, `ToolbarItem`s share a "Liquid Glass" capsule background
    /// by default, and lay out as if every item in it should get an equal
    /// share of space — on a screen with 2-3 trailing icon buttons, that
    /// squeezed the leading brand mark down to an icon and a sliver of
    /// "BrightDoor" (TestFlight 7801). `sharedBackgroundVisibility(.hidden)`
    /// opts this item out of that shared capsule so it lays out at its own
    /// full intrinsic width instead; iOS 17-25 never had this grouping
    /// behavior; so the plain branch below is what they still use.
    @ViewBuilder
    func sageBrandToolbar(title: String) -> some View {
        // Branch at the View level (where `ViewBuilder` supports
        // `if #available`) rather than inside the `ToolbarContentBuilder`
        // closure, so the iOS 26-only `ToolbarContent` modifier never has
        // to be type-erased by the toolbar builder.
        if #available(iOS 26, *) {
            self
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        SageBrandMark()
                    }
                    .sharedBackgroundVisibility(.hidden)
                    ToolbarItem(placement: .principal) {
                        SageHiddenPrincipalTitle()
                    }
                }
        } else {
            self
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        SageBrandMark()
                    }
                    ToolbarItem(placement: .principal) {
                        SageHiddenPrincipalTitle()
                    }
                }
        }
    }
}

/// Occupies the principal toolbar slot so the inline title string isn't
/// drawn; an `EmptyView` here can let UIKit fall back to showing the title.
/// Direction B ("Warm & Clear") leading screen title for iPhone list/schedule
/// tabs. On iPad (`hubIPadWide`) this falls back to `SageBrandMark()` so the
/// iPad chrome stays unchanged.
struct SageLeadingScreenTitle: View {
    @Environment(\.hubIPadWide) private var iPadWide
    var displayTitle: String

    var body: some View {
        if iPadWide {
            SageBrandMark()
        } else {
            Text(displayTitle)
                .font(.system(size: 30, weight: .bold))
                .tracking(-0.6)
                .foregroundStyle(HubColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .fixedSize()
                .layoutPriority(1)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// Direction B leading slot that swaps `SageBrandMark()` on iPad for a custom
/// leading view (such as the compact kid switcher pill) on iPhone.
struct SageLeadingOrBrand<Content: View>: View {
    @Environment(\.hubIPadWide) private var iPadWide
    @ViewBuilder var content: () -> Content

    var body: some View {
        if iPadWide {
            SageBrandMark()
        } else {
            content()
        }
    }
}

extension View {
    /// Clean Direction B screen-title toolbar on iPhone (large bold tab name
    /// in the leading slot instead of the BrightDoor logo), preserving
    /// `SageBrandMark` on iPad.
    @ViewBuilder
    func sageScreenTitleToolbar(title: String, displayTitle: String? = nil) -> some View {
        let shown = displayTitle ?? title
        if #available(iOS 26, *) {
            self
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        SageLeadingScreenTitle(displayTitle: shown)
                    }
                    .sharedBackgroundVisibility(.hidden)
                    ToolbarItem(placement: .principal) {
                        SageHiddenPrincipalTitle()
                    }
                }
        } else {
            self
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        SageLeadingScreenTitle(displayTitle: shown)
                    }
                    ToolbarItem(placement: .principal) {
                        SageHiddenPrincipalTitle()
                    }
                }
        }
    }

    /// Custom leading toolbar content on iPhone (e.g. Kids switcher pill),
    /// preserving `SageBrandMark` on iPad.
    @ViewBuilder
    func sageCustomLeadingToolbar<Leading: View>(title: String, @ViewBuilder leading: @escaping () -> Leading) -> some View {
        if #available(iOS 26, *) {
            self
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        SageLeadingOrBrand(content: leading)
                    }
                    .sharedBackgroundVisibility(.hidden)
                    ToolbarItem(placement: .principal) {
                        SageHiddenPrincipalTitle()
                    }
                }
        } else {
            self
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        SageLeadingOrBrand(content: leading)
                    }
                    ToolbarItem(placement: .principal) {
                        SageHiddenPrincipalTitle()
                    }
                }
        }
    }
}

private struct SageHiddenPrincipalTitle: View {
    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .accessibilityHidden(true)
    }
}

/// Circular sage-tinted icon used as the label for every toolbar
/// button/menu across the Sage-redesigned tabs (gear, history, "…",
/// handoff, add, calendar, scan, close) in place of a plain glyph that
/// otherwise just inherits whatever the app-wide tint happens to be —
/// keeps every toolbar control reading as a consistent "sage chip" per the
/// mockups, regardless of tint.
/// When true (Home's sky header), trailing toolbar icons drop their filled
/// chip and the Liquid Glass capsule so they sit lightly on the wash.
private struct HubLightToolbarKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var hubLightToolbar: Bool {
        get { self[HubLightToolbarKey.self] }
        set { self[HubLightToolbarKey.self] = newValue }
    }
}

struct SageToolbarIcon: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.hubLightToolbar) private var lightToolbar
    @Environment(\.skyToolbarLight) private var skyLight
    @Environment(\.skyToolbarScrolled) private var skyScrolled
    var systemName: String
    var size: CGFloat = 34
    /// Set on Home's toolbar items so they stay chip-less even if the
    /// environment does not reach the toolbar content.
    var light: Bool = false

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            // Stronger chip at night so the button reads as a clear tap
            // target instead of a bare icon floating on the toolbar (Nov 15
            // feedback: gear/"…" buttons "look dim" in dark mode). On Home
            // the chip and glass pill both come off so the sky shows through.
            .background(
                isLight ? Color.clear : HubColor.sage.opacity(colorScheme == .dark ? 0.26 : 0.16),
                in: Circle()
            )
    }

    // `sageHeroStart` is a deep sage chosen for contrast against this
    // icon's *light*-mode wash; in dark mode that same deep sage is close
    // in luminance to the wash sitting on an already-dark toolbar/nav bar,
    // which is why gear/handoff/etc. toolbar icons read as faded out in
    // TestFlight dark-mode feedback. Plain `sage` (its dark variant is much
    // lighter) keeps the same hue while actually standing out.
    private var isLight: Bool { light || lightToolbar }

    private var tint: Color {
        if skyLight { return .white }
        if skyScrolled { return HubColor.ink }
        if isLight { return Color.primary }
        return colorScheme == .dark ? HubColor.sage : HubColor.sageHeroStart
    }
}

/// Section title used in place of plain List/Form section headers across
/// the Sage-redesigned tabs. Sans-serif: per the type rule, serif is
/// reserved for the "BrightDoor" wordmark and each tab's one big
/// title/greeting/hero number — a section header like "Latest" or
/// "Today so far" is neither, so it stays in the clean system font (it
/// used to be serif here, which read as over-styled for a label this
/// small/frequent).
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
                .foregroundStyle(HubColor.ink)
        }
        .textCase(nil)
    }
}

/// Tinted rounded-rect chrome shared by `SageTile` and any custom tile that
/// can't be a plain `Button` (e.g. one with its own nested controls, where
/// nesting a `Button` inside a `Button` would break hit-testing).
struct SageTileBackgroundModifier: ViewModifier {
    @Environment(\.skyHome) private var skyHome
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.homeWowType) private var wow
    @Environment(\.homeVariant) private var variant
    var tint: Color

    func body(content: Content) -> some View {
        content
            .padding(14)
            // `maxHeight` pins this to the same outer height as every other
            // `SageTile` regardless of content — see `SageMetrics.tileHeight`.
            // On Home (larger type) the tiles may grow past the fixed height.
            .frame(maxWidth: .infinity, minHeight: SageMetrics.tileHeight, maxHeight: (wow && !skyHome) ? nil : (skyHome ? .infinity : SageMetrics.tileHeight), alignment: .topLeading)
            .background(variantFill, in: RoundedRectangle(cornerRadius: variant.isAlternative ? 12 : SageMetrics.tileRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: variant.isAlternative ? 12 : SageMetrics.tileRadius, style: .continuous)
                    .strokeBorder(variantStroke, lineWidth: variant == .a ? 0.5 : 1)
            }
    }

    // Night-mode design pass (item 6, "one hero per screen"): below the
    // one colored hero card, every tile/card goes neutral so color reads as
    // a deliberate accent rather than everything competing for attention —
    // the tinted wash becomes the plain neutral `HubColor.card` surface
    // instead (still a visible step up from `HubColor.canvas` behind it),
    // and the icon inside each tile (`SageTile`'s own circle) is the only
    // thing that stays tinted. Light mode is untouched — still the 12%/18%
    // wash from the original Nordic Sage mockups.
    private var fill: Color {
        colorScheme == .dark ? HubColor.card : tint.opacity(fillOpacity)
    }
    private var variantFill: Color {
        switch variant {
        case .a: return .clear
        case .b: return Color.white.opacity(0.07)
        case .c: return HVColor.cCanvas
        case .classic: return fill
        }
    }
    private var variantStroke: Color {
        switch variant {
        case .a: return HVColor.hairline
        case .b: return Color.white.opacity(0.12)
        case .c: return .clear
        case .classic: return strokeColor
        }
    }
    private var fillOpacity: Double { 0.12 }
    // Was a flat zero in dark mode — on the neutral `HubColor.card` fill
    // above, that left the whole tile edge invisible, one more "doesn't
    // separate from the page" complaint (Nov 15 feedback). A per-tint stroke
    // never reliably clears 3:1 against `card` for every tint (mauve's
    // dark value tops out well under it even at full strength), so this
    // uses the same neutral `cardStroke` hairline every other dark-mode
    // card gets instead of a colored one.
    private var strokeColor: Color {
        colorScheme == .dark ? HubColor.cardStroke : tint.opacity(0.18)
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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.homeWowType) private var wow
    @Environment(\.homeVariant) private var variant

    private var variantIconColor: Color {
        switch variant {
        case .b: return HVColor.bInk
        case .a, .c: return HVColor.ink
        case .classic: return tint
        }
    }
    var systemImage: String
    var title: String
    var tint: Color
    var action: () -> Void
    @ViewBuilder var detail: () -> Content

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: variant.isAlternative ? 20 : 18, weight: variant.isAlternative ? .regular : .semibold))
                    .symbolRenderingMode(variant.isAlternative ? .monochrome : .hierarchical)
                    .foregroundStyle(variantIconColor)
                    .frame(width: 34, height: 34)
                    // Icon keeps its tint even at night (item 6 — color
                    // meaning can stay, just muted). Bumped from 0.14 — that
                    // wash barely separated from the neutral card behind it
                    // (`SageTileBackgroundModifier`), reading as a "muddy"
                    // smudge rather than a visible chip (Nov 15 feedback).
                    .background(variant.isAlternative ? Color.clear : tint.opacity(colorScheme == .dark ? 0.22 : 0.18), in: Circle())
                Text(title)
                    .font(wow ? .subheadline.weight(.semibold) : .caption.weight(.bold))
                    .foregroundStyle(HubColor.muted)
                // Explicit ink so the tile's detail line never inherits a
                // dimmed/tinted style on the dark canvas.
                detail()
                    .foregroundStyle(HubColor.ink)
            }
            .sageTileBackground(tint: tint)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Solid-fill tappable summary tile — Groceries' per-category counts,
/// To-Dos' Overdue/Due today/Upcoming — distinct from the soft-wash
/// `SageTile` used for Kids/Home quick-log actions: these carry a single
/// bold number as each tab's at-a-glance hero stat, so they're solid color
/// with white text rather than a tint wash. Each tile is independently
/// tappable to filter its list down to just that count (interaction #2);
/// tapping the already-selected tile clears the filter the same way a
/// visible "Show all" chip would. `isSelected` draws a white ring so the
/// active filter is visible at a glance, not just inferred from the list.
struct SageSummaryTile: View {
    @Environment(\.colorScheme) private var colorScheme
    var value: String
    var label: String
    var tint: Color
    var isSelected: Bool = false
    var accessibilityValueLabel: String?
    var action: (() -> Void)?

    var body: some View {
        Group {
            if let action {
                Button(action: action) { tileBody }
                    .buttonStyle(.plain)
            } else {
                tileBody
            }
        }
        .frame(minHeight: 44)
        .contentShape(RoundedRectangle(cornerRadius: SageMetrics.tileRadius, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityValueLabel ?? "\(value) \(label)")
        // `Button` already contributes `.isButton` on its own when `action`
        // is set; only `.isSelected` needs adding here, same pattern as
        // `FilterChip` elsewhere in the app.
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var tileBody: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 72)
        .padding(.vertical, 14)
        // Deepened fill so white text stays readable (raw amber/sage
        // with white text was well under AA). Always darkens — in dark
        // mode too — since the label on top is white in both schemes.
        .background(tint.deepened(by: 0.2, scheme: colorScheme).gradient, in: RoundedRectangle(cornerRadius: SageMetrics.tileRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SageMetrics.tileRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(isSelected ? 0.85 : 0), lineWidth: 2.5)
        }
        .shadow(color: tint.opacity(isSelected ? 0.4 : 0.22), radius: isSelected ? 10 : 6, y: 3)
    }
}

/// Compact "Clear" chip shown next to a row of `SageSummaryChip`s or
/// `SageSummaryTile`s once a filter is selected — the visible way to drop
/// the filter back to the full list (interaction #2), alongside tapping
/// the selected chip again. Built like `SageSummaryChip` (an `HStack`
/// plus a content-sized capsule) so a wrapping layout or a `List` row
/// can't stretch it into a tall empty pill, and the short label fits on
/// a scrolling chip row instead of clipping mid-word.
struct SageClearFilterChip: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption.weight(.bold))
                Text("Clear")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(HubColor.muted)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.tertiarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .fixedSize()
        .accessibilityLabel("Clear filter")
    }
}

/// Compact one-line capsule chip for a horizontally-scrolling summary row
/// (Groceries' "left to buy"/aisle/Insights row, To-Dos' Overdue/Due
/// today/Upcoming row — TestFlight 11501) — a lighter-weight alternative to
/// `SageSummaryTile`'s full block, sized for a decluttered header where the
/// list's real rows should start near the top instead of below several
/// fixed-height tiles. Tappable the same way `SageSummaryTile` is
/// (interaction #2): a deepened, white-on-tint fill marks an applied
/// filter, a plain tinted-text capsule otherwise.
struct SageSummaryChip: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.homeWowType) private var wow
    var systemImage: String? = nil
    var value: String? = nil
    var label: String
    var tint: Color
    var isSelected: Bool = false
    var action: (() -> Void)? = nil

    var body: some View {
        Group {
            if let action {
                Button(action: action) { chipBody }
                    .buttonStyle(.plain)
            } else {
                chipBody
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var chipBody: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption.weight(.bold))
            }
            if let value {
                Text(value)
                    .font(.subheadline.weight(.bold))
            }
            Text(label)
                .font(wow ? .subheadline.weight(.semibold) : .caption.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(isSelected ? .white : tint.readableOnLight(scheme: colorScheme))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            isSelected ? tint.deepened(by: 0.2, scheme: colorScheme) : tint.opacity(0.14),
            in: Capsule()
        )
    }
}

/// Short-lived floating toast offered after a swipe-to-complete or
/// checkbox tap on a Groceries/To-Dos row (interaction #4) — sits above the
/// floating tab bar via `sageUndoToast(_:onUndo:)` rather than inline in
/// the list, since the row it refers to may already have animated away.
/// Reuses `QuickLogUndo`'s plain message+revert shape (see `HubTheme.swift`)
/// rather than a new type, since the undo itself has nothing
/// grocery/to-do-specific about it.
struct SageUndoToast: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var undo: QuickLogUndo
    var onUndo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Label(undo.message, systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button("Undo", action: onUndo)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(HubColor.amber)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 44)
        .background(HubColor.ink.opacity(0.94), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
        .shadow(color: .black.opacity(0.22), radius: 12, y: 6)
        .transition(Motion.toast(reduceMotion))
    }
}

/// Shared "Diaper" quick-log tile for Home's "<Name>" card and Kids' "Right
/// now" row. Tapping used to reveal an inline Wet/Dirty/Both button row,
/// which grew this tile to roughly twice its neighbors' height with three
/// labels squeezed too narrow to read (TestFlight 8301); a
/// `confirmationDialog` fixed that, but TestFlight 8401 (dark mode) found
/// its Wet/Dirty/Both button labels nearly invisible — they're drawn by the
/// system in whatever color the environment's `.tint` resolves to, and the
/// app-wide tint used a deep sage that doesn't lighten for dark mode at all
/// (the opposite of every other token in `HubColor`), reading as dark sage
/// on the dialog's dark glass. `SageDiaperChoiceSheet` below replaces it
/// with a plain sheet whose buttons draw their own fixed-contrast fill, so
/// the choice is readable in both appearances no matter what the ambient
/// tint is.
struct SageDiaperTile: View {
    @Environment(\.homeWowType) private var wow
    var subtitle: String
    var detail: String?
    @Binding var showingChoice: Bool
    var onChoose: (JackDiaperKind) -> Void
    var onLongPress: () -> Void
    /// Long-press on a Wet/Dirty/Both choice opens the full editor with
    /// that kind selected and Add details already expanded.
    var onLongPressKind: (JackDiaperKind) -> Void

    var body: some View {
        SageTile(systemImage: "drop.fill", title: "Diaper", tint: HubColor.plum, action: {
            showingChoice = true
        }) {
            // `lineLimit(2)`, not 1 — a long "Last: 19 hr 37 min ago"
            // subtitle still showed up truncated ("Last: 8 hr a…") on
            // iPhone SE even after `minimumScaleFactor` bottomed out
            // (TestFlight screenshot run 6af66827bcee0892d66ca335).
            // `SageMetrics.tileHeight` already has room for exactly one
            // wrapped extra line by design (see its own doc comment), so
            // letting the text actually use that room instead of forcing
            // one line keeps the meaning visible instead of clipping it.
            Text(subtitle)
                .font(wow ? .body.weight(.semibold) : .subheadline.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.75)
            if let detail {
                Text(detail)
                    .font(wow ? .subheadline : .caption)
                    .foregroundStyle(HubColor.muted)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
            }
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5).onEnded { _ in onLongPress() }
        )
        .accessibilityHint("Tap to choose wet, dirty, or both. Long-press the Diaper button, or long-press Wet, Dirty, or Both, to add color, consistency, and more. After a quick log, use Add details on the confirmation.")
        .sheet(isPresented: $showingChoice) {
            SageDiaperChoiceSheet(onChoose: onChoose, onLongPressKind: onLongPressKind)
        }
    }
}

/// Wet/Dirty/Both picker shown from `SageDiaperTile`. A plain `.sheet`
/// rather than the `confirmationDialog` it replaces (see `SageDiaperTile`'s
/// doc comment for why) — each button paints its own solid, deepened-mauve
/// fill with white text, so it reads the same regardless of the ambient
/// tint or system material behind it.
private struct SageDiaperChoiceSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    var onChoose: (JackDiaperKind) -> Void
    var onLongPressKind: (JackDiaperKind) -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                choiceButton(title: "Wet", systemImage: "drop.fill", kind: .pee)
                choiceButton(title: "Dirty", systemImage: "toilet.fill", kind: .poo)
                choiceButton(title: "Both", systemImage: "2.circle.fill", kind: .both)
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .navigationTitle("Log a diaper")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.height(260)])
        .presentationDragIndicator(.visible)
    }

    private func choiceButton(title: String, systemImage: String, kind: JackDiaperKind) -> some View {
        // Tap vs long-press are attached to the label rather than a Button
        // so a long press doesn't also fire the one-tap log.
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .semibold))
                .accessibilityHidden(true)
            Text(title)
                .font(.headline.weight(.bold))
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, minHeight: 56)
        // `deepened` keeps the mauve fill dark enough for white text to
        // clear ~4.5:1 in both appearances — the same helper
        // `SageSummaryTile` uses for its own white-on-tint fills.
        .background(HubColor.plum.deepened(by: 0.2, scheme: colorScheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            onChoose(kind)
            dismiss()
        }
        .onLongPressGesture(minimumDuration: 0.5) {
            onLongPressKind(kind)
            dismiss()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(title)
        .accessibilityHint("Long-press to add color, consistency, and more")
        .accessibilityIdentifier("diaper-choice-\(title.lowercased())")
    }
}

/// Small rounded stat chip ("8 feeds · 22 oz") used in the Kids "Today" card
/// and anywhere a compact tinted stat summary fits.
struct SageStatPill: View {
    @Environment(\.colorScheme) private var colorScheme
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
        // close to AA-failing against its own faint `tint.opacity(0.14)`
        // fill; `readableOnLight()` adjusts it just enough to pass while
        // still clearly reading as "this tint" rather than switching to ink.
        .foregroundStyle(tint.readableOnLight(scheme: colorScheme))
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

/// Sage gradient hero panel — the "Predicted next feed" card on Kids, reusable for any
/// single-headline-plus-accessory summary.
struct SageHeroCard<Accessory: View>: View {
    @Environment(\.hubFillCardHeight) private var fillCardHeight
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
        .frame(maxWidth: .infinity, maxHeight: fillCardHeight ? .infinity : nil, alignment: .leading)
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
        .hubAnimation(Motion.gentle, value: progress)
        .accessibilityHidden(true)
    }
}

/// One soft rolling hill, as a fraction-based shape so it scales with any
/// frame. `baseline` is the hill's resting height (0 = top of frame, 1 =
/// bottom); `amplitude` is how far above baseline its peak rises.
private struct SageHillShape: Shape {
    var amplitude: CGFloat
    var baseline: CGFloat
    /// Horizontal position of the hill's crest (0 = leading edge, 1 =
    /// trailing edge), so stacked layers roll at different points like the
    /// app icon instead of all peaking dead center.
    var peakX: CGFloat = 0.5

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let baseY = h * baseline
        let peakY = baseY - h * amplitude
        let crest = w * min(max(peakX, 0.1), 0.9)
        var path = Path()
        path.move(to: CGPoint(x: 0, y: h))
        path.addLine(to: CGPoint(x: 0, y: baseY))
        path.addCurve(
            to: CGPoint(x: crest, y: peakY),
            control1: CGPoint(x: crest * 0.45, y: baseY),
            control2: CGPoint(x: crest * 0.6, y: peakY)
        )
        path.addCurve(
            to: CGPoint(x: w, y: baseY),
            control1: CGPoint(x: crest + (w - crest) * 0.4, y: peakY),
            control2: CGPoint(x: crest + (w - crest) * 0.55, y: baseY)
        )
        path.addLine(to: CGPoint(x: w, y: h))
        path.closeSubpath()
        return path
    }
}

/// The app icon's amber sun motif — a solid disc with a cream dashed ring
/// inside. Broken out from `SageHillsHeader` (which places one at its own
/// top-trailing spot) so it's reusable on its own if a screen ever needs
/// the motif somewhere else.
struct SageSunMark: View {
    var size: CGFloat = 34
    /// Fixed cream for the dashed ring, matching the app icon in both
    /// appearances — `HubColor.canvas` turns near-black in dark mode, which
    /// made the ring (and the sun's icon read) disappear on the dark canvas.
    private static let ringCream = Color(red: 0xF7 / 255, green: 0xF1 / 255, blue: 0xE8 / 255)

    var body: some View {
        ZStack {
            Circle()
                .fill(HubColor.amber)
            Circle()
                .inset(by: 4)
                .stroke(Self.ringCream.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 3.5]))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Night counterpart to `SageSunMark` — a soft cream moon with a crescent
/// bite and a faint glow halo, for every screen that uses the hills/sun
/// motif once it's dark out (item 5 of the night-mode pass). The "bite"
/// is a `HubColor.canvas`-colored circle offset over the moon disc rather
/// than a path-based crescent, since every place this appears
/// (`SageHillsHeader`) sits directly on the plain canvas with nothing else
/// behind it, so the two colors always line up.
struct SageMoonMark: View {
    var size: CGFloat = 34
    private static let moonCream = Color(red: 0xEC / 255, green: 0xE8 / 255, blue: 0xE1 / 255)

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Self.moonCream.opacity(0.3), Self.moonCream.opacity(0)],
                        center: .center,
                        startRadius: size * 0.15,
                        endRadius: size * 0.95
                    )
                )
                .frame(width: size * 1.9, height: size * 1.9)
            Circle()
                .fill(Self.moonCream)
                .overlay(alignment: .center) {
                    Circle()
                        .fill(HubColor.canvas)
                        .frame(width: size * 0.8, height: size * 0.8)
                        .offset(x: size * 0.28, y: -size * 0.12)
                }
                .clipShape(Circle())
                .frame(width: size, height: size)
        }
        .accessibilityHidden(true)
    }
}

/// A handful of small night-sky stars for `SageHillsHeader`'s dark
/// appearance — fixed fractional positions so they read as a scattered
/// sky rather than a pattern, kept away from the moon's top-trailing spot.
private struct SageStarsOverlay: View {
    private struct Star {
        let x: CGFloat
        let y: CGFloat
        let size: CGFloat
        let opacity: Double
    }

    private static let stars: [Star] = [
        Star(x: 0.08, y: 0.18, size: 3, opacity: 0.8),
        Star(x: 0.22, y: 0.40, size: 2, opacity: 0.55),
        Star(x: 0.40, y: 0.14, size: 2.5, opacity: 0.7),
        Star(x: 0.58, y: 0.30, size: 2, opacity: 0.5),
        Star(x: 0.78, y: 0.16, size: 2.5, opacity: 0.65),
    ]

    var body: some View {
        GeometryReader { proxy in
            ForEach(Array(Self.stars.enumerated()), id: \.offset) { _, star in
                Circle()
                    .fill(Color.white.opacity(star.opacity))
                    .frame(width: star.size, height: star.size)
                    .position(x: proxy.size.width * star.x, y: proxy.size.height * star.y)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Soft hills + dashed sun motif echoing the app icon, used as a subtle
/// background behind screen headers. `showsSun` and `opacity` let lighter
/// headers (Groceries, Schedule, Settings) reuse the same shape at a lower
/// weight than the full Kids header. In dark mode the sun becomes a moon,
/// the hills dim down, and a few stars appear — see `SageMoonMark`/
/// `SageStarsOverlay`.
struct SageHillsHeader: View {
    @Environment(\.colorScheme) private var colorScheme
    var height: CGFloat = 150
    var showsSun: Bool = true
    var opacity: Double = 1
    /// Gap between the sun/moon and the header's trailing edge. Compact
    /// heroes pass a little more so the sun never meets the clipped corner.
    var sunTrailingPadding: CGFloat = 28

    var body: some View {
        ZStack(alignment: .topTrailing) {
            GeometryReader { proxy in
                ZStack {
                    // Back to front: a faint terracotta hint far right,
                    // the big sage hill, sand in the middle, mauve in
                    // front — the app icon's palette, mostly green.
                    SageHillShape(amplitude: 0.30, baseline: 0.62, peakX: 0.88)
                        .fill(HubColor.terracotta.opacity(0.16))
                    SageHillShape(amplitude: 0.30, baseline: 0.68, peakX: 0.30)
                        .fill(HubColor.sage.opacity(0.38))
                    SageHillShape(amplitude: 0.14, baseline: 0.84, peakX: 0.42)
                        .fill(HubColor.amber.opacity(0.22))
                    SageHillShape(amplitude: 0.22, baseline: 0.92, peakX: 0.74)
                        .fill(HubColor.plum.opacity(0.24))
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                // Dimmer hills at night (item 5) — the daytime palette at
                // full strength read too lively for a 3 AM feed. Raised from
                // 0.55 — stacked on top of each hill's own 0.16-0.38 fill
                // opacity, that left the hills reading as nearly invisible
                // against the dark canvas rather than just "dimmer" (Nov 15
                // feedback: "the horizon hills blend into the background").
                .opacity(colorScheme == .dark ? 0.85 : 1)
                if colorScheme == .dark {
                    SageStarsOverlay()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
            if showsSun {
                // Sits in the open sky at the top-trailing corner, above
                // the hill crests; headers keep their own text/controls
                // outside this band so nothing collides with it.
                Group {
                    if colorScheme == .dark {
                        SageMoonMark(size: min(52, height * 0.34))
                    } else {
                        SageSunMark(size: min(52, height * 0.34))
                    }
                }
                .padding(.top, 12)
                .padding(.trailing, sunTrailingPadding)
            }
        }
        .frame(height: height)
        .opacity(opacity)
        .clipShape(RoundedRectangle(cornerRadius: SageMetrics.cardRadius, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Full hills-and-sun header used atop Groceries/Pantry, To-Dos, and
/// Schedule — the same weight of sky band as the Kids tab's own hero (not
/// the old faint 68pt strip with no sun), with the tab's one real headline
/// — "6 items to get", "2 overdue", "2 events today" — sitting in the
/// clean cream zone below it rather than overlaid on the busy hill color.
/// There's no second, redundant "Groceries"/"To-Dos" label here:
/// `navigationTitle` (set by `sageBrandToolbar`) already carries that
/// string for the back button and VoiceOver, and the mockups never show it
/// twice on screen either. Sans-serif per the type rule — none of these
/// headlines are the wordmark, a greeting, or a kid's name.
struct SageScreenHeader: View {
    var headline: String

    init(_ headline: String) {
        self.headline = headline
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SageHillsHeader(height: 150)
            Text(headline)
                .font(.title3.weight(.bold))
                .foregroundStyle(HubColor.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 16)
        }
        .padding(.top, 2)
        .padding(.bottom, 6)
    }
}

/// Small tinted rounded-square icon — the Settings-row counterpart to
/// `SymbolBadge`'s circle, used as the leading glyph throughout the
/// Sage-redesigned Settings tab.
struct SageRowIcon: View {
    @Environment(\.colorScheme) private var colorScheme
    var systemImage: String
    var tint: Color
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            // Stronger at night — same "muddy" faint-wash issue as the
            // Feed/Sleep/Diaper tile icons (Nov 15 feedback).
            .background(tint.opacity(colorScheme == .dark ? 0.24 : 0.16), in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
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
                    .foregroundStyle(HubColor.textTertiary)
            }
        }
        .buttonStyle(.plain)
    }
}

/// Round kid photo for the Kids tab header, falling back to a tinted
/// monogram when no photo has been set — mirrors `Avatar`'s thumbnail/
/// initials fallback pattern for `FamilyContact`.
struct SageKidAvatar: View {
    @Environment(\.colorScheme) private var colorScheme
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
                    // `sageHeroEnd` only gets *darker* in dark mode (it's
                    // tuned for white text on its own gradient, not general
                    // use) — on the dark-brown `HubColor.card` here that was
                    // dark-on-dark and unreadable (same bug class as the
                    // diaper dialog). Plain `sage` lightens in dark mode, so
                    // it stays legible while keeping the same hue.
                    Text(initials)
                        .font(.system(size: size * 0.38, weight: .bold, design: .rounded))
                        .foregroundStyle(colorScheme == .dark ? HubColor.sage : HubColor.sageHeroEnd)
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
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(fill, in: Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }

    // Dark mode only — the muted dark-mode sage token is too light for a
    // white label to clear ~4.5:1 at full strength; `deepened` (the same
    // helper `SageSummaryTile`/the diaper sheet use for their own
    // white-on-tint fills) darkens just the fill, not the label. Light
    // mode's fill is untouched.
    private var fill: Color {
        colorScheme == .dark ? HubColor.sage.deepened(by: 0.2, scheme: .dark) : HubColor.sage
    }
}

/// Secondary pill button — tinted sage outline on a sage wash.
struct SageSecondaryButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.bold))
            .foregroundStyle(textColor)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(HubColor.sage.opacity(0.12), in: Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
    }

    // Dark mode only — same `readableOnLight` bump `SageStatPill` uses for
    // tint-as-text against its own faint wash; light mode's label color is
    // untouched.
    private var textColor: Color {
        colorScheme == .dark ? HubColor.sage.readableOnLight(scheme: .dark) : HubColor.sage
    }
}

extension ButtonStyle where Self == SagePrimaryButtonStyle {
    static var sagePrimary: SagePrimaryButtonStyle { SagePrimaryButtonStyle() }
}

extension ButtonStyle where Self == SageSecondaryButtonStyle {
    static var sageSecondary: SageSecondaryButtonStyle { SageSecondaryButtonStyle() }
}

/// A completed sleep's span for `SageTodayTimelineChart`, already clamped to
/// today (0...24 hours since local midnight) by the caller.
struct SageTodaySleepSpan: Identifiable {
    let id = UUID()
    var startHour: Double
    var endHour: Double

    /// `endHour`, floored to a sliver past `startHour` so a zero-duration
    /// (or clock-rounded) nap still draws a visible bar — wide enough
    /// (~15 minutes) to actually show up against the chart's 24-hour
    /// width instead of disappearing to a hairline.
    var xEnd: Double { max(endHour, startHour + 0.25) }
}

/// One feed or diaper tick on `SageTodayTimelineChart`'s timeline,
/// precomputed so the chart body is a flat `ForEach` over `Identifiable`
/// values instead of `Array(_.enumerated())`.
private struct SageTimelineMark: Identifiable {
    let id: Int
    let hour: Double
}

/// Plain 12a-12a timeline of today's logs — sleep as sage bars spanning
/// their real duration, feeds as short amber tick marks, diapers as small
/// mauve dots — replacing a smoothed, per-series-normalized area chart that
/// could draw a single tall spike for one data point in an otherwise empty
/// hour (TestFlight 8001: "graph is all messed up"). Every mark's position
/// and the sleep bars' widths come directly from real hour-of-day values, so
/// nothing here is normalized/exaggerated relative to the rest of the day.
struct SageTodayTimelineChart: View {
    var sleepSpans: [SageTodaySleepSpan]
    var feedHours: [Double]
    var diaperHours: [Double]
    var sleepColor: Color
    var feedColor: Color
    var diaperColor: Color

    /// Three fixed swimlanes, named rather than numeric, so Charts always
    /// reserves all three rows even on a day missing one kind of entry
    /// entirely (e.g. no feeds logged yet) instead of the remaining lanes
    /// drifting to fill the gap.
    private static let lanes = ["Diaper", "Feed", "Sleep"]
    private var hourTicks: [Double] { [0.0, 6.0, 12.0, 18.0, 24.0] }

    var body: some View {
        Chart {
            sleepMarks(sleepSpans)
            feedMarks(Self.timelineMarks(for: feedHours))
            diaperMarks(Self.timelineMarks(for: diaperHours))
        }
        .chartXScale(domain: 0.0...24.0)
        .chartYScale(domain: Self.lanes)
        .chartXAxis {
            AxisMarks(values: hourTicks) { value in
                AxisValueLabel {
                    Text(hourAxisLabel(for: value))
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(HubColor.muted)
                AxisGridLine()
                    .foregroundStyle(HubColor.muted.opacity(0.18))
            }
        }
        .chartYAxis(.hidden)
        .accessibilityHidden(true)
    }

    @ChartContentBuilder
    private func sleepMarks(_ spans: [SageTodaySleepSpan]) -> some ChartContent {
        ForEach(spans) { span in
            BarMark(
                xStart: .value("Start", span.startHour),
                xEnd: .value("End", span.xEnd),
                y: .value("Lane", "Sleep")
            )
            .foregroundStyle(sleepColor)
            .cornerRadius(3)
        }
    }

    @ChartContentBuilder
    private func feedMarks(_ marks: [SageTimelineMark]) -> some ChartContent {
        ForEach(marks) { mark in
            PointMark(
                x: .value("Hour", mark.hour),
                y: .value("Lane", "Feed")
            )
            .foregroundStyle(feedColor)
            .symbol(.square)
            .symbolSize(22)
        }
    }

    @ChartContentBuilder
    private func diaperMarks(_ marks: [SageTimelineMark]) -> some ChartContent {
        ForEach(marks) { mark in
            PointMark(
                x: .value("Hour", mark.hour),
                y: .value("Lane", "Diaper")
            )
            .foregroundStyle(diaperColor)
            .symbolSize(28)
        }
    }

    private static func timelineMarks(for hours: [Double]) -> [SageTimelineMark] {
        var result: [SageTimelineMark] = []
        for (index, hour) in hours.enumerated() {
            result.append(SageTimelineMark(id: index, hour: hour))
        }
        return result
    }

    private func hourAxisLabel(for value: AxisValue) -> String {
        guard let hour = value.as(Double.self) else { return "" }
        return hourLabel(Int(hour))
    }

    private func hourLabel(_ hour: Int) -> String {
        switch hour {
        case 0, 24: return "12a"
        case 6: return "6a"
        case 12: return "12p"
        case 18: return "6p"
        default: return "\(hour)"
        }
    }
}

// MARK: - Sage list and filter controls (TestFlight 29901 polish)
//
// One shared look for the To-Dos, Chores, and Groceries headers and lists:
// a Sage segmented control instead of system-blue pills, one height of
// filter chip, card lists with hairline dividers that line up with the
// row text, and a section header with an icon, a title, and a count.

extension HubColor {
    /// Soft divider between rows in a Sage card list, and the stroke around
    /// unselected chips and the add field. Lighter than the system
    /// separator, which read as heavy grey lines on the cream cards.
    static var hairline: Color { HubColor.ink.opacity(0.09) }
}

/// One option in a `SageSegmentedControl`.
struct SageSegment<Value: Hashable>: Identifiable {
    var value: Value
    var title: String
    var badge: Int? = nil
    var accessibilityIdentifier: String? = nil

    var id: String { title }
}

/// Two- or three-option switch in the Sage palette: a soft track with a
/// card-colored thumb under the selected option. Replaces the loose
/// system-blue `FilterChip` pills that used to pick To-Dos or Chores, and
/// the system segmented picker on Groceries.
struct SageSegmentedControl<Value: Hashable>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var thumbNamespace
    var segments: [SageSegment<Value>]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 4) {
            ForEach(segments) { segment in
                segmentButton(segment)
            }
        }
        .padding(4)
        .background(trackFill, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(HubColor.hairline, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var trackFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.06) : HubColor.sage.opacity(0.12)
    }

    private func segmentButton(_ segment: SageSegment<Value>) -> some View {
        let isSelected = segment.value == selection
        return Button {
            hubWithAnimation(Motion.snappy, reduceMotion: reduceMotion) {
                selection = segment.value
            }
        } label: {
            segmentLabel(segment, isSelected: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(segment.accessibilityIdentifier ?? "sage.segment.\(segment.title)")
    }

    private func segmentLabel(_ segment: SageSegment<Value>, isSelected: Bool) -> some View {
        HStack(spacing: 6) {
            Text(segment.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let badge = segment.badge, badge > 0 {
                Text("\(badge)")
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Color.white : HubColor.sage.readableOnLight(scheme: colorScheme))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        isSelected ? HubColor.sage.deepened(by: 0.2, scheme: colorScheme) : HubColor.sage.opacity(0.18),
                        in: Capsule()
                    )
            }
        }
        .foregroundStyle(isSelected ? HubColor.ink : HubColor.muted)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 36)
        .background {
            if isSelected {
                thumb
            }
        }
        .contentShape(Capsule())
    }

    @ViewBuilder
    private var thumb: some View {
        if reduceMotion {
            thumbShape
        } else {
            thumbShape
                .matchedGeometryEffect(id: "sageSegmentThumb", in: thumbNamespace)
        }
    }

    private var thumbShape: some View {
        Capsule()
            .fill(HubColor.card)
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.10), radius: 4, y: 1)
    }
}

/// Chip-shaped label for a `Menu` that sits at the end of a `FilterChip`
/// row — the person filter on To-Dos. Same height, padding, and colors as
/// `FilterChip`, plus a small chevron so it reads as a menu. "Active"
/// (a person or Unassigned is picked) uses the selected Sage fill.
struct SageMenuChipLabel: View {
    @Environment(\.colorScheme) private var colorScheme
    var systemImage: String
    var title: String
    var isActive: Bool

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.caption2.weight(.bold))
                .accessibilityHidden(true)
        }
        .foregroundStyle(isActive ? Color.white : HubColor.ink)
        .padding(.horizontal, 14)
        .frame(minHeight: 36)
        .background {
            SageChipBackground(isSelected: isActive)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .fixedSize()
    }
}

/// The capsule behind `FilterChip` and `SageMenuChipLabel`: deepened sage
/// when selected (white text stays readable), otherwise the card fill with
/// a hairline so unselected chips read as quiet, even outlines rather than
/// grey blobs.
struct SageChipBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    var isSelected: Bool

    var body: some View {
        if isSelected {
            Capsule()
                .fill(HubColor.sage.deepened(by: 0.2, scheme: colorScheme))
        } else {
            Capsule()
                .fill(HubColor.card)
                .overlay {
                    Capsule()
                        .strokeBorder(HubColor.hairline, lineWidth: 1)
                }
        }
    }
}

/// Section header for a Sage card list: a tinted icon square, the title,
/// a count badge, an optional status line, and an optional trailing
/// control (for example an add button or an options menu).
struct SageListSectionHeader<Trailing: View>: View {
    @Environment(\.hubIPadWide) private var iPadWide
    var systemImage: String
    var title: String
    var count: Int? = nil
    var tint: Color = HubColor.sage
    var subtitle: String? = nil
    var subtitleTint: Color = HubColor.muted
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        if iPadWide {
            HStack(spacing: 10) {
                SageRowIcon(systemImage: systemImage, tint: tint, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.headline)
                            .foregroundStyle(HubColor.ink)
                            .lineLimit(1)
                        if let count {
                            SageCountBadge(count: count)
                        }
                    }
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(subtitleTint)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                trailing()
            }
            .frame(minHeight: 44)
            .textCase(nil)
        } else {
            // Direction B "Warm & Clear": subtle inline icon + title + plain muted count.
            HStack(spacing: 7) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HubColor.muted)
                            .lineLimit(1)
                        if let count {
                            Text("\(count)")
                                .font(.subheadline.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(HubColor.textSecondary)
                        }
                    }
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(subtitleTint)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                trailing()
            }
            .frame(minHeight: 34)
            .textCase(nil)
        }
    }
}

extension SageListSectionHeader where Trailing == EmptyView {
    init(systemImage: String, title: String, count: Int? = nil, tint: Color = HubColor.sage, subtitle: String? = nil, subtitleTint: Color = HubColor.muted) {
        self.init(systemImage: systemImage, title: title, count: count, tint: tint, subtitle: subtitle, subtitleTint: subtitleTint, trailing: { EmptyView() })
    }
}

/// Small neutral count pill used in section headers.
struct SageCountBadge: View {
    var count: Int

    var body: some View {
        Text("\(count)")
            .font(.caption.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(HubColor.muted)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(HubColor.ink.opacity(0.07), in: Capsule())
    }
}

/// Small round icon for a header button or menu (add, options). The glyph
/// is drawn in a 30pt circle but the tap target stays 44pt.
struct SageCircleIconLabel: View {
    var systemImage: String
    var tint: Color = HubColor.muted

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(tint)
            .frame(width: 30, height: 30)
            .background(tint.opacity(0.14), in: Circle())
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// Compact hero for list tabs (To-Dos, Chores): a shorter hills band with
/// the sun well inside the frame, the tab's one headline, and an optional
/// accessory such as the tappable summary chips. Sits on the canvas, so
/// the list cards below stay the quieter layer.
struct SageCompactHero<Accessory: View>: View {
    var headline: String
    var hillsHeight: CGFloat = 96
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SageHillsHeader(height: hillsHeight, sunTrailingPadding: 32)
            Text(headline)
                .font(.title3.weight(.bold))
                .foregroundStyle(HubColor.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 16)
                .accessibilityAddTraits(.isHeader)
            accessory()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
        .padding(.bottom, 2)
    }
}

extension SageCompactHero where Accessory == EmptyView {
    init(headline: String, hillsHeight: CGFloat = 96) {
        self.init(headline: headline, hillsHeight: hillsHeight, accessory: { EmptyView() })
    }
}

/// Card-list row styling: card fill, soft hairline divider, and even
/// insets. Pair with `sageSeparatorAligned()` on the row's text so the
/// divider starts under the text, not under the checkbox.
struct SageListRowModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listRowBackground(HubColor.card)
            .listRowSeparatorTint(HubColor.hairline)
            .listRowInsets(EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 14))
    }
}

/// The floating "Add a to-do" / "Add an item" field: a rounded card with a
/// hairline and a soft shadow, inset from the screen edges so it sits just
/// above the tab bar like part of the screen instead of a grey bar.
struct SageAddFieldModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.hubIPadWide) private var iPadWide

    func body(content: Content) -> some View {
        let radius: CGFloat = iPadWide ? 16 : 26
        content
            .padding(.leading, iPadWide ? 16 : 18)
            .padding(.trailing, iPadWide ? 4 : 6)
            .frame(minHeight: iPadWide ? 50 : 52)
            .background(HubColor.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(colorScheme == .dark ? HubColor.cardStroke : HubColor.hairline, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.0 : 0.07), radius: 10, y: 3)
            .padding(.horizontal, iPadWide ? HubIPadMetrics.listPadding : 16)
            .padding(.top, 6)
            .padding(.bottom, 8)
    }
}

/// Pinned top bar behind the To-Dos/Chores switch and filter chips: the
/// same material as before, with a soft hairline instead of a full
/// system divider.
struct SagePinnedBarModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(HubColor.hairline)
                    .frame(height: 1)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func sageListRow() -> some View {
        modifier(SageListRowModifier())
    }

    /// Starts the list row divider at this view's leading edge.
    func sageSeparatorAligned() -> some View {
        alignmentGuide(.listRowSeparatorLeading) { dimensions in
            dimensions[.leading]
        }
    }

    func sageAddField() -> some View {
        modifier(SageAddFieldModifier())
    }

    func sagePinnedBar() -> some View {
        modifier(SagePinnedBarModifier())
    }
}

/// Shared add button for the floating add fields: a sage plus with a
/// 44pt target.
struct SageAddButtonLabel: View {
    @Environment(\.hubIPadWide) private var iPadWide

    var body: some View {
        if iPadWide {
            Image(systemName: "plus.circle.fill")
                .font(.title2)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(HubColor.sage)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        } else {
            Image(systemName: "plus")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(HubColor.sage, in: Circle())
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
    }
}
