import SwiftUI

// MARK: - r18 "Sky" Home tokens
//
// Ben picked the V1 Sky mockup and asked that coloring stay consistent
// throughout the app. Everything here is built from the existing brand
// palette (cream canvas, sage, ochre, clay, plum, dusty blue, amber), so
// Home and the other tabs read as one family.

enum SkyPhase: Equatable {
    case morning, day, evening, night

    static func current(at date: Date = Date(), calendar: Calendar = .current) -> SkyPhase {
        switch calendar.component(.hour, from: date) {
        case 5..<11: return .morning
        case 11..<17: return .day
        case 17..<21: return .evening
        default: return .night
        }
    }

    var isDarkSky: Bool { self == .evening || self == .night }

    /// r23 QA hook (DEBUG only): `-SeedSkyPhase morning|day|evening|night`
    /// pins the sky phase so screenshots can capture any time of day.
    static func seeded() -> SkyPhase? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-SeedSkyPhase"), i + 1 < args.count {
            switch args[i + 1].lowercased() {
            case "morning": return .morning
            case "day": return .day
            case "evening": return .evening
            case "night": return .night
            default: return nil
            }
        }
        #endif
        return nil
    }
}

/// r23: true when the Sky hero's text and icons are dark brand ink instead
/// of white — on the pale morning/day skies in light mode, where white text
/// measured about 1.7–2.3:1. Evening/night skies and dark mode keep white.
private struct SkyDuskGlassKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var skyDuskGlass: Bool {
        get { self[SkyDuskGlassKey.self] }
        set { self[SkyDuskGlassKey.self] = newValue }
    }
}

private struct SkyInkOnSkyKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var skyInkOnSky: Bool {
        get { self[SkyInkOnSkyKey.self] }
        set { self[SkyInkOnSkyKey.self] = newValue }
    }
}

/// Colors for content drawn over the sky.
enum SkyInk {
    /// Near-black warm brand ink (light-mode `HubColor.ink`), fixed so it
    /// never turns light in dark mode.
    static let dark = Color(hex: 0x2B2622)

    static func primary(_ ink: Bool) -> Color { ink ? dark : .white }
    static func secondary(_ ink: Bool, whiteOpacity: Double) -> Color {
        ink ? dark.opacity(0.86) : .white.opacity(whiteOpacity)
    }
    /// Chip / hourly-strip fill.
    static func fill(_ ink: Bool) -> Color { ink ? dark.opacity(0.07) : .white.opacity(0.14) }
    /// r23b: evening/night light mode — darker deep-sage tinted glass behind
    /// the chips and hourly strip so their white text clears 4.5:1 where the
    /// plum sky and warm glow are lighter.
    static let duskGlass = Color(hex: 0x2F4A3C).opacity(0.36)
    static func stroke(_ ink: Bool, whiteOpacity: Double) -> Color {
        ink ? dark.opacity(0.24) : .white.opacity(whiteOpacity)
    }
}

enum SkyCondition {
    case clear, partlyCloudy, cloudy, rain, snow, fog

    static func from(symbolName: String) -> SkyCondition {
        let s = symbolName.lowercased()
        if s.contains("snow") || s.contains("sleet") || s.contains("hail") || s.contains("flurr") { return .snow }
        if s.contains("rain") || s.contains("drizzle") || s.contains("thunder") { return .rain }
        if s.contains("fog") || s.contains("haze") || s.contains("smoke") { return .fog }
        if s.contains("cloud.sun") || s.contains("cloud.moon") { return .partlyCloudy }
        if s.contains("cloud") { return .cloudy }
        return .clear
    }
}

extension HearthPalette {
    /// Deep brand tones for the top of the sky.
    static let skyDeepSage = dynamic(light: 0x2F4A3C, dark: 0x1F3329)
    static let skySage = dynamic(light: 0x4F7458, dark: 0x3A5744)
    static let skyDeepPlum = dynamic(light: 0x4A3546, dark: 0x33242F)
    static let skyPlum = dynamic(light: 0x7A5A6E, dark: 0x5C4353)
    static let skyClay = dynamic(light: 0xC98A72, dark: 0x9C6B5A)
    static let skyOchre = dynamic(light: 0xE2B766, dark: 0xB3945A)
    static let skyBlue = dynamic(light: 0x7FA3BC, dark: 0x5E7A8C)
    static let skyPaleBlue = dynamic(light: 0xC9D9E2, dark: 0x8FA3AE)
}

extension HubColor {
    static let skyDeepSage = Color(uiColor: HearthPalette.skyDeepSage)
    static let skySage = Color(uiColor: HearthPalette.skySage)
    static let skyDeepPlum = Color(uiColor: HearthPalette.skyDeepPlum)
    static let skyPlum = Color(uiColor: HearthPalette.skyPlum)
    static let skyClay = Color(uiColor: HearthPalette.skyClay)
    static let skyOchre = Color(uiColor: HearthPalette.skyOchre)
    static let skyBlue = Color(uiColor: HearthPalette.skyBlue)
    static let skyPaleBlue = Color(uiColor: HearthPalette.skyPaleBlue)

    /// Accent for feed data on Home and Kids.
    static let accentFeed = amber
    /// Accent for sleep data on Home and Kids (the Kids tab already
    /// draws sleep in dusty blue).
    static let accentSleep = dustyBlue
    /// Accent for diaper data on Home and Kids (the Kids tab already
    /// marks the selected diaper in plum).
    static let accentDiaper = plum
}

private struct SkyHomeKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True on the r18 V1 Sky Home, so shared Home cards adopt its styling.
    var skyHome: Bool {
        get { self[SkyHomeKey.self] }
        set { self[SkyHomeKey.self] = newValue }
    }
}

private struct SkyToolbarLightKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True while the Sky Home hero sits behind the navigation bar, so the
    /// wordmark and toolbar icons switch to white.
    var skyToolbarLight: Bool {
        get { self[SkyToolbarLightKey.self] }
        set { self[SkyToolbarLightKey.self] = newValue }
    }
}

/// Reports the vertical scroll offset (positive when scrolled down).
struct SkyScrollOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct SkyToolbarScrolledKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True on the Sky Home once the hero has scrolled away and the
    /// toolbar shows the canvas background; toolbar items use brand ink.
    var skyToolbarScrolled: Bool {
        get { self[SkyToolbarScrolledKey.self] }
        set { self[SkyToolbarScrolledKey.self] = newValue }
    }
}
