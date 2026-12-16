import SwiftUI

/// r18 V1 "Sky": the atmospheric time-of-day sky behind Home's hero.
/// Palettes are built only from brand tones (sage, plum, clay, ochre,
/// dusty blue) and fade into the cream/charcoal canvas at the bottom.
struct SkyBackdrop: View {
    var phase: SkyPhase
    var condition: SkyCondition
    @Environment(\.colorScheme) private var colorScheme

    private var stops: [Color] {
        let dark = colorScheme == .dark
        switch phase {
        case .morning:
            return dark
                ? [Color(hex: 0x3A4A55), Color(hex: 0x6E5A52), Color(hex: 0x9C7A52)]
                : [HubColor.skyBlue, HubColor.skyPaleBlue, Color(hex: 0xF1DDB4)]
        case .day:
            return dark
                ? [Color(hex: 0x2C4452), Color(hex: 0x3C5A66), Color(hex: 0x4E6A60)]
                : [Color(hex: 0x6E9BB8), HubColor.skyBlue, HubColor.skyPaleBlue]
        case .evening:
            return dark
                ? [Color(hex: 0x2A2230), Color(hex: 0x4A3546), Color(hex: 0x7A5248)]
                // r23b: hold the deep sage/plum through the chips and hourly
                // strip; the clay/ochre sunset now lives in the glow below.
                : [HubColor.skyDeepSage, HubColor.skyDeepSage, HubColor.skyPlum, HubColor.skyPlum]
        case .night:
            return dark
                ? [Color(hex: 0x141A18), Color(hex: 0x1E2A26), Color(hex: 0x2A3430)]
                : [Color(hex: 0x1E2C27), HubColor.skyDeepSage, Color(hex: 0x4A5E55)]
        }
    }

    /// r23b: evening/night in light mode keep their dark brand tone down
    /// through the hourly strip, then fade to the cream page below it.
    private var holdsDarkTone: Bool { colorScheme == .light && phase.isDarkSky }

    private var fadeStops: [Gradient.Stop] {
        if holdsDarkTone {
            return [
                .init(color: HubColor.canvas.opacity(0), location: 0.80),
                .init(color: HubColor.canvas.opacity(0.35), location: 0.90),
                .init(color: HubColor.canvas, location: 1.0)
            ]
        }
        return [
            .init(color: HubColor.canvas.opacity(0), location: 0.52),
            .init(color: HubColor.canvas.opacity(0.55), location: 0.78),
            .init(color: HubColor.canvas, location: 1.0)
        ]
    }

    private var showsStars: Bool { phase == .night || phase == .evening }
    private var showsMoon: Bool { phase == .night || phase == .evening }
    private var cloudOpacity: Double {
        switch condition {
        case .clear: return 0.55
        case .partlyCloudy: return 0.8
        case .cloudy, .rain, .snow, .fog: return 1.0
        }
    }
    private var orbDim: Double {
        switch condition {
        case .clear: return 1
        case .partlyCloudy: return 0.85
        case .cloudy, .rain, .snow, .fog: return 0.45
        }
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: stops, startPoint: .top, endPoint: .bottom)
                if showsStars {
                    Canvas { ctx, size in
                        let pts: [(CGFloat, CGFloat, CGFloat)] = [
                            (0.10, 0.14, 1.2), (0.30, 0.09, 0.9), (0.53, 0.16, 1.2), (0.84, 0.12, 1.0),
                            (0.74, 0.24, 0.8), (0.18, 0.26, 0.8), (0.42, 0.05, 0.8), (0.92, 0.30, 0.9)
                        ]
                        for (x, y, r) in pts {
                            let rect = CGRect(x: x * size.width - r, y: y * size.height - r, width: r * 2, height: r * 2)
                            ctx.fill(Path(ellipseIn: rect), with: .color(.white.opacity(phase == .night ? 0.7 : 0.5)))
                        }
                    }
                }
                // Sun / moon with a soft glow.
                let orbX = w * 0.74
                let orbY = h * 0.30
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(hex: 0xFFE6BC).opacity(0.9 * orbDim), Color(hex: 0xFFD2A0).opacity(0.4 * orbDim), .clear],
                            center: .center, startRadius: 4, endRadius: 120
                        )
                    )
                    .frame(width: 240, height: 240)
                    .position(x: orbX, y: orbY)
                if showsMoon && phase == .night {
                    Image(systemName: "moon.fill")
                        .font(.system(size: 58, weight: .regular))
                        .foregroundStyle(
                            LinearGradient(colors: [Color(hex: 0xFFF8E6), Color(hex: 0xF2D6A2)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                        .opacity(orbDim)
                        .position(x: orbX, y: orbY)
                } else {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(hex: 0xFFF6DF), Color(hex: 0xFFC98A)],
                                center: UnitPoint(x: 0.4, y: 0.35), startRadius: 2, endRadius: 44
                            )
                        )
                        .frame(width: 68, height: 68)
                        .opacity(orbDim)
                        .position(x: orbX, y: orbY)
                }
                // Soft cloud bands.
                CloudShape()
                    .fill(LinearGradient(colors: [.white.opacity(0.30), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom))
                    .frame(width: w * 0.9, height: 44)
                    .blur(radius: 3)
                    .opacity(cloudOpacity)
                    .position(x: w * 0.62, y: h * 0.36)
                CloudShape()
                    .fill(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.16)], startPoint: .top, endPoint: .bottom))
                    .frame(width: w * 0.8, height: 40)
                    .blur(radius: 2.5)
                    .opacity(cloudOpacity)
                    .position(x: w * 0.26, y: h * 0.46)
                CloudShape()
                    .fill(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.12)], startPoint: .top, endPoint: .bottom))
                    .frame(width: w * 0.7, height: 34)
                    .blur(radius: 2.5)
                    .opacity(cloudOpacity)
                    .position(x: w * 0.84, y: h * 0.50)
                if condition == .rain || condition == .snow {
                    Canvas { ctx, size in
                        for i in 0..<26 {
                            let x = CGFloat((i * 37) % 100) / 100 * size.width
                            let y = CGFloat((i * 53) % 60) / 100 * size.height
                            if condition == .rain {
                                var p = Path()
                                p.move(to: CGPoint(x: x, y: y))
                                p.addLine(to: CGPoint(x: x - 3, y: y + 10))
                                ctx.stroke(p, with: .color(.white.opacity(0.35)), lineWidth: 1.2)
                            } else {
                                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 3.5, height: 3.5)), with: .color(.white.opacity(0.7)))
                            }
                        }
                    }
                }
                if condition == .fog {
                    Rectangle().fill(Color.white.opacity(0.18)).blur(radius: 20)
                }
                // Fade into the page.
                if holdsDarkTone && phase == .evening {
                    // Warm clay/ochre sunset glow low on the right, under the
                    // sun, fading out before the cream page.
                    RadialGradient(
                        colors: [HubColor.skyOchre.opacity(0.55), HubColor.skyClay.opacity(0.30), .clear],
                        center: UnitPoint(x: 0.78, y: 0.62), startRadius: 10, endRadius: w * 0.7
                    )
                }
                LinearGradient(
                    stops: fadeStops,
                    startPoint: .top, endPoint: .bottom
                )
            }
        }
        .accessibilityHidden(true)
    }
}

/// A soft bank of cloud: overlapping ellipses on a flat base.
struct CloudShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let h = rect.height
        p.addEllipse(in: CGRect(x: rect.minX, y: rect.minY + h * 0.35, width: rect.width, height: h * 0.65))
        p.addEllipse(in: CGRect(x: rect.minX + rect.width * 0.18, y: rect.minY, width: rect.width * 0.36, height: h * 0.9))
        p.addEllipse(in: CGRect(x: rect.minX + rect.width * 0.45, y: rect.minY + h * 0.12, width: rect.width * 0.32, height: h * 0.8))
        return p
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

extension WeatherStore.Snapshot {
    /// Condition line for the sky hero: WeatherKit's own text when we have
    /// it, otherwise a readable name derived from the symbol.
    var conditionDisplay: String {
        if let conditionText, !conditionText.isEmpty { return conditionText }
        let s = symbolName.lowercased()
        switch SkyCondition.from(symbolName: symbolName) {
        case .snow: return "Snow"
        case .rain: return s.contains("thunder") ? "Thunderstorms" : "Rain"
        case .fog: return "Foggy"
        case .cloudy: return "Cloudy"
        case .partlyCloudy: return "Partly cloudy"
        case .clear: return s.contains("moon") || s.contains("night") ? "Clear" : "Sunny"
        }
    }
}
