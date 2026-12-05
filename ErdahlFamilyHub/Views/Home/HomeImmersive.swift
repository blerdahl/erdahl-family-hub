import SwiftUI

// MARK: - Round 5 (immersive) building blocks for Home
//
// Home opens on a full-bleed time-of-day sky (Apple Weather style) with one
// large, light-weight focal number, then a calm canvas below it where the
// day's numbers are drawn as rings (Oura / Robinhood style) instead of rows
// of text stats. Nothing here adds data — every value comes from what Home
// already showed.

/// Page canvas under the sky: a near-white in light mode and a deep warm
/// black in dark mode (deeper than the app-wide canvas, Oura-like).
enum HomeCanvas {
    static func color(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? HomeSky.hex(0x0E0D0C) : HomeSky.hex(0xF8F6F3)
    }
}

/// One accent for Home: warm gold (the brand's ochre, lifted at night).
enum HomeTint {
    static let accent = HubColor.homeAccent
}

/// Layered, deep sky for the hero. The view is meant to be drawn larger than
/// the hero (it extends up behind the toolbar and status bar) and ends in the
/// page canvas so the hero melts into the content below without an edge.
struct HomeSky: View {
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var period: HomeGreetingPeriod

    @State var drift = false

    var body: some View {
        let palette = Self.palette(period, dark: colorScheme == .dark)
        let canvas = HomeCanvas.color(colorScheme)
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                LinearGradient(
                    stops: [
                        .init(color: palette.top, location: 0),
                        .init(color: palette.top, location: 0.30),
                        .init(color: palette.middle, location: 0.62),
                        .init(color: palette.horizon, location: 0.86),
                        .init(color: canvas, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                // Sun / moon glow, drifting very slowly.
                RadialGradient(
                    colors: [palette.glow.opacity(colorScheme == .dark ? 0.55 : 0.75), palette.glow.opacity(0)],
                    center: UnitPoint(x: drift ? 0.80 : 0.86, y: drift ? 0.50 : 0.47),
                    startRadius: 0,
                    endRadius: max(size.width, 1) * 0.75
                )
                .blendMode(.screen)
                // A second, cooler haze low on the left for depth.
                RadialGradient(
                    colors: [Color.white.opacity(colorScheme == .dark ? 0.05 : 0.10), Color.white.opacity(0)],
                    center: UnitPoint(x: drift ? 0.12 : 0.06, y: 0.78),
                    startRadius: 0,
                    endRadius: max(size.width, 1) * 0.9
                )
                // Soft horizon band.
                LinearGradient(
                    colors: [palette.horizon.opacity(0), palette.glow.opacity(0.22), palette.horizon.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: size.height * 0.18)
                .offset(y: size.height * 0.30)
                // Keep the very bottom exactly the canvas color.
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    LinearGradient(colors: [canvas.opacity(0), canvas], startPoint: .top, endPoint: .bottom)
                        .frame(height: min(size.height * 0.14, 120))
                }
            }
        }
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) {
                drift = true
            }
        }
    }

    struct Palette {
        var top: Color
        var middle: Color
        var horizon: Color
        var glow: Color
    }

    static func palette(_ period: HomeGreetingPeriod, dark: Bool) -> Palette {
        switch period {
        case .morning:
            return dark
                ? Palette(top: hex(0x111830), middle: hex(0x3A2A44), horizon: hex(0x7E4B36), glow: hex(0xC98A55))
                : Palette(top: hex(0x2B3C6B), middle: hex(0x93678C), horizon: hex(0xEDA56C), glow: hex(0xFFD39A))
        case .afternoon:
            return dark
                ? Palette(top: hex(0x0A1B20), middle: hex(0x1C3834), horizon: hex(0x56482C), glow: hex(0xA88A55))
                : Palette(top: hex(0x18424F), middle: hex(0x467A72), horizon: hex(0xD6B27A), glow: hex(0xFFE3A8))
        case .evening:
            return dark
                ? Palette(top: hex(0x0A0916), middle: hex(0x291932), horizon: hex(0x6A3232), glow: hex(0xB5603F))
                : Palette(top: hex(0x1A1736), middle: hex(0x572E54), horizon: hex(0xD5715A), glow: hex(0xFFAE78))
        }
    }

    static func hex(_ value: UInt32) -> Color {
        Color(uiColor: HearthPalette.rgb(value))
    }
}

/// A plain-words condition for the hero, from the WeatherKit SF Symbol the
/// snapshot already carries ("sun.max.fill" → "Sunny").
enum HomeWeatherWords {
    static func condition(for symbolName: String) -> String? {
        let s = symbolName
        if s.contains("bolt") { return "Thunderstorms" }
        if s.contains("snow") { return "Snow" }
        if s.contains("sleet") { return "Sleet" }
        if s.contains("hail") { return "Hail" }
        if s.contains("drizzle") { return "Drizzle" }
        if s.contains("rain") { return "Rain" }
        if s.contains("fog") { return "Foggy" }
        if s.contains("haze") || s.contains("smoke") { return "Hazy" }
        if s.contains("wind") || s.contains("tornado") { return "Windy" }
        if s.contains("cloud.sun") || s.contains("cloud.moon") { return "Partly cloudy" }
        if s.contains("cloud") { return "Cloudy" }
        if s.hasPrefix("sun") { return "Sunny" }
        if s.hasPrefix("moon") { return "Clear" }
        return nil
    }
}

/// A progress ring: a faint full track and an accent arc with round caps.
/// `progress` is clamped to 0...1; at 0 only the track shows.
struct HomeRing<Center: View>: View {
    @Environment(\.colorScheme) var colorScheme
    var progress: Double
    var diameter: CGFloat
    var lineWidth: CGFloat
    var tint: Color = HomeTint.accent
    var showsHead: Bool = false
    @ViewBuilder var center: () -> Center

    var body: some View {
        let p = min(max(progress, 0), 1)
        ZStack {
            Circle()
                .stroke(HubColor.ink.opacity(colorScheme == .dark ? 0.14 : 0.08), lineWidth: lineWidth)
            if p > 0 {
                Circle()
                    .trim(from: 0, to: p)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [tint.opacity(0.45), tint]),
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360 * p)
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                if showsHead {
                    Circle()
                        .fill(tint)
                        .frame(width: lineWidth * 1.9, height: lineWidth * 1.9)
                        .overlay {
                            Circle().stroke(HomeCanvas.color(colorScheme), lineWidth: 2)
                        }
                        .offset(y: -diameter / 2)
                        .rotationEffect(.degrees(360 * p))
                }
            }
            center()
        }
        .frame(width: diameter, height: diameter)
        .padding(lineWidth / 2)
        .hubAnimation(Motion.standard, value: p)
    }
}

/// Oura-style feed clock for the selected kid: the ring fills from the last
/// feed toward the estimated next feed (or across three hours when there is
/// no estimate), with the time since the last feed large in the middle.
struct HomeFeedRing: View {
    var lastFeed: Date?
    var nextFeed: Date?
    var now: Date
    var diameter: CGFloat

    var body: some View {
        HomeRing(progress: progress, diameter: diameter, lineWidth: max(8, diameter * 0.07), showsHead: lastFeed != nil) {
            VStack(spacing: 2) {
                Text(elapsedText)
                    .font(.system(size: diameter * 0.2, weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(HubColor.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(lastFeed == nil ? "no feed yet" : "since feed")
                    .font(.caption)
                    .foregroundStyle(HubColor.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, diameter * 0.12)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lastFeed == nil ? "No feed logged yet" : "\(elapsedText) since the last feed")
    }

    private var progress: Double {
        guard let lastFeed else { return 0 }
        let elapsed = now.timeIntervalSince(lastFeed)
        let span: TimeInterval
        if let nextFeed, nextFeed > lastFeed {
            span = nextFeed.timeIntervalSince(lastFeed)
        } else {
            span = 3 * 3600
        }
        return span > 0 ? elapsed / span : 0
    }

    private var elapsedText: String {
        guard let lastFeed else { return "—" }
        let minutes = max(0, Int(now.timeIntervalSince(lastFeed) / 60))
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        let rest = minutes % 60
        if hours >= 24 { return "\(hours / 24)d" }
        return rest == 0 ? "\(hours)h" : "\(hours)h \(rest)m"
    }
}
