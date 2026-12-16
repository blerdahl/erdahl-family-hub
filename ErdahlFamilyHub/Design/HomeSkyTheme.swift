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
