import SwiftUI
import UIKit

/// Hearth palette: a warm paper journal. Every color is built in code with a
/// light and a dark variant (no asset-catalog lookups), so it follows the
/// System / Light / Dark appearance setting automatically.
enum HearthPalette {
    static func rgb(_ hex: UInt32, alpha: CGFloat = 1) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

    /// `darkHighContrast` is used in place of `dark` when the system
    /// "Increase Contrast" accessibility setting is on (`accessibilityContrast
    /// == .high`) — reading that trait here, inside the dynamic-color
    /// closure UIKit already re-invokes on every trait change, means every
    /// call site gets the boost for free instead of each view needing its
    /// own `@Environment(\.colorSchemeContrast)` check. Light mode never
    /// branches on it, matching the "don't touch light mode" rule — only
    /// dark has room to go brighter without blowing past the paper look.
    static func dynamic(light: UInt32, dark: UInt32, darkHighContrast: UInt32? = nil) -> UIColor {
        UIColor { trait in
            guard trait.userInterfaceStyle == .dark else { return rgb(light) }
            if trait.accessibilityContrast == .high, let darkHighContrast {
                return rgb(darkHighContrast)
            }
            return rgb(dark)
        }
    }

    /// A color whose *light* appearance passes through some other dynamic
    /// `UIColor` untouched (e.g. a system label color, so a call site that
    /// swaps in this token sees zero light-mode change) while dark mode gets
    /// a fixed, contrast-checked value of our own — for replacing a raw
    /// `.secondary`/`.tertiary` style whose system dark value doesn't clear
    /// WCAG AA against our custom warm-charcoal canvas/card (TestFlight
    /// dark-mode pass, Nov 2026: tertiary-style text measured ~2.4:1 against
    /// `card`, well under the 4.5:1 bar).
    static func dynamicText(systemLight: UIColor, dark: UInt32, darkHighContrast: UInt32) -> UIColor {
        UIColor { trait in
            guard trait.userInterfaceStyle == .dark else {
                return systemLight.resolvedColor(with: trait)
            }
            return rgb(trait.accessibilityContrast == .high ? darkHighContrast : dark)
        }
    }

    /// Cream paper / deep warm charcoal (a soft green-brown, not a cool
    /// near-black) — TestFlight dark-mode feedback (8401) called the old
    /// near-black/espresso dark canvas too harsh for a late-night feed; this
    /// keeps the same warm family as the light paper instead of going cold.
    static let canvas = dynamic(light: 0xF7F1E8, dark: 0x1C1F1B)
    /// Lighter paper for cards / one step up from `canvas` so a card still
    /// reads as a distinct surface without a hard edge. Nudged up from
    /// `0x262A25` (Nov 15 feedback: the kid card on Home "barely separates from
    /// the page background" at night — the old value measured only ~1.14:1
    /// against `canvas`, essentially invisible as a surface boundary); paired
    /// with the new `cardStroke` hairline below rather than pushed further,
    /// so the card still reads as a quiet step up, not a bright block.
    static let card = dynamic(light: 0xFFFBF5, dark: 0x32362F)
    static let terracotta = dynamic(light: 0xC8553D, dark: 0xAF6B5B)
    static let sage = dynamic(light: 0x7A9E7E, dark: 0x7E9580)
    // Off-white cream rather than stark white — stays legible without the
    // glare of pure white text on the deep charcoal canvas.
    static let ink = dynamic(light: 0x2B2622, dark: 0xECE8E1)
    // Warm gray — brightened back up from a dimmer 0xA8A398 (TestFlight
    // screenshot run 6af66827bcee0892d66ca335: secondary text read as
    // "rust/brown on near-black, almost unreadable" at 3 AM). That dimmer
    // value only ever has to clear ~4.5:1 against plain dark-mode `canvas`/
    // `card`; 3 AM mode's own red-shift/desaturate/darken pass in
    // `NightModeHost` (`ErdahlFamilyHubApp.swift`) stacks *on top* of
    // whatever this token already is, so a value tuned only for plain dark
    // mode had no headroom left once that pass also darkened it — plain
    // dark mode alone was fine; 3 AM mode on top of it wasn't. This still
    // reads as a clearly dimmer "muted" step below `ink` in plain dark
    // mode; `NightModeHost`'s own pass was softened too (see its doc
    // comment) so together they land around ~3.8:1 at 3 AM instead of
    // ~1.8:1.
    //
    // Nudged brighter again (0xBFB6A9 → 0xC9C0B2) in the Nov 2026 pass — the
    // weather "H:/L:" readout and kid-age caption on Home read fine on paper
    // (~7-8:1) but a screenshot review still called them dim, so this adds
    // headroom rather than sitting right at the old value; `darkHighContrast`
    // goes brighter still under Increase Contrast.
    static let muted = dynamic(light: 0x6E6359, dark: 0xC9C0B2, darkHighContrast: 0xE6DED1)
    /// Hearth accent set: warm, muted tones for tinting feature areas (see
    /// `HubColor`'s `section*` tokens) so each part of the app reads as part
    /// of the same cream/terracotta/sage world instead of mixing in system
    /// blue/green/purple/etc.
    ///
    /// Every dark variant below is ~20-25% dimmer/less saturated than a
    /// plain hue-preserving dark mode would give (the "muted accents at
    /// night" pass) — full-strength light-mode hues read as neon against
    /// the deep charcoal canvas. Used bare (icons, chart marks) they still
    /// clear ~4:1-5:1 against `canvas`/`card`; as *text* every call site
    /// already goes through `readableOnLight`/`deepened`, which brighten or
    /// darken further and land comfortably past 4.5:1 — see those helpers.
    static let ochre = dynamic(light: 0xC9A04A, dark: 0xAC945F)
    static let dustyBlue = dynamic(light: 0x6F8FA6, dark: 0x788C99)
    static let plum = dynamic(light: 0x8C6A7E, dark: 0x8C7582)
    static let clay = dynamic(light: 0xB9786A, dark: 0xA57F76)
    static let moss = dynamic(light: 0x8A8F5A, dark: 0x888B67)
    /// Thread color for the stitched card edge. Near-invisible in dark mode
    /// — a heavy dashed outline was exactly the "busy at night" look the
    /// dark-mode pass wants gone; cards separate by the canvas/card tone
    /// step instead (see `HearthCardModifier`'s shadow, also near-zero).
    static let stitch = UIColor { trait in
        trait.userInterfaceStyle == .dark ? rgb(0xAF6B5B, alpha: 0.08) : rgb(0xC8553D, alpha: 0.28)
    }
    /// Dark-only 1pt hairline for card surfaces (Nov 15 feedback: cards need a
    /// visible edge at night, not just the faint `card`/`canvas` tone step).
    /// Clear in light mode — every light-mode card keeps its existing
    /// `stitch` dashed border or no border at all, unchanged. `ink` at ~45%
    /// alpha over `card` measures ~3.35:1, clearing the 3:1 bar for a
    /// decorative border; the Increase Contrast step goes to ~60% (~4.7:1).
    static let cardStroke = UIColor { trait in
        guard trait.userInterfaceStyle == .dark else { return .clear }
        let alpha: CGFloat = trait.accessibilityContrast == .high ? 0.6 : 0.45
        return rgb(0xECE8E1, alpha: alpha)
    }
    /// Replacement for a raw `.foregroundStyle(.secondary)`/`Color.secondary`
    /// call site whose dark value is fine on paper (~5.3-5.85:1 against
    /// `canvas`/`card`) but was still called out as dim (Nov 15 feedback, kid-age
    /// caption on Home) — light passes through `UIColor.secondaryLabel`
    /// untouched (zero light-mode change) while dark uses the same
    /// contrast-checked value as `muted` for extra headroom.
    static let textSecondary = dynamicText(systemLight: .secondaryLabel, dark: 0xC9C0B2, darkHighContrast: 0xE6DED1)
    /// Replacement for a raw `.foregroundStyle(.tertiary)`/`Color.tertiary`
    /// call site — unlike `.secondary`, `.tertiary`'s dark value measured
    /// ~2.4:1 against `canvas`/`card`, well under even the 3:1 bar for
    /// decorative icons (TestFlight dark-mode pass, Nov 2026). Light passes
    /// through `UIColor.tertiaryLabel` untouched.
    static let textTertiary = dynamicText(systemLight: .tertiaryLabel, dark: 0xA39D90, darkHighContrast: 0xC2BBAE)
    /// Warm amber accent for the Nordic Sage redesign (countdown rings,
    /// "Feed" tiles, hero highlights) — see `SageKit.swift`.
    static let amber = dynamic(light: 0xDE9B4C, dark: 0xB59064)
    /// Deeper sage pair for `SageHeroCard`'s gradient. Plain `sage` is
    /// light enough that the card's white headline/chip text read as
    /// low-contrast white-on-white; this pair stays recognizably sage
    /// while giving white text room to pass WCAG AA.
    static let sageHeroStart = dynamic(light: 0x587B5D, dark: 0x3C5744)
    static let sageHeroEnd = dynamic(light: 0x4E7058, dark: 0x2E4536)
}

enum HubColor {
    static let canvas = Color(uiColor: HearthPalette.canvas)
    static let card = Color(uiColor: HearthPalette.card)
    static let terracotta = Color(uiColor: HearthPalette.terracotta)
    static let sage = Color(uiColor: HearthPalette.sage)
    static let ink = Color(uiColor: HearthPalette.ink)
    static let muted = Color(uiColor: HearthPalette.muted)
    static let stitch = Color(uiColor: HearthPalette.stitch)
    static let cardStroke = Color(uiColor: HearthPalette.cardStroke)
    static let textSecondary = Color(uiColor: HearthPalette.textSecondary)
    static let textTertiary = Color(uiColor: HearthPalette.textTertiary)
    static let ochre = Color(uiColor: HearthPalette.ochre)
    static let dustyBlue = Color(uiColor: HearthPalette.dustyBlue)
    static let plum = Color(uiColor: HearthPalette.plum)
    static let clay = Color(uiColor: HearthPalette.clay)
    static let moss = Color(uiColor: HearthPalette.moss)
    static let amber = Color(uiColor: HearthPalette.amber)
    static let sageHeroStart = Color(uiColor: HearthPalette.sageHeroStart)
    static let sageHeroEnd = Color(uiColor: HearthPalette.sageHeroEnd)
    static let ben = Color("HubBen")
    static let jordyn = Color("HubJordyn")

    /// One Hearth tint per feature area, so a card or icon reads as
    /// belonging to that part of the app wherever it shows up (Home stat
    /// tiles, section headers, charts, swipe actions, filter chips, …).
    /// `sectionHome` and `sectionAsk` used to be `terracotta` — a big part of
    /// why 7801 read as "lots of red tones" even outside the UP NEXT card —
    /// so both moved to sage/amber to match the colorful-but-not-red Sage
    /// palette; `sectionKids`/`sectionFamily`/etc. are untouched since they
    /// only ever show up as small icon tints on the baby's own detail
    /// sub-screens, not as prominent blocks.
    static let sectionHome = sage
    static let sectionSchedule = dustyBlue
    static let sectionTodos = ochre
    static let sectionGroceries = sage
    static let sectionPantry = moss
    static let sectionKids = clay
    static let sectionFamily = plum
    // Was `amber` — TestFlight 8301 flagged the tab bar's Ask button (an
    // orange sparkle circle) as not matching the rest of the app, which
    // uses sage as its one consistent brand accent; Ask's send
    // button/chips/badge all read off this token, so flipping it here
    // retints the whole Ask sheet to match without touching each call site.
    static let sectionAsk = sage
    static let sectionSettings = muted
    static let sectionWiFi = dustyBlue
}

enum HearthFont {
    /// New York (system serif) at a Dynamic Type text style; falls back to the
    /// plain system font if the serif design is unavailable. Never force-unwraps.
    static func uiSerif(_ style: UIFont.TextStyle, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.preferredFont(forTextStyle: style)
        let weighted = UIFont.systemFont(ofSize: base.pointSize, weight: weight)
        guard let descriptor = weighted.fontDescriptor.withDesign(.serif) else { return weighted }
        return UIFont(descriptor: descriptor, size: base.pointSize)
    }
}

enum HubAppearance {
    static func install() {
        let canvas = HearthPalette.canvas
        let card = HearthPalette.card
        UITableView.appearance().backgroundColor = canvas
        UICollectionView.appearance().backgroundColor = canvas
        UITableViewCell.appearance().backgroundColor = card

        // Navigation titles: New York serif in ink.
        let ink = HearthPalette.ink
        let titleAttributes: [NSAttributedString.Key: Any] = [
            .font: HearthFont.uiSerif(.headline, weight: .semibold),
            .foregroundColor: ink
        ]
        let largeTitleAttributes: [NSAttributedString.Key: Any] = [
            .font: HearthFont.uiSerif(.largeTitle, weight: .bold),
            .foregroundColor: ink
        ]
        let standard = UINavigationBarAppearance()
        standard.configureWithDefaultBackground()
        standard.backgroundColor = canvas.withAlphaComponent(0.92)
        standard.titleTextAttributes = titleAttributes
        standard.largeTitleTextAttributes = largeTitleAttributes
        let edge = UINavigationBarAppearance()
        edge.configureWithTransparentBackground()
        edge.titleTextAttributes = titleAttributes
        edge.largeTitleTextAttributes = largeTitleAttributes
        let navBar = UINavigationBar.appearance()
        navBar.standardAppearance = standard
        navBar.compactAppearance = standard
        navBar.scrollEdgeAppearance = edge

        // Tab bar: cream paper, sage selection, muted unselected. Only
        // kept in sync with `SageTabBar` for any system tab bar or sidebar
        // that still appears (iOS 17, or if a future style change shows one).
        let tab = UITabBarAppearance()
        tab.configureWithDefaultBackground()
        tab.backgroundColor = canvas.withAlphaComponent(0.94)
        // Uses the `AccentColor` asset rather than `HearthPalette.sageHeroStart`
        // directly: that token is tuned for white text on its own gradient
        // and gets *darker* in dark mode, which read as a faded-out
        // selected tab on the dark sidebar background (same root cause as
        // the unreadable diaper dialog, TestFlight 8401) — `AccentColor`
        // carries the matching light value but a lighter dark-mode one.
        let selectedTint = UIColor(named: "AccentColor") ?? HearthPalette.sageHeroStart
        for item in [tab.stackedLayoutAppearance, tab.inlineLayoutAppearance, tab.compactInlineLayoutAppearance] {
            item.normal.iconColor = HearthPalette.muted
            item.normal.titleTextAttributes = [.foregroundColor: HearthPalette.muted]
            item.selected.iconColor = selectedTint
            item.selected.titleTextAttributes = [.foregroundColor: selectedTint]
        }
        let tabBar = UITabBar.appearance()
        tabBar.standardAppearance = tab
        tabBar.scrollEdgeAppearance = tab
    }
}

/// Hearth card surface: paper card, 20pt continuous corners, and a quiet
/// solid hairline. The light-mode dashed stitch was a little busier than
/// this edge; the shadow stays the original light r11b one.
struct HearthCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 20
    var fill: Color = HubColor.card

    func body(content: Content) -> some View {
        content
            .background(fill, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(edge, lineWidth: 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.03 : 0.05), radius: 8, y: 3)
    }

    private var edge: Color {
        colorScheme == .dark ? HubColor.cardStroke : HubColor.ink.opacity(0.10)
    }
}

extension View {
    func hearthCard(cornerRadius: CGFloat = 20, fill: Color = HubColor.card) -> some View {
        modifier(HearthCardModifier(cornerRadius: cornerRadius, fill: fill))
    }
}

extension Color {
    /// This color resolved for `scheme` and darkened by `amount` — for a
    /// solid fill that carries *white* text (e.g. `SageSummaryTile`), which
    /// has to get darker in both appearances. Unlike `readableOnLight`,
    /// which lightens in dark mode because its text sits on a dark wash.
    func deepened(by amount: CGFloat = 0.2, scheme: ColorScheme = .light) -> Color {
        let trait = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
        let resolved = UIColor(self).resolvedColor(with: trait)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard resolved.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return self }
        return Color(hue: h, saturation: min(s * 1.05, 1), brightness: max(b - amount, 0), opacity: a)
    }

    /// A perceptibly higher-contrast variant of this color, for a feature
    /// tint used as *text* against its own faint tinted wash (e.g.
    /// `SageStatPill`, the To-Dos due chip) — the tint at full strength
    /// reads close to AA-failing against that wash. Not meant for
    /// icons/graphics, which read fine at full strength.
    ///
    /// Resolves `self` against the `scheme` passed in rather than letting
    /// `UIColor.getHue` fall back to `UITraitCollection.current` — that
    /// trait isn't reliably the on-screen appearance when this runs outside
    /// an active UIKit trait-propagation pass, so every caller was always
    /// reading the *light* variant's hue/brightness even in dark mode and
    /// then darkening it, producing dark-on-dark text on a dark wash.
    /// Darkens for a light wash, lightens for a dark one, so the
    /// adjustment tracks whichever appearance is actually on screen.
    func readableOnLight(by amount: CGFloat = 0.22, scheme: ColorScheme = .light) -> Color {
        let trait = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
        let resolved = UIColor(self).resolvedColor(with: trait)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard resolved.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return self }
        let brightness = scheme == .dark ? min(b + amount, 1) : max(b - amount, 0)
        return Color(hue: h, saturation: min(s * 1.05, 1), brightness: brightness, opacity: a)
    }
}

extension HouseholdPerson {
    func color(in adults: [FamilyAdultProfile]) -> Color {
        adults.first(where: { $0.id == rawValue })?.color.color ?? Color.secondary
    }
}

extension FamilyMemberColor {
    var color: Color {
        switch self {
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .teal: return .teal
        case .blue: return .blue
        case .indigo: return .indigo
        case .purple: return .purple
        case .pink: return .pink
        }
    }
}

/// A row of color swatches for picking a `FamilyAdultProfile`'s color,
/// shared by onboarding and the Family section in Settings.
struct FamilyColorPicker: View {
    @Binding var selection: FamilyMemberColor

    var body: some View {
        HStack(spacing: 10) {
            ForEach(FamilyMemberColor.allCases) { option in
                Button {
                    selection = option
                } label: {
                    Circle()
                        .fill(option.color)
                        .frame(width: 28, height: 28)
                        .overlay {
                            if selection == option {
                                Circle().strokeBorder(Color.primary, lineWidth: 2)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(selection == option ? .isSelected : [])
            }
        }
    }
}

extension EventCalendarBadge {
    /// A calendar named after one of the family's adults keeps that adult's
    /// color. Everything else keeps the calendar color.
    func personColor(adults: [FamilyAdultProfile]) -> Color {
        if let person = HouseholdAppearance.person(namedIn: title, adults: adults) {
            return person.color(in: adults)
        }
        return tint
    }
}

extension CalendarEventItem {
    func personMarker(adults: [FamilyAdultProfile]) -> Color? {
        let titles = badges.isEmpty ? [calendarTitle] : badges.map(\.title)
        guard let person = HouseholdAppearance.owner(in: titles, adults: adults) else { return nil }
        return person.color(in: adults)
    }
}

struct AssigneeChip: View {
    @Environment(\.homeWowType) private var wow
    var person: HouseholdPerson
    var adults: [FamilyAdultProfile]

    var body: some View {
        Text(person.name(in: adults))
            .font(wow ? .subheadline.weight(.semibold) : .caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(person.color(in: adults).opacity(0.18), in: Capsule())
            .foregroundStyle(person.color(in: adults))
    }
}

struct HubBackground: View {
    static let gradientColors: [Color] = [
        HubColor.terracotta,
        HubColor.canvas,
        HubColor.sage
    ]

    var body: some View {
        ZStack {
            HubColor.canvas
            LinearGradient(
                colors: Self.gradientColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .opacity(0.10)
        }
        .ignoresSafeArea()
    }
}

extension View {
    func hubCanvas() -> some View {
        scrollContentBackground(.hidden)
            .background(HubBackground())
    }
}

/// True on a full-width iPad (regular horizontal size class on an iPad).
/// iPhones, including the larger ones in landscape that report a regular
/// width, always return false so the phone layout never changes. A narrow
/// iPad Split View / Slide Over window is compact, so it keeps the phone
/// layout too.
func hubIsIPadWide(_ horizontalSizeClass: UserInterfaceSizeClass?) -> Bool {
    horizontalSizeClass == .regular && UIDevice.current.userInterfaceIdiom == .pad
}

private struct HubIPadWideKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Set once near the root from the window's own size class, so sheets
    /// (which report a compact width on iPad) still know they are on an iPad.
    var hubIPadWide: Bool {
        get { self[HubIPadWideKey.self] }
        set { self[HubIPadWideKey.self] = newValue }
    }
}

/// Reads the window's horizontal size class and publishes `hubIPadWide`.
struct HubIPadWideReader: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    func body(content: Content) -> some View {
        content.environment(\.hubIPadWide, hubIsIPadWide(horizontalSizeClass))
    }
}

/// Shared layout metrics for full-width iPad screens. Every list, form,
/// segmented control, and add bar on iPad uses `contentMaxWidth` so their
/// leading and trailing edges line up.
enum HubIPadMetrics {
    static let sideMargin: CGFloat = 12
    /// Widest a list/schedule column may grow on iPad (keeps rows from
    /// getting absurdly long on very wide displays).
    static let contentMaxWidth: CGFloat = 1100
    /// Horizontal inset of iPad list/schedule content from the detail
    /// area's edges; matches the iPad Home/Kids dashboard padding.
    static let listPadding: CGFloat = dashboardPadding
    static let dashboardPadding: CGFloat = 24
    static let gridGutter: CGFloat = 16
}

private struct HubFillCardHeightKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// True inside an iPad dashboard `GridRow` so cards stretch to match the
    /// tallest card in their row while keeping content top-aligned.
    var hubFillCardHeight: Bool {
        get { self[HubFillCardHeightKey.self] }
        set { self[HubFillCardHeightKey.self] = newValue }
    }
}

/// Caps content to a comfortable reading width on iPad / regular-width
/// layouts so text and rows stay readable instead of stretching edge to
/// edge. iPad Home opts out (see `hubIPadDashboardWidth`) and lays out a
/// dashboard grid of right-sized tiles instead.
struct HubReadableWidthModifier: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.hubIPadWide) private var iPadWide
    var maxWidth: CGFloat

    func body(content: Content) -> some View {
        if iPadWide && maxWidth == HubIPadMetrics.contentMaxWidth {
            // Full-width iPad: list screens use the same content width as
            // Home/Kids — the detail area beside the sidebar minus Home's
            // 24pt side padding — capped at `contentMaxWidth`. The padded
            // container is centered, so on very wide displays the content
            // stays at the cap.
            // Content keeps its own `listPadding` horizontal inset, so the
            // cap includes both insets.
            content
                .frame(maxWidth: maxWidth + 2 * HubIPadMetrics.listPadding)
                .frame(maxWidth: .infinity)
        } else {
            // iPhone (including regular-width landscape) keeps its layout.
            content
                .frame(maxWidth: horizontalSizeClass == .regular ? maxWidth : .infinity)
                .frame(maxWidth: .infinity)
        }
    }
}

/// iPad list side inset. Inset-grouped lists on iPad keep a system side
/// margin of about 20pt; override it so rows line up with the 24pt-inset
/// segmented switches and add bars (and with Home's edges). No-op off iPad.
private struct HubIPadListInsetsModifier: ViewModifier {
    @Environment(\.hubIPadWide) private var iPadWide
    func body(content: Content) -> some View {
        content.contentMargins(.horizontal, iPadWide ? HubIPadMetrics.listPadding : nil, for: .scrollContent)
    }
}

extension View {
    func hubIPadListInsets() -> some View {
        modifier(HubIPadListInsetsModifier())
    }
}

/// Side inset shared by iPad Schedule's glance card, date/Week-Month bar,
/// month grid and (through hubIPadListInsets) its event lists, so their
/// edges can't drift apart. 24pt on full-width iPad, the phone's 16pt
/// elsewhere.
private struct HubScheduleSideInsetModifier: ViewModifier {
    @Environment(\.hubIPadWide) private var iPadWide
    var edges: Edge.Set
    func body(content: Content) -> some View {
        content.padding(edges, iPadWide ? HubIPadMetrics.listPadding : 16)
    }
}

extension View {
    func hubScheduleSideInset(_ edges: Edge.Set = .horizontal) -> some View {
        modifier(HubScheduleSideInsetModifier(edges: edges))
    }
}

extension View {
    func hubReadableWidth(_ maxWidth: CGFloat = HubIPadMetrics.contentMaxWidth) -> some View {
        modifier(HubReadableWidthModifier(maxWidth: maxWidth))
    }
}

@MainActor
protocol HubErrorReporting: AnyObject {
    var errorMessage: String? { get set }
}

extension HubErrorReporting {
    func report(_ error: Error) {
        errorMessage = error.localizedDescription
    }
}

enum HouseholdAppearance {
    /// A calendar whose name matches one of the family's adults, as a whole
    /// word (so “Alexander” and “Birthday” do not count as “Alex”). More than
    /// one adult's name in one title is unknown.
    static func person(namedIn text: String, adults: [FamilyAdultProfile]) -> HouseholdPerson? {
        let folded = text.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        let words = Set(folded.split { !$0.isLetter }.map(String.init))
        let matches = adults.filter { adult in
            let foldedName = adult.name.folding(
                options: [.caseInsensitive, .diacriticInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
            return !foldedName.isEmpty && words.contains(foldedName)
        }
        guard matches.count == 1, let match = matches.first else { return nil }
        return HouseholdPerson(adultID: match.id)
    }

    static func owner(in titles: [String], adults: [FamilyAdultProfile]) -> HouseholdPerson? {
        var found: HouseholdPerson?
        for title in titles {
            guard let person = person(namedIn: title, adults: adults) else { continue }
            if let found, found != person {
                return nil
            }
            found = person
        }
        return found
    }
}

enum Haptics {
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Voice mode starting.
    static func start() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    /// Voice mode ending.
    static func stop() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

/// Shared motion tokens. Springs stay in the 0.25–0.4s range so
/// transitions feel quick rather than theatrical. Pass Reduce Motion into
/// `animation(_:reduceMotion:)`, `listItem`, `expand`, `toast`, and
/// `appear` so springs fall back to a short fade (or no movement).
enum Motion {
    static let standard: Animation = .spring(response: 0.32, dampingFraction: 0.86)
    static let snappy: Animation = .spring(response: 0.25, dampingFraction: 0.82)
    static let gentle: Animation = .spring(response: 0.38, dampingFraction: 0.88)
    static let fade: Animation = .easeInOut(duration: 0.25)

    static func animation(_ preferred: Animation = standard, reduceMotion: Bool, fadeWhenReduced: Bool = true) -> Animation? {
        if reduceMotion { return fadeWhenReduced ? fade : nil }
        return preferred
    }

    /// New rows sliding in, checked-off rows sliding out.
    static func listItem(_ reduceMotion: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .move(edge: .top).combined(with: .opacity),
            removal: .move(edge: .trailing).combined(with: .opacity)
        )
    }

    /// Expanding or collapsing a section (height + opacity).
    static func expand(_ reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top))
    }

    /// Confirmation banners and undo toasts entering from the bottom.
    static func toast(_ reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }

    static func appear(_ reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8))
    }
}

private struct HubNumericTextModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.contentTransition(reduceMotion ? .identity : .numericText())
    }
}

private struct HubSheetContentAppearModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false

    func body(content: Content) -> some View {
        content
            .offset(y: settled || reduceMotion ? 0 : 8)
            .onAppear {
                hubWithAnimation(Motion.gentle, reduceMotion: reduceMotion) {
                    settled = true
                }
            }
    }
}

private struct HubReduceMotionAnimationModifier<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var animation: Animation?
    var value: Value
    var fadeWhenReduced: Bool

    func body(content: Content) -> some View {
        let resolved: Animation? = {
            if reduceMotion { return fadeWhenReduced ? Motion.fade : nil }
            return animation
        }()
        return content.animation(resolved, value: value)
    }
}

extension View {
    /// `animation(_:value:)` that respects Reduce Motion. By default the
    /// change still happens with no animation (best for rings and bars).
    /// Pass `fadeWhenReduced: true` for list inserts, toasts, and other
    /// transitions that should fade instead of springing.
    func hubAnimation<Value: Equatable>(_ animation: Animation?, value: Value, fadeWhenReduced: Bool = false) -> some View {
        modifier(HubReduceMotionAnimationModifier(animation: animation, value: value, fadeWhenReduced: fadeWhenReduced))
    }

    /// Rolls digits when a displayed number changes; no-ops under Reduce Motion.
    func hubNumericText() -> some View {
        modifier(HubNumericTextModifier())
    }

    /// A short settle when sheet content first appears. The content stays
    /// visible the whole time — only a slight upward offset eases in.
    func hubSheetContent() -> some View {
        modifier(HubSheetContentAppearModifier())
    }
}

/// Imperative counterpart to `View.hubAnimation(_:value:)`, for a state
/// change triggered from a button action (`withAnimation { ... }`) rather
/// than a modifier — callers read `accessibilityReduceMotion` themselves
/// since a free function can't read the environment on its own.
func hubWithAnimation<Result>(_ animation: Animation, reduceMotion: Bool, fadeWhenReduced: Bool = true, _ body: () throws -> Result) rethrows -> Result {
    try withAnimation(Motion.animation(animation, reduceMotion: reduceMotion, fadeWhenReduced: fadeWhenReduced), body)
}

/// A short-lived undo offer shown after a quick log action (feed/sleep/
/// diaper), so a mistaken tap can be reverted within a few seconds. Shared
/// by `HearthNowCard` and `JackView`'s "Right now" cards, which each own
/// their own `@State` of this type and schedule its auto-dismiss.
struct QuickLogUndo: Identifiable {
    let id = UUID()
    let message: String
    let revert: () async -> Void
    /// Optional second action on the same toast, used after a one-tap
    /// diaper log so "Add details" can open the editor without a second banner.
    var secondaryTitle: String? = nil
    var secondaryAction: (() -> Void)? = nil
}

struct QuickLogUndoBar: View {
    var undo: QuickLogUndo
    var onUndo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Label(undo.message, systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(HubColor.sage)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            if let title = undo.secondaryTitle, let action = undo.secondaryAction {
                Button(title, action: action)
                    .font(.caption.weight(.bold))
                    .tint(HubColor.plum)
                    .accessibilityIdentifier("quick-log-add-details")
            }
            Button("Undo", action: onUndo)
                .font(.caption.weight(.bold))
                .tint(HubColor.terracotta)
                .accessibilityIdentifier("quick-log-undo")
        }
        // Keep the inner Undo button identifiable for UI tests; a single
        // combined element would hide `quick-log-undo`.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("quick-log-undo-bar")
        .modifier(QuickLogUndoBarTransition())
    }
}

private struct QuickLogUndoBarTransition: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(Motion.toast(reduceMotion))
    }
}

enum PhoneActions {
    @discardableResult
    static func call(_ number: String) -> Bool {
        open(scheme: "tel", number: number)
    }

    @discardableResult
    static func text(_ number: String) -> Bool {
        open(scheme: "sms", number: number)
    }

    private static func open(scheme: String, number: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "+0123456789*#")
        let cleaned = number.unicodeScalars.filter { allowed.contains($0) }.map(String.init).joined()
        guard !cleaned.isEmpty, let url = URL(string: "\(scheme):\(cleaned)") else { return false }
        guard UIApplication.shared.canOpenURL(url) else { return false }
        UIApplication.shared.open(url)
        return true
    }
}

func openSystemSettings() {
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
    UIApplication.shared.open(url)
}

struct LoadingState: View {
    var title: String

    var body: some View {
        VStack(spacing: 14) {
            ProgressView()
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(HubBackground())
    }
}

struct AccessPrompt: View {
    var title: String
    var systemImage: String
    var message: String
    var access: HubAccess
    var request: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(message)
        } actions: {
            switch access {
            case .notDetermined:
                Button("Continue", action: request)
                    .buttonStyle(.borderedProminent)
            case .denied, .writeOnly:
                Button("Open Settings", action: openSystemSettings)
                    .buttonStyle(.borderedProminent)
            case .restricted:
                Text("Access is restricted on this device.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            case .granted:
                EmptyView()
            }
        }
        .background(HubBackground())
    }
}

struct FilterChip: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var title: String
    var isSelected: Bool
    var badge: Int?
    var highlightNamespace: Namespace.ID? = nil
    var action: () -> Void

    // Sage look (TestFlight 29901 feedback): one fixed chip height, even
    // padding, a deepened-sage selected fill instead of the system blue
    // accent, and a card fill with a hairline for unselected chips. The
    // visible capsule is 36pt; the extra vertical padding keeps the tap
    // target at 44pt.
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                    .lineLimit(1)
                if let badge, badge > 0 {
                    Text("\(badge)")
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(badgeBackground, in: Capsule())
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isSelected ? Color.white : HubColor.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background { chipBackground }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var chipBackground: some View {
        if isSelected, let highlightNamespace, !reduceMotion {
            SageChipBackground(isSelected: true)
                .matchedGeometryEffect(id: "filterHighlight", in: highlightNamespace)
        } else {
            SageChipBackground(isSelected: isSelected)
        }
    }

    private var badgeBackground: Color {
        if isSelected {
            return Color.white.opacity(0.24)
        }
        return HubColor.sage.opacity(0.18)
    }
}

struct Avatar: View {
    var contact: FamilyContact
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let data = contact.thumbnail, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Circle()
                    .fill(Color.accentColor.opacity(0.16))
                    .overlay {
                        Text(contact.initials)
                            .font(size >= 64 ? .title.weight(.semibold) : .headline)
                            .foregroundStyle(Color.accentColor)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

extension View {
    func infoAlert(_ message: Binding<String?>) -> some View {
        alert(
            "Reminders",
            isPresented: Binding(
                get: { message.wrappedValue != nil },
                set: { if !$0 { message.wrappedValue = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

struct HubCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var radius: CGFloat = 22

    func body(content: Content) -> some View {
        content
            .background(HubColor.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                // Dark-only hairline, same as `HearthCardModifier` — this
                // plain card has no border at all otherwise, light or dark.
                if colorScheme == .dark {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(HubColor.cardStroke, lineWidth: 1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            // See `HearthCardModifier` — same near-zero-in-dark reasoning.
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.03 : 0.07),
                radius: 12,
                y: 5
            )
    }
}

extension View {
    func hubCard(radius: CGFloat = 22) -> some View {
        modifier(HubCardModifier(radius: radius))
    }
}

struct HubSectionCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.homeWowType) private var wow
    @Environment(\.skyHome) private var skyHome
    @Environment(\.homeVariant) private var variant
    @Environment(\.hubFillCardHeight) private var fillCardHeight
    /// When set, on Home only (see `homeWowType`), the card title sits
    /// *above* the card on the canvas instead of inside it under an icon tile.
    var titleOutside: Bool = false

    var icon: String
    var title: String
    var tint: Color
    var trailing: (() -> AnyView)?
    @ViewBuilder var content: () -> Content

    init(icon: String, title: String, tint: Color, titleOutside: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.icon = icon
        self.title = title
        self.tint = tint
        self.titleOutside = titleOutside
        self.trailing = nil
        self.content = content
    }

    init<Trailing: View>(
        icon: String,
        title: String,
        tint: Color,
        titleOutside: Bool = false,
        @ViewBuilder trailing: @escaping () -> Trailing,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.icon = icon
        self.title = title
        self.tint = tint
        self.titleOutside = titleOutside
        self.trailing = { AnyView(trailing()) }
        self.content = content
    }

    private var headerAccent: Color {
        HubColor.sage.readableOnLight(scheme: colorScheme)
    }

    var body: some View {
        Group {
            if variant.isAlternative {
                HomeVariantSection(title: title, trailing: { if let trailing { trailing() } }) {
                    content()
                }
            } else if titleOutside && wow {
                outsideBody
            } else {
                insideBody
            }
        }
    }

    private var outsideHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.title2.weight(.bold))
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            if let trailing {
                trailing()
            }
        }
        // Sky Home: titles line up with the card edges below them.
        .padding(.horizontal, skyHome ? 0 : 4)
        .accessibilityAddTraits(.isHeader)
    }

    private var outsideBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            outsideHeader
            VStack(alignment: .leading, spacing: 12) {
                content()
            }
            .padding(18)
            .frame(maxWidth: .infinity, maxHeight: fillCardHeight ? .infinity : nil, alignment: .topLeading)
            .hearthCard(cornerRadius: 24)
        }
    }

    private var insideBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                // One accent for every section header (the caller's `tint`
                // still colors the content), as a thin glyph on a soft tile.
                Image(systemName: icon)
                    .font(wow ? .body.weight(.regular) : .subheadline.weight(.regular))
                    .foregroundStyle(headerAccent)
                    .frame(width: wow ? 32 : 28, height: wow ? 32 : 28)
                    .background(headerAccent.opacity(colorScheme == .dark ? 0.20 : 0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                // Was serif — per the type rule, serif is reserved for
                // the wordmark and each tab's one big title/greeting, and
                // a card title like "Quick Add" or "This week" is neither.
                Text(title)
                    .font(wow ? .title3.weight(.semibold) : .headline.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                if let trailing {
                    trailing()
                }
            }
            Rectangle()
                .fill(headerAccent.opacity(0.22))
                .frame(height: 0.5)
                .accessibilityHidden(true)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hearthCard()
    }
}

struct SymbolBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    var systemName: String
    var tint: Color
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            // A touch stronger at night — the same faint wash read as a
            // "muddy" smudge rather than a visible chip on the dark canvas
            // (Nov 15 feedback).
            .background(tint.opacity(colorScheme == .dark ? 0.22 : 0.16), in: Circle())
            .accessibilityHidden(true)
    }
}

struct PersonMark: View {
    @Environment(FamilyProfileStore.self) private var familyProfile
    var person: HouseholdPerson
    var size: CGFloat = 26

    var body: some View {
        let adults = familyProfile.profile?.adults ?? []
        let name = person.name(in: adults)
        let color = person.color(in: adults)
        Text(String(name.prefix(1)))
            .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.18), in: Circle())
            .accessibilityLabel(name)
    }
}

struct HeroStat: View {
    var value: String
    var label: String
    var tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .hubNumericText()
                .hubAnimation(Motion.standard, value: value)
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct ProgressRing: View {
    var progress: Double
    var tint: Color
    var lineWidth: CGFloat = 6

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .hubAnimation(Motion.gentle, value: progress)
        .accessibilityHidden(true)
    }
}

struct CheckCircle: View {
    var isOn: Bool
    var accessibilityLabel: String
    var tint: Color = HubColor.sage
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(isOn ? tint : Color.secondary)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: isOn)
                // The drawn glyph is smaller than 44x44; this keeps the
                // actual tap target thumb-friendly without changing how it
                // looks (interaction rule #3).
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(accessibilityLabel)
    }
}

struct HouseholdFilterBar: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Namespace private var selection
    @Binding var filter: AssigneeFilter

    private var adults: [FamilyAdultProfile] {
        familyProfile.profile?.adults ?? []
    }

    private var segments: [AssigneeFilter] {
        [.all] + adults.map { AssigneeFilter.person(HouseholdPerson(adultID: $0.id)) } + [.unassigned]
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(segments) { item in
                segmentButton(item)
            }
        }
        .padding(3)
        .background(Color(.tertiarySystemFill), in: Capsule())
        .hubAnimation(Motion.snappy, value: filter, fadeWhenReduced: true)
    }

    private func segmentButton(_ item: AssigneeFilter) -> some View {
        let selected = filter == item
        return Button {
            hubWithAnimation(Motion.snappy, reduceMotion: reduceMotion) {
                filter = item
            }
        } label: {
            Text(title(for: item))
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background {
                    if selected, !reduceMotion {
                        Capsule()
                            .fill(tint(for: item))
                            .matchedGeometryEffect(id: "householdFilter", in: selection)
                    } else if selected {
                        Capsule().fill(tint(for: item))
                    }
                }
                .foregroundStyle(selected ? selectedText : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func title(for item: AssigneeFilter) -> String {
        switch item {
        case .all: return "All"
        case .unassigned: return "Unassigned"
        case .person(let person): return person.name(in: adults)
        }
    }

    private func tint(for item: AssigneeFilter) -> Color {
        switch item {
        case .person(let person):
            return person.color(in: adults)
        case .all, .unassigned:
            return HubColor.sage
        }
    }

    private var selectedText: Color {
        colorScheme == .dark ? Color.black.opacity(0.88) : Color.white
    }
}

struct HubEmptyState: View {
    var systemImage: String
    var message: String
    var actionTitle: String?
    var tint: Color = HubColor.terracotta
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 14) {
            SymbolBadge(systemName: systemImage, tint: tint, size: 56)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}

struct InfoButton: View {
    var title: String
    var message: String
    @State private var show = false

    var body: some View {
        Button {
            show = true
        } label: {
            Image(systemName: "info.circle")
                .font(.body)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
        .sheet(isPresented: $show) {
            NavigationStack {
                ScrollView {
                    Text(message)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                }
                .background(HubBackground())
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { show = false }
                    }
                }
            }
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
    }
}

@MainActor
private struct HubPreviewModifier: ViewModifier {
    private let graph: AppGraph

    init() {
        graph = AppGraph(defaults: UserDefaults(suiteName: "ErdahlFamilyHubPreview") ?? .standard)
    }

    func body(content: Content) -> some View {
        content
            .environment(graph.settings)
            .environment(graph.reminders)
            .environment(graph.schedule)
            .environment(graph.family)
            .environment(graph.wifi)
            .environment(graph.jack)
            .environment(graph.navigation)
            .environment(graph.notifications)
            .environment(graph.weather)
            .environment(graph.jackGrowth)
            .environment(graph.jackSolids)
            .environment(graph.jackNativeLog)
            .environment(graph.jackVaccines)
            .environment(graph.jackHealth)
            .environment(graph.jackTeeth)
            .environment(graph.jackMemories)
            .environment(graph.jackSectionOrder)
            .environment(graph.milestonePhotos)
            .environment(graph.familyProfile)
            .environment(graph.familyCloud)
            .environment(graph.entitlements)
            .environment(graph.askUsage)
            .environment(graph.onDutyShift)
            .environment(graph.formulaSupply)
            .environment(graph.mealPlan)
            .environment(graph.nursingTimer)
            .environment(graph.choreStars)
            .environmentObject(graph.familySync)
            .tint(.accentColor)
    }
}

extension View {
    func hubPreview() -> some View {
        modifier(HubPreviewModifier())
    }
}

// MARK: - Home "wow" type scale (CP-26 round 15)
//
// Home turns this on for its own content so shared components (section
// cards, quick-log tiles) draw larger type there without changing the
// other tabs that use them.
private struct HomeWowTypeKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var homeWowType: Bool {
        get { self[HomeWowTypeKey.self] }
        set { self[HomeWowTypeKey.self] = newValue }
    }
}
