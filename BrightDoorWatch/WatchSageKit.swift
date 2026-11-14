import SwiftUI

/// A small Nordic Sage color/type subset for the watch app. Deliberately
/// not importing the phone's `SageKit`/`HubTheme` — those live in the iOS
/// app target and don't compile for watchOS. Hex values match the phone's
/// palette (`HubColor` in `ErdahlFamilyHub/Design/HubTheme.swift`) so the
/// two apps read as the same brand.
struct WatchSagePalette {
    var cream: Color
    var slate: Color
    var sage: Color
    var amber: Color
    var mauve: Color

    /// watchOS has no system-wide light appearance the way iOS does — the
    /// display is dark-first — so this only swaps for `.light`, which a
    /// watch can still report (Settings > Display & Brightness has no such
    /// toggle, but `ColorScheme` is still part of the environment).
    static func resolved(for scheme: ColorScheme) -> WatchSagePalette {
        switch scheme {
        case .light:
            return WatchSagePalette(
                cream: Color(hex: 0xF7F2EA),
                slate: Color(hex: 0x3E4A52),
                sage: Color(hex: 0x7B9E7F),
                amber: Color(hex: 0xDE9B4C),
                mauve: Color(hex: 0x8C6B7D)
            )
        default:
            return WatchSagePalette(
                cream: Color(hex: 0x1C1F1B),
                slate: Color(hex: 0xE7E2D8),
                sage: Color(hex: 0x8FAE92),
                amber: Color(hex: 0xC79A5F),
                mauve: Color(hex: 0x9C7E8E)
            )
        }
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// Reads the ambient `ColorScheme` and exposes the resolved Sage palette,
/// so a view just does `@Environment(\.watchSagePalette) private var sage`.
private struct WatchSagePaletteKey: EnvironmentKey {
    static let defaultValue = WatchSagePalette.resolved(for: .dark)
}

extension EnvironmentValues {
    var watchSagePalette: WatchSagePalette {
        get { self[WatchSagePaletteKey.self] }
        set { self[WatchSagePaletteKey.self] = newValue }
    }
}

extension View {
    /// Resolves the Sage palette for the current color scheme and injects
    /// it into the environment, once, near the root.
    func watchSageTheme() -> some View {
        modifier(WatchSageThemeModifier())
    }
}

private struct WatchSageThemeModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.environment(\.watchSagePalette, WatchSagePalette.resolved(for: colorScheme))
    }
}
