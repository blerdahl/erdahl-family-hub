import SwiftUI
import XCTest
@testable import ErdahlFamilyHub

/// WCAG 2.1 relative-luminance contrast ratio between two opaque colors.
/// Resolves each `Color` against the given trait (dark/light, Increase
/// Contrast) so these tests check the exact UIColor the app actually draws,
/// not a hand-copied hex literal that could drift from `HearthPalette`.
private enum ContrastRatio {
    static func between(_ lhs: Color, _ rhs: Color, trait: UITraitCollection) -> Double {
        let l1 = relativeLuminance(of: lhs, trait: trait)
        let l2 = relativeLuminance(of: rhs, trait: trait)
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }

    private static func relativeLuminance(of color: Color, trait: UITraitCollection) -> Double {
        let resolved = UIColor(color).resolvedColor(with: trait)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        // Alpha-composite over opaque black first — every dark-mode token
        // under test here is either fully opaque or, for `cardStroke`, meant
        // to be read as a hairline directly over `HubColor.card` (tested
        // separately below by compositing explicitly), so plain components
        // are correct for the opaque tokens and `cardStroke`'s own test
        // composites manually instead of calling this helper directly.
        func channel(_ c: CGFloat) -> Double {
            let c = Double(c)
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }
}

final class DarkModeContrastTests: XCTestCase {
    private let dark = UITraitCollection(traitsFrom: [
        UITraitCollection(userInterfaceStyle: .dark),
        UITraitCollection(accessibilityContrast: .normal)
    ])
    private let darkHighContrast = UITraitCollection(traitsFrom: [
        UITraitCollection(userInterfaceStyle: .dark),
        UITraitCollection(accessibilityContrast: .high)
    ])
    private let light = UITraitCollection(traitsFrom: [
        UITraitCollection(userInterfaceStyle: .light),
        UITraitCollection(accessibilityContrast: .normal)
    ])

    /// Ben's Nov 15 dark-mode pass: body/secondary text needs >=4.5:1
    /// against the backgrounds it actually sits on.
    func testMutedTextClearsAAAgainstCanvasAndCard() {
        let vsCanvas = ContrastRatio.between(HubColor.muted, HubColor.canvas, trait: dark)
        let vsCard = ContrastRatio.between(HubColor.muted, HubColor.card, trait: dark)
        XCTAssertGreaterThanOrEqual(vsCanvas, 4.5, "muted vs canvas: \(vsCanvas)")
        XCTAssertGreaterThanOrEqual(vsCard, 4.5, "muted vs card: \(vsCard)")
    }

    func testTextSecondaryClearsAAInDarkModeWithoutChangingLight() {
        let vsCanvas = ContrastRatio.between(HubColor.textSecondary, HubColor.canvas, trait: dark)
        let vsCard = ContrastRatio.between(HubColor.textSecondary, HubColor.card, trait: dark)
        XCTAssertGreaterThanOrEqual(vsCanvas, 4.5, "textSecondary vs canvas: \(vsCanvas)")
        XCTAssertGreaterThanOrEqual(vsCard, 4.5, "textSecondary vs card: \(vsCard)")

        // Light mode must resolve to the plain system secondary label color
        // untouched — this token exists purely to fix dark mode.
        let lightResolved = UIColor(HubColor.textSecondary).resolvedColor(with: light)
        let systemSecondary = UIColor.secondaryLabel.resolvedColor(with: light)
        XCTAssertEqual(lightResolved, systemSecondary)
    }

    /// The raw `.tertiary` style measured ~2.4:1 against this app's custom
    /// dark canvas/card — well under even the 3:1 bar for decorative icons.
    /// `HubColor.textTertiary` replaces it at every call site in dark mode.
    func testTextTertiaryClearsIconBarInDarkModeWithoutChangingLight() {
        let vsCanvas = ContrastRatio.between(HubColor.textTertiary, HubColor.canvas, trait: dark)
        let vsCard = ContrastRatio.between(HubColor.textTertiary, HubColor.card, trait: dark)
        XCTAssertGreaterThanOrEqual(vsCanvas, 3.0, "textTertiary vs canvas: \(vsCanvas)")
        XCTAssertGreaterThanOrEqual(vsCard, 3.0, "textTertiary vs card: \(vsCard)")

        let lightResolved = UIColor(HubColor.textTertiary).resolvedColor(with: light)
        let systemTertiary = UIColor.tertiaryLabel.resolvedColor(with: light)
        XCTAssertEqual(lightResolved, systemTertiary)
    }

    /// Increase Contrast should push `muted`/`textSecondary`/`textTertiary`
    /// a further step brighter in dark mode, never dimmer.
    func testIncreaseContrastGoesBrighterNotDimmer() {
        for (name, color) in [("muted", HubColor.muted), ("textSecondary", HubColor.textSecondary), ("textTertiary", HubColor.textTertiary)] {
            let normalRatio = ContrastRatio.between(color, HubColor.canvas, trait: dark)
            let highRatio = ContrastRatio.between(color, HubColor.canvas, trait: darkHighContrast)
            XCTAssertGreaterThanOrEqual(highRatio, normalRatio, "\(name) should not get dimmer under Increase Contrast")
        }
    }

    /// Dark-mode cards need a surface step up from the page plus a hairline
    /// border so they visibly separate (Ben: "the kid card barely separates
    /// from the page background").
    func testCardSurfaceAndStrokeSeparateFromCanvasInDarkMode() {
        let surfaceRatio = ContrastRatio.between(HubColor.card, HubColor.canvas, trait: dark)
        XCTAssertGreaterThan(surfaceRatio, 1.2, "card vs canvas: \(surfaceRatio)")

        // `cardStroke` is translucent ink over `card`; composite manually at
        // its known dark-mode alpha (0.45) to check the resulting hairline
        // clears the 3:1 border bar, then confirm it's fully transparent in
        // light mode (no border added where none existed before).
        let strokeUIColor = UIColor(HubColor.cardStroke).resolvedColor(with: dark)
        let strokeAlpha = strokeUIColor.cgColor.alpha
        XCTAssertGreaterThan(strokeAlpha, 0, "cardStroke should be visible in dark mode")

        let cardUIColor = UIColor(HubColor.card).resolvedColor(with: dark)
        let composited = strokeUIColor.withAlphaComponent(1).blended(over: cardUIColor, alpha: strokeAlpha)
        let strokeRatio = ContrastRatio.between(Color(uiColor: composited), HubColor.card, trait: dark)
        XCTAssertGreaterThanOrEqual(strokeRatio, 3.0, "cardStroke hairline vs card: \(strokeRatio)")

        let lightStroke = UIColor(HubColor.cardStroke).resolvedColor(with: light)
        XCTAssertEqual(lightStroke, UIColor.clear)
    }
}

private extension UIColor {
    /// Alpha-composites `self` (treated as opaque) over `background` at
    /// `alpha`, for manually blending a translucent stroke color in a test.
    func blended(over background: UIColor, alpha: CGFloat) -> UIColor {
        var fr: CGFloat = 0, fg: CGFloat = 0, fb: CGFloat = 0, fa: CGFloat = 0
        var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, ba: CGFloat = 0
        getRed(&fr, green: &fg, blue: &fb, alpha: &fa)
        background.getRed(&br, green: &bg, blue: &bb, alpha: &ba)
        return UIColor(
            red: fr * alpha + br * (1 - alpha),
            green: fg * alpha + bg * (1 - alpha),
            blue: fb * alpha + bb * (1 - alpha),
            alpha: 1
        )
    }
}
