import CoreText
import SwiftUI
import UIKit

// MARK: - CP-26 round 8: three radically different Home concepts
//
// A — "The Daily": a magazine/newspaper front page. DM Serif Display +
//     IBM Plex Mono, deep ink on cream with terracotta, bold rules, a
//     typeset schedule.
// B — "The Door": the BrightDoor house itself, drawn in SwiftUI shapes,
//     lit for the time of day and weather; each section is a room.
//     Young Serif + system rounded.
// C — "Blocks": full-bleed saturated color bands, one per section, with
//     Archivo Black numerals and Space Mono labels.
//
// Debug builds pick one with the `-homeConcept A|B|C` launch argument
// (see `UITestHooks.homeConcept`); release builds never show them.
// All three read the same data Home already had — nothing new.

enum HomeConcept: String, CaseIterable {
    case editorial = "A"
    case door = "B"
    case blocks = "C"
}

/// Everything a concept draws, gathered once by `HomeView`.
struct HomeConceptData {
    struct Span: Equatable {
        var start: Date
        var end: Date
    }

    struct Event: Identifiable {
        var id: String
        var title: String
        var start: Date
        var end: Date
        var isAllDay: Bool
    }

    var now: Date
    var period: HomeGreetingPeriod
    var salutation: String
    var firstName: String?
    var spokenGreeting: String
    var weather: WeatherStore.Snapshot?
    var weatherAttributionURL: URL
    var events: [Event]
    var dueTasks: [ReminderItem]
    var doneToday: Int
    var overdue: Int
    var groceries: [ReminderItem]
    var groceriesChecked: Int
    var tracksBaby: Bool
    var feeds: [Date]
    var diapers: [Date]
    var sleeps: [Span]
    var asleepSince: Date?
    var nextFeed: JackNextFeedEstimate?
    var stacks: Bool
    var open: (HubTab) -> Void

    var taskTotal: Int { doneToday + dueTasks.count }
    var lastFeed: Date? { feeds.max() }
    var feedsToday: Int { feeds.filter { Calendar.current.isDate($0, inSameDayAs: now) && $0 <= now }.count }
    var diapersToday: Int { diapers.filter { Calendar.current.isDate($0, inSameDayAs: now) && $0 <= now }.count }

    var sleepToday: TimeInterval {
        let dayStart = Calendar.current.startOfDay(for: now)
        var spans = sleeps
        if let asleepSince { spans.append(Span(start: asleepSince, end: now)) }
        return spans.reduce(0) { total, span in
            let start = max(span.start, dayStart)
            let end = min(span.end, now)
            return total + max(0, end.timeIntervalSince(start))
        }
    }

    var nextEvent: Event? { events.first { !$0.isAllDay && $0.end > now } }

    var conditionText: String? {
        guard let symbol = weather?.symbolName else { return nil }
        return HomeConceptText.condition(for: symbol)
    }

    var weatherIsRainy: Bool { weather.map { $0.symbolName.contains("rain") || $0.symbolName.contains("drizzle") } ?? false }
    var weatherIsCloudy: Bool { weather.map { $0.symbolName.contains("cloud") } ?? false }
}

enum HomeConceptText {
    static func condition(for s: String) -> String? {
        if s.contains("bolt") { return "Thunderstorms" }
        if s.contains("snow") { return "Snow" }
        if s.contains("drizzle") { return "Drizzle" }
        if s.contains("rain") { return "Rain" }
        if s.contains("fog") { return "Fog" }
        if s.contains("wind") { return "Windy" }
        if s.contains("cloud.sun") || s.contains("cloud.moon") { return "Partly cloudy" }
        if s.contains("cloud") { return "Cloudy" }
        if s.hasPrefix("sun") { return "Sunny" }
        if s.hasPrefix("moon") { return "Clear" }
        return nil
    }

    /// "1h 06m" / "42m".
    static func elapsed(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        if minutes < 60 { return "\(minutes)m" }
        return String(format: "%dh %02dm", minutes / 60, minutes % 60)
    }

    /// "1:06" for the giant numerals.
    static func clock(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    static func plural(_ n: Int, _ one: String, _ many: String) -> String {
        "\(n) \(n == 1 ? one : many)"
    }
}

// MARK: - Fonts (bundled OFL fonts, registered from data assets)

enum HomeConceptFonts {
    static let names = [
        "DMSerifDisplay-Regular", "DMSerifDisplay-Italic",
        "IBMPlexMono-Regular", "IBMPlexMono-Medium",
        "YoungSerif-Regular",
        "ArchivoBlack-Regular",
        "SpaceMono-Regular", "SpaceMono-Bold"
    ]

    private static var registered = false
    private static var graphicsFonts: [String: CGFont] = [:]

    static func registerIfNeeded() {
        guard !registered else { return }
        registered = true
        for name in names {
            guard let asset = NSDataAsset(name: "Font-\(name)"),
                  let provider = CGDataProvider(data: asset.data as CFData),
                  let font = CGFont(provider) else { continue }
            graphicsFonts[name] = font
            CTFontManagerRegisterGraphicsFont(font, nil)
        }
    }

    /// Builds the face straight from the bundled font data (no name lookup,
    /// so the app-wide rounded design can't swap it for system type), sized
    /// for the current Dynamic Type setting.
    static func font(_ name: String, _ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        registerIfNeeded()
        let raw = UIFontMetrics(forTextStyle: uiStyle(style)).scaledValue(for: size)
        // Display type is already huge; let it grow only a little so it
        // still fits at accessibility sizes (body copy scales fully).
        let scaled = size >= 40 ? min(raw, size * 1.2) : raw
        if let cg = graphicsFonts[name] {
            return Font(CTFontCreateWithGraphicsFont(cg, scaled, nil, nil))
        }
        if let ui = UIFont(name: name, size: scaled) {
            return Font(ui as CTFont)
        }
        return Font.custom(name, size: size, relativeTo: style)
    }

    private static func uiStyle(_ style: Font.TextStyle) -> UIFont.TextStyle {
        switch style {
        case .largeTitle: return .largeTitle
        case .title: return .title1
        case .title2: return .title2
        case .title3: return .title3
        case .headline: return .headline
        case .subheadline: return .subheadline
        case .callout: return .callout
        case .footnote: return .footnote
        case .caption: return .caption1
        case .caption2: return .caption2
        default: return .body
        }
    }
}

/// Picks the concept view for `HomeView`'s debug switch.
struct HomeConceptView: View {
    var concept: HomeConcept
    var data: HomeConceptData

    init(concept: HomeConcept, data: HomeConceptData) {
        HomeConceptFonts.registerIfNeeded()
        self.concept = concept
        self.data = data
    }

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            switch concept {
            case .editorial: EditorialHome(data: data)
            case .door: DoorHome(data: data)
            case .blocks: BlocksHome(data: data)
            }
        }
        .fontDesign(nil)
        // A solid status-bar band so content never scrolls under the clock.
        .safeAreaInset(edge: .top, spacing: 0) {
            Color.clear.frame(height: 0).background(statusBand)
        }
    }

    private var statusBand: Color {
        switch concept {
        case .editorial: return EditorialPalette.make(colorScheme).paper
        case .door: return DoorPalette.make(data.period, dark: colorScheme == .dark).skyTop
        case .blocks: return .black
        }
    }
}

// MARK: - A · The Daily (editorial)

private struct EditorialPalette {
    var paper: Color
    var ink: Color
    var accent: Color
    var muted: Color
    var rule: Color

    static func make(_ scheme: ColorScheme) -> EditorialPalette {
        scheme == .dark
            ? EditorialPalette(paper: hex(0x15110D), ink: hex(0xF2E8D6), accent: hex(0xE2714A), muted: hex(0xA79C8A), rule: hex(0xF2E8D6))
            : EditorialPalette(paper: hex(0xF3EBDD), ink: hex(0x1B1712), accent: hex(0xBF4A26), muted: hex(0x6E655A), rule: hex(0x1B1712))
    }
}

private func hex(_ value: UInt32) -> Color {
    Color(uiColor: HearthPalette.rgb(value))
}

private struct EditorialHome: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var data: HomeConceptData

    private var p: EditorialPalette { .make(colorScheme) }
    private func serif(_ size: CGFloat, _ style: Font.TextStyle) -> Font { HomeConceptFonts.font("DMSerifDisplay-Regular", size, relativeTo: style) }
    private func italic(_ size: CGFloat, _ style: Font.TextStyle) -> Font { HomeConceptFonts.font("DMSerifDisplay-Italic", size, relativeTo: style) }
    private func mono(_ size: CGFloat, _ style: Font.TextStyle) -> Font { HomeConceptFonts.font("IBMPlexMono-Medium", size, relativeTo: style) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                masthead
                cover
                    .padding(.top, 14)
                rule(3).padding(.top, 22)
                frontGrid
                    .padding(.vertical, 18)
                sectionHead("The Schedule", kicker: HomeConceptText.plural(data.events.count, "entry", "entries"))
                schedule
                if data.tracksBaby {
                    sectionHead("The Nursery", kicker: "Feeds · Diapers · Sleep")
                    nursery
                }
                sectionHead("Errands", kicker: "To-dos & groceries")
                errands
                rule(3).padding(.top, 28)
                Text(verbatim: "— 30 —")
                    .font(mono(12, .caption))
                    .foregroundStyle(p.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 40)
            .foregroundStyle(p.ink)
        }
        .sageTabBarClearance()
        .background(p.paper.ignoresSafeArea())
    }

    private func rule(_ weight: CGFloat) -> some View {
        Rectangle().fill(p.rule).frame(height: weight).accessibilityHidden(true)
    }

    private var masthead: some View {
        VStack(spacing: 6) {
            rule(1)
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("THE BRIGHTDOOR DAILY")
                    Spacer(minLength: 8)
                    Text(verbatim: "No. \(Calendar.current.ordinality(of: .day, in: .year, for: data.now) ?? 1)")
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("THE BRIGHTDOOR DAILY")
                    Text(verbatim: "No. \(Calendar.current.ordinality(of: .day, in: .year, for: data.now) ?? 1)")
                }
            }
            .font(mono(11, .caption))
            .tracking(2)
            rule(1)
        }
        .padding(.top, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("BrightDoor Daily")
    }

    private var cover: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(data.now, format: .dateTime.weekday(.wide))
                .font(serif(86, .largeTitle))
                .foregroundStyle(p.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(data.now, format: .dateTime.month(.wide).day())
                .font(italic(40, .title))
                .padding(.top, -14)
            Text(headline)
                .font(serif(30, .title2))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("home-greeting")
            Text(deck)
                .font(mono(12, .caption))
                .tracking(1)
                .foregroundStyle(p.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
    }

    private var headline: String {
        if let name = data.firstName { return "\(data.salutation), \(name)." }
        return "\(data.salutation)."
    }

    private var deck: String {
        var parts = [HomeConceptText.plural(data.dueTasks.count, "THING DUE", "THINGS DUE")]
        parts.append("\(data.groceries.count) ON THE LIST")
        if data.tracksBaby { parts.append(HomeConceptText.plural(data.feedsToday, "FEED", "FEEDS")) }
        return parts.joined(separator: "  ·  ")
    }

    @ViewBuilder
    private var frontGrid: some View {
        let layout = data.stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 18))
        layout {
            weatherColumn
                .frame(maxWidth: .infinity, alignment: .leading)
            if !data.stacks {
                Rectangle().fill(p.rule).frame(width: 1).accessibilityHidden(true)
            } else {
                rule(1)
            }
            tallyColumn
                .frame(maxWidth: data.stacks ? .infinity : 110, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var weatherColumn: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("WEATHER")
                .font(mono(11, .caption))
                .tracking(2)
                .foregroundStyle(p.accent)
            if let w = data.weather {
                Text(w.temperature)
                    .font(serif(104, .largeTitle))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.vertical, -10)
                Text(data.conditionText ?? "")
                    .font(italic(24, .title3))
                Text(verbatim: "High \(w.high) · Low \(w.low)")
                    .font(mono(12, .caption))
                    .foregroundStyle(p.muted)
                    .padding(.top, 2)
            } else {
                Text("Weather unavailable")
                    .font(italic(22, .title3))
            }
            Link("Weather", destination: data.weatherAttributionURL)
                .font(mono(12, .caption))
                .underline()
                .foregroundStyle(p.ink)
                .frame(minHeight: 30, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
    }

    private var tallyColumn: some View {
        Button { data.open(.todos) } label: {
            VStack(alignment: .leading, spacing: 10) {
                tally(data.dueTasks.count, "Due")
                tally(data.doneToday, "Done")
                tally(data.overdue, "Overdue", accent: data.overdue > 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(data.dueTasks.count) due, \(data.doneToday) done, \(data.overdue) overdue")
        .accessibilityHint("Opens To-dos")
    }

    private func tally(_ n: Int, _ label: String, accent: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(n)")
                .font(serif(44, .title))
                .foregroundStyle(accent ? p.accent : p.ink)
                .monospacedDigit()
            Text(label.uppercased())
                .font(mono(11, .caption))
                .tracking(1.5)
                .foregroundStyle(p.muted)
        }
    }

    private func sectionHead(_ title: String, kicker: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            rule(3)
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(italic(34, .title))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text(kicker.uppercased())
                    .font(mono(10, .caption2))
                    .tracking(1.5)
                    .foregroundStyle(p.muted)
                    .multilineTextAlignment(.trailing)
            }
            rule(1)
        }
        .padding(.top, 26)
        .padding(.bottom, 8)
    }

    private var schedule: some View {
        Button { data.open(.schedule) } label: {
            VStack(alignment: .leading, spacing: 0) {
                let rows = Array(data.events.prefix(6))
                if rows.isEmpty {
                    Text("Nothing on the calendar today.")
                        .font(italic(22, .title3))
                        .foregroundStyle(p.muted)
                        .padding(.vertical, 10)
                }
                let nowIndex = rows.firstIndex { !$0.isAllDay && $0.start > data.now } ?? rows.count
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, event in
                    if index == nowIndex {
                        nowRow
                    }
                    scheduleRow(event)
                }
                if nowIndex == rows.count, !rows.isEmpty {
                    nowRow
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens Schedule")
    }

    private var nowRow: some View {
        HStack(spacing: 8) {
            Text("NOW \(HomeConceptText.time(data.now))")
                .font(mono(11, .caption))
                .tracking(1.5)
                .foregroundStyle(p.accent)
                .fixedSize()
            Rectangle().fill(p.accent).frame(height: 2)
        }
        .padding(.vertical, 6)
        .accessibilityLabel("Now, \(HomeConceptText.time(data.now))")
    }

    private func scheduleRow(_ event: HomeConceptData.Event) -> some View {
        let past = !event.isAllDay && event.end <= data.now
        let layout = data.stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 14))
        return VStack(spacing: 0) {
            layout {
                Text(event.isAllDay ? "ALL DAY" : HomeConceptText.time(event.start))
                    .font(mono(12, .caption))
                    .monospacedDigit()
                    .foregroundStyle(past ? p.muted : p.accent)
                    .frame(minWidth: data.stacks ? nil : 74, alignment: .leading)
                Text(event.title)
                    .font(serif(22, .title3))
                    .strikethrough(past, color: p.muted)
                    .foregroundStyle(past ? p.muted : p.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 9)
            Rectangle().fill(p.rule.opacity(0.25)).frame(height: 0.5)
        }
        .accessibilityElement(children: .combine)
    }

    private var nursery: some View {
        Button { data.open(.kids) } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(data.lastFeed.map { HomeConceptText.elapsed(data.now.timeIntervalSince($0)) } ?? "—")
                        .font(serif(64, .largeTitle))
                        .foregroundStyle(p.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text("since the\nlast feed")
                        .font(italic(20, .title3))
                        .fixedSize()
                }
                if let next = data.nextFeed {
                    Text("NEXT FEED ~\(next.timeText)\(next.countdownText.map { " · \($0.uppercased())" } ?? "")")
                        .font(mono(12, .caption))
                        .tracking(1)
                }
                let layout = data.stacks
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
                layout {
                    nurseryStat("\(data.feedsToday)", "Feeds")
                    nurseryStat("\(data.diapersToday)", "Diapers")
                    nurseryStat(HomeConceptText.elapsed(data.sleepToday), data.asleepSince == nil ? "Sleep · awake" : "Sleep · asleep")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(nurseryLabel)
        .accessibilityHint("Opens Kids")
    }

    private var nurseryLabel: String {
        var s = data.lastFeed.map { "Last feed \(HomeConceptText.elapsed(data.now.timeIntervalSince($0))) ago. " } ?? "No feed logged. "
        s += "\(data.feedsToday) feeds, \(data.diapersToday) diapers, \(HomeConceptText.elapsed(data.sleepToday)) of sleep today."
        return s
    }

    private func nurseryStat(_ value: String, _ label: String) -> some View {
        HStack(spacing: 0) {
            Rectangle().fill(p.rule).frame(width: 2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(serif(30, .title2))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(label.uppercased())
                    .font(mono(10, .caption2))
                    .tracking(1.2)
                    .foregroundStyle(p.muted)
            }
            .padding(.leading, 8)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var errands: some View {
        let layout = data.stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 18))
        layout {
            errandColumn(title: "To-dos", big: "\(data.doneToday)/\(data.taskTotal)", caption: "done today", items: data.dueTasks.prefix(2).map(\.displayTitle), tab: .todos)
            if !data.stacks { Rectangle().fill(p.rule).frame(width: 1).accessibilityHidden(true) }
            errandColumn(title: "Groceries", big: "\(data.groceries.count)", caption: "on the list", items: data.groceries.prefix(2).map(\.displayTitle), tab: .groceries)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func errandColumn(title: String, big: String, caption: String, items: [String], tab: HubTab) -> some View {
        Button { data.open(tab) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(title.uppercased())
                    .font(mono(11, .caption))
                    .tracking(2)
                    .foregroundStyle(p.accent)
                Text(big)
                    .font(serif(54, .largeTitle))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(caption)
                    .font(italic(18, .body))
                    .foregroundStyle(p.muted)
                ForEach(items, id: \.self) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(verbatim: "▢")
                            .font(mono(12, .caption))
                            .accessibilityHidden(true)
                        Text(item)
                            .font(serif(18, .body))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(tab == .groceries ? "Opens Groceries" : "Opens To-dos")
    }
}

// MARK: - B · The Door (the BrightDoor house)

private struct DoorPalette {
    var skyTop: Color
    var skyBottom: Color
    var wall: Color
    var roof: Color
    var door: Color
    var trim: Color
    var window: Color
    var windowLit: Bool
    var ground: Color
    var celestial: Color
    var page: Color
    var ink: Color
    var soft: Color

    static func make(_ period: HomeGreetingPeriod, dark: Bool) -> DoorPalette {
        let night = dark || period == .evening
        let sky: (Color, Color)
        switch (period, dark) {
        case (.morning, false): sky = (hex(0xF6B38E), hex(0xFCE3C4))
        case (.afternoon, false): sky = (hex(0x7EC4E0), hex(0xCDEBF2))
        case (.evening, false): sky = (hex(0x3B2F6B), hex(0xE2876A))
        case (.morning, true): sky = (hex(0x1B1E3D), hex(0x5A3D55))
        case (.afternoon, true): sky = (hex(0x101C33), hex(0x2B3D5C))
        case (.evening, true): sky = (hex(0x0B0B1E), hex(0x2B1F45))
        }
        return DoorPalette(
            skyTop: sky.0,
            skyBottom: sky.1,
            wall: dark ? hex(0x6B4B3E) : hex(0xF0C9A2),
            roof: dark ? hex(0x5A2A22) : hex(0xC2513A),
            door: dark ? hex(0x1F4A40) : hex(0x245C4E),
            trim: dark ? hex(0xD9C7B0) : hex(0xFFF6EA),
            window: night ? hex(0xFFC867) : hex(0xBFE3EE),
            windowLit: night,
            ground: dark ? hex(0x23331F) : hex(0x8DBE6E),
            celestial: night ? hex(0xF6EFD9) : hex(0xFFD45C),
            page: dark ? hex(0x14110F) : hex(0xFBF5EC),
            ink: dark ? hex(0xF5ECDD) : hex(0x2A211B),
            soft: dark ? hex(0xBCAF9E) : hex(0x7A6B5E)
        )
    }
}

private struct DoorHome: View {
    @Environment(\.colorScheme) private var colorScheme
    var data: HomeConceptData

    private var p: DoorPalette { .make(data.period, dark: colorScheme == .dark) }
    private func young(_ size: CGFloat, _ style: Font.TextStyle) -> Font {
        HomeConceptFonts.font("YoungSerif-Regular", size, relativeTo: style)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                DoorScene(palette: p, data: data)
                    .frame(height: 430)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(sceneLabel)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("home-greeting")
                weatherStrip
                // A dollhouse cutaway: rooms stacked floor on floor inside
                // the house walls, split by wooden floor slabs.
                VStack(spacing: 0) {
                    if data.tracksBaby {
                        room(number: 1, name: "Nursery", field: colorScheme == .dark ? hex(0x2F2742) : hex(0xE8DDF6), accent: hex(0x7A5BC7), tab: .kids) { nursery }
                    }
                    room(number: 2, name: "Hallway calendar", field: colorScheme == .dark ? hex(0x3A3220) : hex(0xFBEBB8), accent: hex(0xB9862A), tab: .schedule) { hallway }
                    room(number: 3, name: "Study", field: colorScheme == .dark ? hex(0x1D3A31) : hex(0xD3EBDD), accent: hex(0x2F7A5F), tab: .todos) { study }
                    room(number: 4, name: "Kitchen", field: colorScheme == .dark ? hex(0x40261F) : hex(0xFAD9CB), accent: hex(0xC2513A), tab: .groceries) { kitchen }
                }
                .padding(.horizontal, 12)
                .background(p.wall)
                .overlay(alignment: .bottom) { foundation }
                .padding(.bottom, 40)
            }
            .foregroundStyle(p.ink)
        }
        .sageTabBarClearance()
        .background(p.page.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
    }

    private var floorSlab: some View {
        VStack(spacing: 0) {
            Rectangle().fill(hex(0x8A5A3B))
            Rectangle().fill(hex(0x5E3B25)).frame(height: 3)
        }
        .frame(height: 12)
        .padding(.horizontal, -12)
        .accessibilityHidden(true)
    }

    private var foundation: some View {
        Rectangle().fill(hex(0x6B6259)).frame(height: 14).accessibilityHidden(true)
    }

    private var sceneLabel: String {
        var s = data.spokenGreeting
        if let w = data.weather { s += ". \(w.temperature), \(data.conditionText ?? "")" }
        return s
    }

    private var weatherStrip: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { weatherBits }
            VStack(alignment: .leading, spacing: 4) { weatherBits }
        }
        .font(.subheadline.weight(.semibold))
        .fontDesign(.rounded)
        .foregroundStyle(p.ink)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(p.ground.opacity(colorScheme == .dark ? 1 : 0.35))
    }

    @ViewBuilder
    private var weatherBits: some View {
        if let w = data.weather {
            Image(systemName: w.symbolName).symbolRenderingMode(.multicolor).accessibilityHidden(true)
            Text(verbatim: "\(data.conditionText ?? "")  H \(w.high)  L \(w.low)")
        }
        Link("Weather", destination: data.weatherAttributionURL)
            .underline()
            .frame(minHeight: 30)
    }

    private func room<Content: View>(number: Int, name: String, field: Color, accent: Color, tab: HubTab, @ViewBuilder content: () -> Content) -> some View {
        Button { data.open(tab) } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    // A little door-number plaque per room.
                    Text("\(number)")
                        .font(young(15, .footnote))
                        .foregroundStyle(.white)
                        .frame(minWidth: 28, minHeight: 28)
                        .background(Capsule().fill(accent))
                        .accessibilityHidden(true)
                    Text(name)
                        .font(young(22, .title3))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(accent)
                        .accessibilityHidden(true)
                }
                content()
            }
            .padding(18)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .bottom) {
                // Wallpaper field with a skirting board along the floor.
                VStack(spacing: 0) {
                    field
                    Rectangle().fill(accent.opacity(0.55)).frame(height: 6)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { floorSlab }
    }

    // Nursery: a wall clock whose amber arc runs from the last feed to now.
    private var nursery: some View {
        let layout = data.stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 18))
        return layout {
            FeedWallClock(lastFeed: data.lastFeed, now: data.now, ink: p.ink, arc: hex(0xF08A3C))
                .frame(width: 128, height: 128)
            VStack(alignment: .leading, spacing: 8) {
                if let next = data.nextFeed {
                    Text("Next feed ~\(next.timeText)")
                        .font(young(18, .headline))
                }
                HStack(spacing: 10) {
                    frame("\(data.feedsToday)", "feeds")
                    frame("\(data.diapersToday)", "diapers")
                    frame(HomeConceptText.elapsed(data.sleepToday), "sleep")
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Last feed \(data.lastFeed.map { HomeConceptText.elapsed(data.now.timeIntervalSince($0)) } ?? "not logged") ago. \(data.feedsToday) feeds, \(data.diapersToday) diapers, \(HomeConceptText.elapsed(data.sleepToday)) sleep today.")
    }

    // A tiny picture frame on the nursery wall.
    private func frame(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(young(18, .headline))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption2.weight(.semibold))
                .fontDesign(.rounded)
                .foregroundStyle(p.soft)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 8)
        .frame(minWidth: 56)
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(p.ink.opacity(0.7), lineWidth: 2))
    }

    // Hallway: event tags hanging from a rail.
    private var hallway: some View {
        let rows = Array(data.events.filter { !$0.isAllDay }.prefix(4))
        return VStack(alignment: .leading, spacing: 0) {
            Capsule().fill(p.ink.opacity(0.8)).frame(height: 3).accessibilityHidden(true)
            if rows.isEmpty {
                Text("Nothing hanging up today")
                    .font(young(17, .body))
                    .foregroundStyle(p.soft)
                    .padding(.top, 10)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 8) { tags(rows) }
                    VStack(alignment: .leading, spacing: 8) { tags(rows) }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func tags(_ rows: [HomeConceptData.Event]) -> some View {
        ForEach(Array(rows.enumerated()), id: \.element.id) { index, event in
            let past = event.end <= data.now
            VStack(spacing: 0) {
                Rectangle().fill(p.ink.opacity(0.6)).frame(width: 1.5, height: 12).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(HomeConceptText.time(event.start))
                        .font(.caption.weight(.bold))
                        .fontDesign(.rounded)
                    Text(event.title)
                        .font(young(14, .footnote))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
                .frame(width: 78, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(past ? p.page.opacity(0.5) : p.page))
                .opacity(past ? 0.55 : 1)
                .rotationEffect(.degrees(index % 2 == 0 ? -3 : 2.5))
            }
        }
    }

    // Study: a chalkboard with tally marks for what's done.
    private var study: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(data.doneToday) of \(data.taskTotal)")
                    .font(young(34, .title))
                Text("done today")
                    .font(.subheadline.weight(.semibold))
                    .fontDesign(.rounded)
            }
            TallyMarks(count: data.doneToday, remaining: data.dueTasks.count)
                .frame(height: 30)
                .accessibilityHidden(true)
            ForEach(data.dueTasks.prefix(2)) { task in
                Text("· \(task.displayTitle)")
                    .font(young(16, .body))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(hex(0xF4F1E6))
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(hex(0x24453A)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(hex(0x9C6B43), lineWidth: 5))
        .accessibilityElement(children: .combine)
    }

    // Kitchen: the fridge, with the list count and two sticky notes.
    private var kitchen: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 8).fill(p.trim).frame(height: 34)
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(p.trim)
                    Text("\(data.groceries.count)")
                        .font(young(34, .title))
                        .foregroundStyle(hex(0x2A211B))
                }
                .frame(height: 74)
            }
            .frame(width: 76)
            .overlay(alignment: .leading) {
                VStack(spacing: 50) {
                    Capsule().fill(hex(0x9A8F84)).frame(width: 3, height: 16)
                    Capsule().fill(hex(0x9A8F84)).frame(width: 3, height: 22)
                }
                .padding(.leading, 6)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(data.groceries.prefix(2).enumerated()), id: \.element.id) { index, item in
                    Text(item.displayTitle)
                        .font(young(15, .footnote))
                        .foregroundStyle(hex(0x2A211B))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(8)
                        .background(Rectangle().fill(index == 0 ? hex(0xFFE57A) : hex(0xA8E6CF)))
                        .rotationEffect(.degrees(index == 0 ? -2 : 3))
                }
                if data.groceries.count > 2 {
                    Text("+\(data.groceries.count - 2) more")
                        .font(.footnote.weight(.semibold))
                        .fontDesign(.rounded)
                        .foregroundStyle(p.soft)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Groceries: \(data.groceries.count) on the list\(data.groceries.first.map { ", including \($0.displayTitle)" } ?? "")")
    }
}

/// The house: sky, sun or moon, clouds/rain, roof, lit windows, the
/// green front door with the temperature as its house number.
private struct DoorScene: View {
    var palette: DoorPalette
    var data: HomeConceptData

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let houseW = min(w * 0.72, 300)
            let houseH = h * 0.36
            let houseX = (w - houseW) / 2
            let groundY = h * 0.86
            let houseTop = groundY - houseH
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [palette.skyTop, palette.skyBottom], startPoint: .top, endPoint: .bottom)
                Circle()
                    .fill(palette.celestial)
                    .frame(width: 64, height: 64)
                    .shadow(color: palette.celestial.opacity(0.7), radius: 24)
                    .offset(x: w * 0.74, y: h * 0.14)
                if data.weatherIsCloudy || data.weatherIsRainy {
                    cloud.offset(x: w * 0.12, y: h * 0.16)
                    cloud.scaleEffect(0.7).offset(x: w * 0.52, y: h * 0.24)
                }
                if data.weatherIsRainy {
                    ForEach(0..<14, id: \.self) { i in
                        Capsule().fill(Color.white.opacity(0.5))
                            .frame(width: 2, height: 12)
                            .rotationEffect(.degrees(12))
                            .offset(x: CGFloat(i) * w / 14 + 8, y: h * 0.3 + CGFloat(i % 3) * 18)
                    }
                }
                // Greeting over the sky.
                VStack(alignment: .leading, spacing: 2) {
                    Text(data.salutation)
                        .font(HomeConceptFonts.font("YoungSerif-Regular", 22, relativeTo: .title3))
                    if let name = data.firstName {
                        Text(name)
                            .font(HomeConceptFonts.font("YoungSerif-Regular", 44, relativeTo: .largeTitle))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .foregroundStyle(palette.windowLit ? Color.white : hex(0x2A211B))
                .padding(.leading, 22)
                .padding(.top, 70)
                // Ground.
                Rectangle().fill(palette.ground).frame(width: w, height: h - groundY).offset(y: groundY)
                // Path to the door.
                Path { path in
                    path.move(to: CGPoint(x: w / 2 - 22, y: groundY))
                    path.addLine(to: CGPoint(x: w / 2 + 22, y: groundY))
                    path.addLine(to: CGPoint(x: w / 2 + 60, y: h))
                    path.addLine(to: CGPoint(x: w / 2 - 60, y: h))
                    path.closeSubpath()
                }
                .fill(palette.trim.opacity(0.75))
                // Roof.
                Path { path in
                    path.move(to: CGPoint(x: houseX - 18, y: houseTop + 2))
                    path.addLine(to: CGPoint(x: w / 2, y: houseTop - houseH * 0.62))
                    path.addLine(to: CGPoint(x: houseX + houseW + 18, y: houseTop + 2))
                    path.closeSubpath()
                }
                .fill(palette.roof)
                // Chimney.
                Rectangle().fill(palette.roof).frame(width: 22, height: 38)
                    .offset(x: houseX + houseW * 0.72, y: houseTop - houseH * 0.52)
                // Walls.
                Rectangle().fill(palette.wall)
                    .frame(width: houseW, height: houseH)
                    .offset(x: houseX, y: houseTop)
                // Windows.
                window.offset(x: houseX + houseW * 0.1, y: houseTop + houseH * 0.2)
                window.offset(x: houseX + houseW * 0.9 - 52, y: houseTop + houseH * 0.2)
                // Round attic window.
                Circle().fill(palette.window).frame(width: 26, height: 26)
                    .overlay(Circle().strokeBorder(palette.trim, lineWidth: 3))
                    .offset(x: w / 2 - 13, y: houseTop - houseH * 0.3)
                // The door, with the temperature as the house number.
                door
                    .frame(width: 66, height: houseH * 0.78)
                    .offset(x: w / 2 - 33, y: groundY - houseH * 0.78)
            }
        }
        .clipped()
    }

    private var cloud: some View {
        HStack(spacing: -18) {
            Circle().frame(width: 40, height: 40)
            Circle().frame(width: 56, height: 56).offset(y: -8)
            Circle().frame(width: 42, height: 42)
        }
        .foregroundStyle(Color.white.opacity(0.85))
    }

    private var window: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4).fill(palette.window)
            Rectangle().fill(palette.trim).frame(width: 3)
            Rectangle().fill(palette.trim).frame(height: 3)
        }
        .frame(width: 52, height: 48)
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(palette.trim, lineWidth: 4))
        .shadow(color: palette.windowLit ? palette.window.opacity(0.8) : .clear, radius: 14)
    }

    private var door: some View {
        ZStack(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: 33, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 33)
                .fill(palette.door)
            UnevenRoundedRectangle(topLeadingRadius: 33, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 33)
                .stroke(palette.trim, lineWidth: 4)
            if let w = data.weather {
                Text(w.temperature)
                    .font(HomeConceptFonts.font("YoungSerif-Regular", 15, relativeTo: .footnote))
                    .foregroundStyle(hex(0x2A211B))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 3).fill(hex(0xE9C46A)))
                    .padding(.top, 22)
            }
            Circle().fill(hex(0xE9C46A)).frame(width: 8, height: 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .padding(.trailing, 10)
        }
    }
}

/// Nursery wall clock: twelve ticks, an amber arc from the last feed to now
/// (on a three-hour face), and the time since the last feed in the middle.
private struct FeedWallClock: View {
    var lastFeed: Date?
    var now: Date
    var ink: Color
    var arc: Color

    var body: some View {
        let elapsed = lastFeed.map { now.timeIntervalSince($0) } ?? 0
        let fraction = min(max(elapsed / (3 * 3600), 0), 1)
        ZStack {
            Circle().fill(Color.white.opacity(0.85))
            Circle().strokeBorder(ink, lineWidth: 4)
            ForEach(0..<12, id: \.self) { i in
                Capsule().fill(ink.opacity(0.7))
                    .frame(width: 2, height: i % 3 == 0 ? 10 : 5)
                    .offset(y: -50)
                    .rotationEffect(.degrees(Double(i) * 30))
            }
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(arc, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(16)
            VStack(spacing: 0) {
                Text(lastFeed.map { _ in HomeConceptText.elapsed(elapsed) } ?? "—")
                    .font(HomeConceptFonts.font("YoungSerif-Regular", 20, relativeTo: .headline))
                    .foregroundStyle(hex(0x2A211B))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("since feed")
                    .font(.caption2.weight(.semibold))
                    .fontDesign(.rounded)
                    .foregroundStyle(hex(0x7A6B5E))
            }
            .padding(.horizontal, 26)
        }
    }
}

/// Chalk tally marks: groups of five for what's done, faint dots for
/// what's left.
private struct TallyMarks: View {
    var count: Int
    var remaining: Int

    var body: some View {
        HStack(spacing: 14) {
            ForEach(0..<max((count + 4) / 5, 0), id: \.self) { group in
                let inGroup = min(5, count - group * 5)
                ZStack {
                    HStack(spacing: 5) {
                        ForEach(0..<min(inGroup, 4), id: \.self) { _ in
                            Capsule().fill(Color.white.opacity(0.9)).frame(width: 3, height: 26)
                        }
                    }
                    if inGroup == 5 {
                        Capsule().fill(Color.white.opacity(0.9)).frame(width: 34, height: 3).rotationEffect(.degrees(-28))
                    }
                }
            }
            ForEach(0..<min(remaining, 12), id: \.self) { _ in
                Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 1.5).frame(width: 10, height: 10)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - C · Blocks (color bands)

private struct BlocksHome: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var data: HomeConceptData

    private var dark: Bool { colorScheme == .dark }
    private func chunky(_ size: CGFloat, _ style: Font.TextStyle) -> Font {
        HomeConceptFonts.font("ArchivoBlack-Regular", size, relativeTo: style)
    }
    private func mono(_ size: CGFloat, _ style: Font.TextStyle, bold: Bool = true) -> Font {
        HomeConceptFonts.font(bold ? "SpaceMono-Bold" : "SpaceMono-Regular", size, relativeTo: style)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                band(index: 1, title: "Weather", color: dark ? hex(0x1A2FB0) : hex(0x2643F2), text: .white, tab: nil) { weather }
                band(index: 2, title: "Today", color: dark ? hex(0xC23F27) : hex(0xFF5B3A), text: .black, tab: .schedule) { today }
                if data.tracksBaby {
                    band(index: 3, title: "Baby", color: dark ? hex(0x7FA516) : hex(0xC7F43A), text: .black, tab: .kids) { baby }
                }
                band(index: data.tracksBaby ? 4 : 3, title: "To-dos", color: dark ? hex(0x4B2DB8) : hex(0x7B4DFF), text: .white, tab: .todos) { todos }
                band(index: data.tracksBaby ? 5 : 4, title: "Groceries", color: dark ? hex(0xC98F00) : hex(0xFFC51C), text: .black, tab: .groceries) { groceries }
            }
        }
        .sageTabBarClearance()
        .background(alignment: .top) {
            VStack(spacing: 0) {
                (dark ? hex(0x1A2FB0) : hex(0x2643F2)).frame(height: 400)
                (dark ? hex(0xC98F00) : hex(0xFFC51C))
            }
            .ignoresSafeArea()
        }
        .ignoresSafeArea(edges: .top)
    }

    private func band<Content: View>(index: Int, title: String, color: Color, text: Color, tab: HubTab?, @ViewBuilder content: () -> Content) -> some View {
        let panel = VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(String(format: "%02d / %@", index, title.uppercased()))
                    .font(mono(13, .caption))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if tab != nil {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 18, weight: .black))
                        .accessibilityHidden(true)
                }
            }
            content()
        }
        .foregroundStyle(text)
        .padding(.horizontal, 22)
        .padding(.top, index == 1 ? 110 : 26)
        .padding(.bottom, 30)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color)
        return Group {
            if let tab {
                Button { data.open(tab) } label: { panel.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
            } else {
                panel
            }
        }
    }

    private var weather: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text((data.firstName.map { "\(data.salutation), \($0)" } ?? data.salutation).uppercased())
                .font(mono(15, .headline))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("home-greeting")
            Text(data.weather?.temperature ?? "—")
                .font(chunky(150, .largeTitle))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .padding(.vertical, -18)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { weatherFacts }
                VStack(alignment: .leading, spacing: 4) { weatherFacts }
            }
        }
    }

    @ViewBuilder
    private var weatherFacts: some View {
        if let w = data.weather {
            Text(verbatim: "\((data.conditionText ?? "").uppercased())  H\(w.high)  L\(w.low)")
                .font(mono(14, .subheadline))
        }
        Link("Weather", destination: data.weatherAttributionURL)
            .font(mono(14, .subheadline))
            .underline()
            .foregroundStyle(.white)
            .frame(minHeight: 30)
    }

    private var today: some View {
        let timed = data.events.filter { !$0.isAllDay }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(data.events.count)")
                    .font(chunky(96, .largeTitle))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(data.events.count == 1 ? "EVENT" : "EVENTS")
                    .font(mono(16, .headline))
            }
            .padding(.vertical, -10)
            BlocksDayBar(events: timed, now: data.now)
                .frame(height: 34)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(timed.filter { $0.end > data.now }.count) of \(timed.count) events still to come today")
            if let next = data.nextEvent {
                Text("NEXT → \(HomeConceptText.time(next.start))  \(next.title.uppercased())")
                    .font(mono(14, .subheadline))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var baby: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(data.lastFeed.map { HomeConceptText.clock(data.now.timeIntervalSince($0)) } ?? "—")
                    .font(chunky(96, .largeTitle))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text("SINCE\nFEED")
                    .font(mono(14, .headline))
                    .fixedSize()
            }
            .padding(.vertical, -10)
            VStack(alignment: .leading, spacing: 6) {
                chunkyBar("FEEDS", value: data.feedsToday, max: 10, label: "\(data.feedsToday)")
                chunkyBar("DIAPERS", value: data.diapersToday, max: 10, label: "\(data.diapersToday)")
                chunkyBar("SLEEP", value: Int(data.sleepToday / 3600), max: 16, label: HomeConceptText.elapsed(data.sleepToday))
            }
            if let next = data.nextFeed {
                Text("NEXT FEED ~\(next.timeText)")
                    .font(mono(14, .subheadline))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Last feed \(data.lastFeed.map { HomeConceptText.elapsed(data.now.timeIntervalSince($0)) } ?? "not logged") ago. \(data.feedsToday) feeds, \(data.diapersToday) diapers, \(HomeConceptText.elapsed(data.sleepToday)) sleep today.")
    }

    private func chunkyBar(_ name: String, value: Int, max maxValue: Int, label: String) -> some View {
        let layout = data.stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
        return layout {
            Text(name)
                .font(mono(12, .caption))
                .frame(minWidth: data.stacks ? nil : 70, alignment: .leading)
            GeometryReader { geo in
                let fraction = CGFloat(min(max(Double(value) / Double(Swift.max(maxValue, 1)), 0.04), 1))
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.black.opacity(0.15))
                    Rectangle().fill(Color.black).frame(width: geo.size.width * fraction)
                }
            }
            .frame(height: 16)
            Text(label)
                .font(mono(13, .caption))
                .frame(minWidth: 54, alignment: .trailing)
        }
    }

    private var todos: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(data.doneToday)")
                    .font(chunky(96, .largeTitle))
                Text("/\(data.taskTotal)")
                    .font(chunky(44, .title))
                    .opacity(0.6)
                Text("DONE")
                    .font(mono(16, .headline))
                    .padding(.leading, 6)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.vertical, -10)
            HStack(spacing: 4) {
                ForEach(0..<max(min(data.taskTotal, 12), 1), id: \.self) { i in
                    Rectangle()
                        .fill(i < data.doneToday ? Color.white : Color.white.opacity(0.25))
                        .frame(height: 22)
                }
            }
            .accessibilityHidden(true)
            ForEach(data.dueTasks.prefix(2)) { task in
                Text("□ \(task.displayTitle.uppercased())")
                    .font(mono(13, .subheadline))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var groceries: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(data.groceries.count)")
                    .font(chunky(96, .largeTitle))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text("ON THE\nLIST")
                    .font(mono(14, .headline))
                    .fixedSize()
            }
            .padding(.vertical, -10)
            Text(data.groceries.prefix(2).map { $0.displayTitle.uppercased() }.joined(separator: " · ") + (data.groceries.count > 2 ? " +\(data.groceries.count - 2)" : ""))
                .font(mono(14, .subheadline))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A chunky black day bar, 7 AM–9 PM: white blocks for events (faded
/// once past) and a black "now" pin.
private struct BlocksDayBar: View {
    var events: [HomeConceptData.Event]
    var now: Date

    var body: some View {
        GeometryReader { geo in
            let day = Calendar.current.startOfDay(for: now)
            let start = day.addingTimeInterval(7 * 3600)
            let end = day.addingTimeInterval(21 * 3600)
            let span = end.timeIntervalSince(start)
            let x: (Date) -> CGFloat = { date in
                geo.size.width * CGFloat(min(max(date.timeIntervalSince(start) / span, 0), 1))
            }
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.black).frame(height: 22).offset(y: 6)
                ForEach(events) { event in
                    let x0 = x(event.start)
                    let x1 = max(x(event.end), x0 + 8)
                    Rectangle()
                        .fill(event.end <= now ? hex(0xFFB199) : Color.white)
                        .frame(width: x1 - x0, height: 14)
                        .offset(x: x0, y: 10)
                }
                Rectangle().fill(Color.white).frame(width: 4, height: 34).offset(x: x(now) - 2)
            }
        }
    }
}
