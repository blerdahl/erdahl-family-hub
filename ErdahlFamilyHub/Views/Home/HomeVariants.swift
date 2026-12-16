import SwiftUI

// MARK: - CP-26 round 16: three Home layout directions
//
// Selected with the launch argument `-HomeVariant A|B|C`. With no argument
// (or any other value) Home keeps the current r15c layout unchanged.

enum HomeVariant: String {
    case classic
    /// A — "Hero + list": an open hero on the canvas, then full-bleed
    /// sections divided by hairlines instead of cards.
    case a = "A"
    /// B — "Oura": a deep tinted canvas in both appearances, thin large
    /// numerals, one accent, glassy panels.
    case b = "B"
    /// C — "Tiles": a crisp widget-style grid of tiles with different
    /// sizes and tight corners.
    case c = "C"

    static let current: HomeVariant = {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-HomeVariant"), index + 1 < args.count else { return .classic }
        return HomeVariant(rawValue: args[index + 1].uppercased()) ?? .classic
    }()

    var isAlternative: Bool { self != .classic }
}

private struct HomeVariantKey: EnvironmentKey {
    static let defaultValue: HomeVariant = .classic
}

extension EnvironmentValues {
    var homeVariant: HomeVariant {
        get { self[HomeVariantKey.self] }
        set { self[HomeVariantKey.self] = newValue }
    }
}

/// Palette for the alternative layouts. Kept neutral and grown-up:
/// warm graphite ink, one sage accent, no pastel washes.
enum HVColor {
    static let ink = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark ? UIColor(white: 0.95, alpha: 1) : UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1)
    })
    static let secondary = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark ? UIColor(white: 0.68, alpha: 1) : UIColor(red: 0.40, green: 0.40, blue: 0.42, alpha: 1)
    })
    static let hairline = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.14) : UIColor(white: 0, alpha: 0.10)
    })
    static let accent = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark ? UIColor(red: 0.62, green: 0.80, blue: 0.68, alpha: 1) : UIColor(red: 0.24, green: 0.42, blue: 0.31, alpha: 1)
    })

    // A: plain warm-white canvas
    static let aCanvas = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark ? UIColor(red: 0.07, green: 0.07, blue: 0.075, alpha: 1) : UIColor(red: 0.985, green: 0.98, blue: 0.972, alpha: 1)
    })

    // B: deep evergreen-charcoal, same in light and dark
    static let bTop = Color(red: 0.075, green: 0.105, blue: 0.10)
    static let bBottom = Color(red: 0.035, green: 0.045, blue: 0.045)
    static let bAccent = Color(red: 0.66, green: 0.84, blue: 0.72)
    static let bInk = Color(white: 0.96)
    static let bSecondary = Color(white: 0.66)

    // C: cool light grey canvas, white tiles
    static let cCanvas = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark ? UIColor(red: 0.06, green: 0.06, blue: 0.065, alpha: 1) : UIColor(red: 0.945, green: 0.945, blue: 0.95, alpha: 1)
    })
    static let cTile = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark ? UIColor(red: 0.12, green: 0.12, blue: 0.13, alpha: 1) : UIColor.white
    })
}

/// Canvas behind an alternative Home.
struct HomeVariantBackground: View {
    var variant: HomeVariant
    var body: some View {
        switch variant {
        case .a:
            HVColor.aCanvas.ignoresSafeArea()
        case .b:
            LinearGradient(colors: [HVColor.bTop, HVColor.bBottom], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        case .c:
            HVColor.cCanvas.ignoresSafeArea()
        case .classic:
            HubBackground()
        }
    }
}

/// Section container for the alternative layouts. Reads the variant from
/// the environment so every existing Home card (Today, Tonight, This week…)
/// picks up the new treatment without changing its content.
struct HomeVariantSection<Trailing: View, Content: View>: View {
    @Environment(\.homeVariant) private var variant
    @Environment(\.colorScheme) private var scheme
    var title: String
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    var body: some View {
        switch variant {
        case .a:
            VStack(alignment: .leading, spacing: 14) {
                Rectangle().fill(HVColor.hairline).frame(height: 0.5)
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(HVColor.ink)
                    Spacer(minLength: 8)
                    trailing()
                }
                content()
            }
            .padding(.top, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
        case .b:
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(HVColor.bSecondary)
                    Spacer(minLength: 8)
                    trailing()
                }
                content()
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.055))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                LinearGradient(colors: [Color.white.opacity(0.18), Color.white.opacity(0.04)], startPoint: .top, endPoint: .bottom),
                                lineWidth: 0.75
                            )
                    )
            }
        case .c:
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HVColor.secondary)
                    Spacer(minLength: 8)
                    trailing()
                }
                content()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(HVColor.cTile, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        case .classic:
            EmptyView()
        }
    }
}

extension HomeVariantSection where Trailing == EmptyView {
    init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.trailing = { EmptyView() }
        self.content = content
    }
}
