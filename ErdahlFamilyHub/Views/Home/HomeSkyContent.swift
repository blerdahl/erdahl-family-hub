import SwiftUI

// MARK: - r18 V1 "Sky" Home

extension HomeView {
    var skyPhase: SkyPhase { SkyPhase.seeded() ?? SkyPhase.current() }

    /// Dark ink over the pale morning/day sky (light mode only).
    var skyUsesInk: Bool { colorScheme == .light && !skyPhase.isDarkSky }

    /// r23b: evening/night in light mode use darker tinted glass for chips and strip.
    var skyUsesDuskGlass: Bool { colorScheme == .light && skyPhase.isDarkSky }

    /// Full-bleed sky hero: greeting, name, big thin temperature,
    /// condition + H/L, attribution, glassy status chips and the hourly strip.
    var skyHero: some View {
        let snapshot = weather.snapshot
        let condition = SkyCondition.from(symbolName: snapshot?.symbolName ?? "sun.max.fill")
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(greeting.salutation + (greeting.firstName == nil ? "" : ","))
                    .font(.title3.weight(.medium))
                    .foregroundStyle(SkyInk.secondary(skyUsesInk, whiteOpacity: 0.9))
                    .fixedSize(horizontal: false, vertical: true)
                if let name = greeting.firstName {
                    Text(name)
                        .font(.system(size: 40, weight: .bold))
                        .tracking(-1)
                        .foregroundStyle(SkyInk.primary(skyUsesInk))
                        .lineLimit(HomeGreetingLayout.nameLineLimit)
                        .minimumScaleFactor(CGFloat(HomeGreetingLayout.nameMinimumScaleFactor))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(greeting.spoken)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("home-greeting")
            .padding(.top, 6)

            if let snapshot {
                skyTemperatureRow(snapshot)
                    .padding(.top, 18)
            }

            skyChips
                .padding(.top, 16)

            if !weather.hourly.isEmpty {
                SkyHourlyStrip(items: weather.hourly)
                    .padding(.top, 14)
            }
        }
        .padding(.horizontal, iPadWide ? 28 : 16)
        .padding(.bottom, 26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .top) {
            SkyBackdrop(phase: skyPhase, condition: condition)
                // Reach up behind the navigation bar and status bar.
                .padding(.top, -160)
                // r23b: and a little below the hero, so the evening/night fade
                // to cream finishes under the hourly strip.
                .padding(.bottom, -70)
        }
    }

    @ViewBuilder
    private func skyTemperatureRow(_ snapshot: WeatherStore.Snapshot) -> some View {
        let ax = dynamicTypeSize.isAccessibilitySize
        let layout = ax
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 12))
        layout {
            Text(snapshot.temperature)
                // r23: light instead of thin so the digits hold up over the sky.
                .font(.system(size: 92, weight: .light))
                .tracking(-4)
                .foregroundStyle(SkyInk.primary(skyUsesInk))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if !ax { Spacer(minLength: 8) }
            VStack(alignment: ax ? .leading : .trailing, spacing: 2) {
                Text(snapshot.conditionDisplay)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(SkyInk.primary(skyUsesInk))
                Text("H:\(snapshot.high)   L:\(snapshot.low)")
                    .font(.body.weight(.medium))
                    .foregroundStyle(SkyInk.secondary(skyUsesInk, whiteOpacity: 0.88))
                Link("Weather", destination: weatherAttributionURL)
                    .font(.footnote)
                    .underline()
                    .foregroundStyle(SkyInk.secondary(skyUsesInk, whiteOpacity: 0.85))
                    .padding(.top, 2)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
    }

    private var skyChipItems: [(String, String)] {
        var items: [(String, String)] = []
        if reminders.access == .granted {
            let overdue = reminders.hasLoaded ? reminders.overdueCount : (cache?.overdueCount ?? 0)
            let due = reminders.hasLoaded ? dueTodayCount : (cache?.dueTodayCount ?? 0)
            if overdue > 0 { items.append(("exclamationmark.triangle", "\(overdue) overdue")) }
            items.append(("checkmark.circle", "\(due) due today"))
        }
        if showsFirstKidNextFeed, entitlements.isUnlocked(.predictions), let next = jack.summary?.nextFeed {
            items.append(("waterbottle", "Next feed \(next.timeText)"))
        }
        return items
    }

    @ViewBuilder
    private var skyChips: some View {
        let items = skyChipItems
        if !items.isEmpty {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
            layout {
                ForEach(items, id: \.1) { symbol, text in
                    HStack(spacing: 6) {
                        Image(systemName: symbol)
                            .font(.subheadline.weight(.semibold))
                        Text(text)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(SkyInk.primary(skyUsesInk))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(skyUsesDuskGlass ? SkyInk.duskGlass : SkyInk.fill(skyUsesInk), in: Capsule())
                    .overlay(Capsule().strokeBorder(SkyInk.stroke(skyUsesInk, whiteOpacity: 0.22), lineWidth: 0.75))
                }
            }
        }
    }
}

/// Frosted hourly forecast strip (real WeatherKit hourly data).
struct SkyHourlyStrip: View {
    var items: [WeatherStore.HourlyItem]
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.hubIPadWide) private var iPadWide
    /// iPad has room for more hours in the strip (the store keeps up to 12).
    private var hourLimit: Int { iPadWide ? 12 : 6 }

    private func column(index: Int, item: WeatherStore.HourlyItem) -> some View {
        VStack(spacing: 6) {
            Text(index == 0 ? "Now" : item.date.formatted(.dateTime.hour()))
                .font(.footnote.weight(.semibold))
                .opacity(0.85)
                .fixedSize()
            Image(systemName: item.symbolName)
                .font(.title3)
                .symbolRenderingMode(.monochrome)
                .frame(height: 26)
            Text(item.temperature)
                .font(.body.weight(.semibold))
                .fixedSize()
        }
        .foregroundStyle(SkyInk.primary(inkOnSky))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    @Environment(\.skyInkOnSky) private var inkOnSky
    @Environment(\.skyDuskGlass) private var duskGlass

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // Large text: scroll sideways instead of truncating hours.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 26) {
                        ForEach(Array(items.prefix(6).enumerated()), id: \.element.id) { index, item in
                            column(index: index, item: item)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            } else {
                HStack(spacing: 0) {
                    ForEach(Array(items.prefix(hourLimit).enumerated()), id: \.element.id) { index, item in
                        column(index: index, item: item)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 6)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 6)
        .background(duskGlass ? SkyInk.duskGlass : SkyInk.fill(inkOnSky), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(SkyInk.stroke(inkOnSky, whiteOpacity: 0.2), lineWidth: 0.75))
        .accessibilityElement(children: .combine)
    }
}

extension HomeView {
    /// V1 Sky is the default Home. `-HomeVariant classic` shows the r15c
    /// layout, and A/B/C still show the r16 explorations.
    var skyEnabled: Bool {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-HomeVariant"), i + 1 < args.count {
            return args[i + 1].lowercased() == "sky"
        }
        return true
    }

    @ViewBuilder
    var skyContent: some View {
        if usesIPadColumns {
            iPadSkyContent
        } else {
            phoneSkyContent
        }
    }

    /// Home "Hero" redesign for iPhone (`home-v2-hero.png`):
    /// Night-sky greeting + date + weather pill (with moon clear of the name),
    /// sage green "Now" hero card with countdown & next event, horizontal
    /// "Today" event strip, kid card with Wren/Theo switch and 1-tap buttons,
    /// and bottom 2-column To-dos today + Ask cards.
    var phoneSkyContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            phoneHeroSkyHeader
            VStack(alignment: .leading, spacing: 14) {
                phoneNowHeroCard
                phoneTodayStripCard
                onDutyBanner
                HearthNowCard()
                    .coachAnchor("home.hero")
                phoneBottomRow
                if settings.sundayResetEnabled,
                   SundayReset.shouldOfferOnHome(now: Date(), lastCompleted: settings.sundayResetLastCompleted, calendar: .current) {
                    Button {
                        navigation.showSundayReset = true
                    } label: {
                        Label("Start Sunday reset", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.sageSecondary)
                }
                if settings.householdPerson == nil, !(familyProfile.profile?.adults ?? []).isEmpty {
                    identityCard
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var phoneHeroSkyHeader: some View {
        let snapshot = weather.snapshot
        let condition = SkyCondition.from(symbolName: snapshot?.symbolName ?? "sun.max.fill")
        let dateText = HomeUpNext.qaNow().formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(dateText)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(SkyInk.secondary(skyUsesInk, whiteOpacity: 0.82))
                Text(greeting.spoken)
                    .font(.system(size: 30, weight: .bold))
                    .tracking(-0.6)
                    .foregroundStyle(SkyInk.primary(skyUsesInk))
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
            }
            // Reserve space on the right so the crescent moon in SkyBackdrop
            // never overlaps the greeting name.
            .padding(.trailing, 72)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(greeting.spoken)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("home-greeting")

            if let snapshot {
                HStack(spacing: 6) {
                    Image(systemName: snapshot.symbolName)
                        .font(.caption.weight(.semibold))
                    Text("\(snapshot.temperature)  \(snapshot.conditionDisplay) · H \(snapshot.high) L \(snapshot.low)")
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundStyle(SkyInk.primary(skyUsesInk))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    skyUsesDuskGlass ? SkyInk.duskGlass : SkyInk.fill(skyUsesInk),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(SkyInk.stroke(skyUsesInk, whiteOpacity: 0.22), lineWidth: 0.75)
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .top) {
            SkyBackdrop(phase: skyPhase, condition: condition, compactMoonPlacement: true)
                .padding(.top, -160)
                // Extend slightly behind the green "Now" card so the card sits
                // across the sky-to-cream horizon just like home-v2-hero.png.
                .padding(.bottom, -100)
        }
    }

    private var phoneNowHeroCard: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = HomeUpNext.qaNow(context.date)
            let timedToday = todayEvents
                .filter { !$0.isAllDay }
                .sorted { $0.start < $1.start }
            let current = timedToday.first { $0.start <= now && $0.end > now }
            let upcomingToday = timedToday.filter { $0.start > now }
            let primary = current ?? upcomingToday.first
            let secondary = current != nil ? upcomingToday.first : upcomingToday.dropFirst().first

            Button {
                navigation.tab = .schedule
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    if let primary {
                        let isNow = current != nil
                        let countdownSeconds = isNow
                            ? primary.end.timeIntervalSince(now)
                            : primary.start.timeIntervalSince(now)
                        let countdownLabel = isNow
                            ? "Ends in \(phoneHeroDuration(countdownSeconds))"
                            : "in \(phoneHeroDuration(countdownSeconds))"

                        HStack {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(Color(hex: 0xF3D08A))
                                    .frame(width: 7, height: 7)
                                Text(isNow ? "Now" : "Up next")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.18), in: Capsule())

                            Spacer(minLength: 8)

                            Text(countdownLabel)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.92))
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text(primary.displayTitle)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text("\(phoneHeroTimeRange(primary)) · \(primary.calendarLabel)")
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.84))
                                .lineLimit(1)
                        }

                        if let secondary {
                            Rectangle()
                                .fill(Color.white.opacity(0.18))
                                .frame(height: 1)
                                .padding(.vertical, 2)

                            HStack(spacing: 6) {
                                Image(systemName: "clock")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.75))
                                Text("Next")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.78))
                                Text(secondary.displayTitle)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                let nextIn = phoneHeroDuration(secondary.start.timeIntervalSince(now))
                                Text("\(secondary.start.formatted(date: .omitted, time: .shortened)) · in \(nextIn)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color(hex: 0xF5E0A8))
                                    .lineLimit(1)
                            }
                        }
                    } else {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color(hex: 0xF3D08A))
                                .frame(width: 7, height: 7)
                            Text("Today")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.18), in: Capsule())

                        Text("Clear rest of today")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                        Text("No more events on the calendar")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.82))
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    LinearGradient(
                        colors: [Color(hex: 0x5B7B5C), Color(hex: 0x3D5B45)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                )
                .shadow(color: Color.black.opacity(0.14), radius: 12, y: 5)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.hero.now")
        }
    }

    private var phoneTodayStripCard: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = HomeUpNext.qaNow(context.date)
            let cal = Calendar.current
            let timedToday = todayEvents
                .filter { !$0.isAllDay }
                .sorted { $0.start < $1.start }

            Button {
                navigation.tab = .schedule
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Today")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(HubColor.ink)
                        Spacer()
                        Text(timedToday.count == 1 ? "1 event" : "\(timedToday.count) events")
                            .font(.subheadline)
                            .foregroundStyle(HubColor.muted)
                    }

                    GeometryReader { geo in
                        let w = max(geo.size.width, 1)
                        let startHour: Double = 7.0
                        let endHour: Double = 21.0
                        let span = endHour - startHour
                        let nowHour = Double(cal.component(.hour, from: now)) + Double(cal.component(.minute, from: now)) / 60.0
                        let nowFrac = min(max((nowHour - startHour) / span, 0), 1)
                        let trackY: CGFloat = 24

                        ZStack(alignment: .topLeading) {
                            Capsule()
                                .fill(HubColor.ink.opacity(colorScheme == .dark ? 0.14 : 0.08))
                                .frame(width: w, height: 6)
                                .offset(y: trackY)

                            Capsule()
                                .fill(HubColor.sage)
                                .frame(width: max(6, w * nowFrac), height: 6)
                                .offset(y: trackY)

                            ForEach(Array(timedToday.prefix(6).enumerated()), id: \.element.id) { _, event in
                                let h = Double(cal.component(.hour, from: event.start)) + Double(cal.component(.minute, from: event.start)) / 60.0
                                let frac = min(max((h - startHour) / span, 0.03), 0.97)
                                let x = w * frac
                                Text(phoneHeroShortHour(event.start, calendar: cal))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(HubColor.muted)
                                    .position(x: min(max(x, 18), w - 18), y: 8)
                                Circle()
                                    .fill(HubColor.sage)
                                    .frame(width: 11, height: 11)
                                    .overlay(Circle().strokeBorder(HubColor.card, lineWidth: 1.5))
                                    .position(x: x, y: trackY + 3)
                            }

                            // Current-time warm clay/terracotta marker
                            Circle()
                                .fill(HubColor.terracotta)
                                .frame(width: 15, height: 15)
                                .overlay(Circle().strokeBorder(HubColor.card, lineWidth: 2.5))
                                .position(x: min(max(w * nowFrac, 8), w - 8), y: trackY + 3)
                        }
                    }
                    .frame(height: 36)
                    .accessibilityHidden(true)

                    HStack {
                        Text("7 AM")
                        Spacer()
                        Text("Noon")
                        Spacer()
                        Text("5 PM")
                        Spacer()
                        Text("9 PM")
                    }
                    .font(.caption2)
                    .foregroundStyle(HubColor.muted)
                }
                .skyCard(padding: 16)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.hero.todayStrip")
        }
    }

    private var phoneBottomRow: some View {
        let urgentTodos = openTodos.filter { $0.isOverdue || isDueToday($0) }
        let previewTodos = Array((urgentTodos.isEmpty ? openTodos : urgentTodos).prefix(2))
        let leftCount = urgentTodos.isEmpty ? openTodos.count : urgentTodos.count
        let askFill = colorScheme == .dark ? HubColor.card : Color(hex: 0xF7ECD8)

        return HStack(alignment: .top, spacing: 12) {
            // Left card: To-dos today preview
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    navigation.tab = .todos
                } label: {
                    HStack(alignment: .firstTextBaseline) {
                        Text("To-dos today")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(HubColor.ink)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(leftCount == 0 ? "Done" : "\(leftCount) left")
                            .font(.caption)
                            .foregroundStyle(HubColor.muted)
                    }
                }
                .buttonStyle(.plain)

                if previewTodos.isEmpty {
                    Text("All caught up")
                        .font(.caption)
                        .foregroundStyle(HubColor.muted)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(previewTodos) { item in
                            HStack(spacing: 8) {
                                Button {
                                    Haptics.tap()
                                    Task {
                                        try? await reminders.setCompleted(true, id: item.id)
                                    }
                                } label: {
                                    Circle()
                                        .strokeBorder(HubColor.muted.opacity(0.55), lineWidth: 1.5)
                                        .frame(width: 18, height: 18)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Mark \(item.displayTitle) done")

                                Button {
                                    navigation.tab = .todos
                                } label: {
                                    Text(item.displayTitle)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(HubColor.ink)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .skyCard(padding: 14)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)

            // Right card: Ask prompt
            Button {
                navigation.showAsk = true
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                            .font(.caption.weight(.bold))
                        Text("Ask")
                            .font(.subheadline.weight(.bold))
                    }
                    .foregroundStyle(HubColor.amber.readableOnLight(scheme: colorScheme))

                    Text("What's for dinner tonight?")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HubColor.ink)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
                .background(askFill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(colorScheme == .dark ? HubColor.cardStroke : HubColor.ink.opacity(0.05), lineWidth: 0.75)
                )
            }
            .buttonStyle(.plain)
            .frame(width: 142)
            .accessibilityIdentifier("home.hero.ask")
        }
    }

    private func phoneHeroDuration(_ seconds: TimeInterval) -> String {
        let totalMinutes = max(1, Int((seconds / 60).rounded()))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours == 0 { return "\(minutes) min" }
        if minutes == 0 { return "\(hours) hr" }
        return "\(hours) hr \(minutes) min"
    }

    private func phoneHeroTimeRange(_ event: CalendarEventItem) -> String {
        let start = event.start.formatted(date: .omitted, time: .shortened)
        let end = event.end.formatted(date: .omitted, time: .shortened)
        return "\(start) – \(end)"
    }

    private func phoneHeroShortHour(_ date: Date, calendar: Calendar) -> String {
        let h24 = calendar.component(.hour, from: date)
        let m = calendar.component(.minute, from: date)
        let h12 = h24 % 12 == 0 ? 12 : h24 % 12
        return String(format: "%d:%02d", h12, m)
    }
}

// MARK: - iPad layout

extension HomeView {
    /// Full-width iPad (not a narrow Split View column, not accessibility
    /// text sizes, where a single column stays easier to read).
    var usesIPadColumns: Bool {
        iPadWide && !dynamicTypeSize.isAccessibilitySize
    }

    /// Landscape iPad: wider than tall. Measured on the Home scroll view
    /// (the visible window), not on the scrolling content. (A 13-inch iPad in portrait is
    /// 1032 pt wide, so width alone can't tell portrait from landscape.)
    var iPadSkyIsLandscape: Bool {
        iPadSkyHeight > 0 && iPadSkyWidth > iPadSkyHeight
    }

    /// iPad Home: the sky hero spans the whole screen, then the sections
    /// sit in two columns so the screen fills up instead of running as one
    /// long phone-width list. In landscape (wide) the At a Glance tiles and
    /// groceries share the left column with the day's cards on the right;
    /// in portrait At a Glance runs full width above the two columns.
    /// iPad Home dashboard: the sky hero across the top at a contained
    /// height, At a Glance as one compact row, then a grid of right-sized
    /// tiles (Up Next, Today, Groceries, Kids, Tonight, This week). Tiles
    /// never grow past ~520 pt and size to their content.
    /// Upcoming timed events today after the primary Up Next item, so the
    /// iPad Up Next card shows a compact schedule preview instead of empty space.
    struct IPadLaterEntry: Identifiable {
        let event: CalendarEventItem
        let isTomorrow: Bool
        var id: String { event.id }
    }

    /// Events after the Up Next item: the rest of today first, then
    /// tomorrow's, so the iPad Up Next card lists real plans instead of
    /// stretching into empty space beside the taller Today card.
    private var iPadLaterEntries: [IPadLaterEntry] {
        let now = HomeUpNext.qaNow()
        let cal = Calendar.current
        let primaryTitle: String? = {
            if case .event(let title, _, _) = upNextItem { return title }
            return nil
        }()
        let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now
        let sorted = weekEvents.sorted { $0.start < $1.start }
        let today = sorted.filter { event in
            !event.isAllDay && cal.isDateInToday(event.start) && event.end > now
        }
        let next = sorted.filter { event in
            cal.isDate(event.start, inSameDayAs: tomorrow)
        }
        var skippedPrimary = false
        var rest: [IPadLaterEntry] = []
        for (event, isTomorrow) in today.map({ ($0, false) }) + next.map({ ($0, true) }) {
            if !skippedPrimary, !isTomorrow, let primaryTitle,
               HomeUpNext.stripLeadingEmoji(event.displayTitle) == primaryTitle {
                skippedPrimary = true
                continue
            }
            rest.append(IPadLaterEntry(event: event, isTomorrow: isTomorrow))
            if rest.count == 6 { break }
        }
        return rest
    }

    private var iPadHasTonightPlan: Bool {
        tonightPlanAvailable
    }

    private var iPadHasKidsCard: Bool {
        !(familyProfile.profile?.kids ?? []).isEmpty || jack.summary != nil
    }

    private var iPadGrocerySummary: HomeGrocerySummary.Content? {
        guard reminders.access == .granted, reminders.hasLoaded else { return nil }
        let summary = HomeGrocerySummary.make(
            from: reminders.groceryItems.sortedForShopping(),
            previewLimit: 10
        )
        return summary.previewNames.isEmpty ? nil : summary
    }

    /// iPad Home dashboard: sky hero across the top, then a row-based Grid
    /// where every row's cards share the exact same top/bottom edges and
    /// consistent 16 pt gutters, with zero empty grid slots.
    var iPadSkyContent: some View {
        let hasUpNext = upNextItem != nil
        let hasToday = showsTodayTimeline
        let iPadGroceries = iPadGrocerySummary
        let hasKids = iPadHasKidsCard
        let hasQuickAdd = reminders.access == .granted && reminders.hasLoaded
        let hasTonight = iPadHasTonightPlan
        let hasWeek = showDeferredSections && (!weekEvents.isEmpty || !weekTasksDue.isEmpty)

        return VStack(alignment: .leading, spacing: 0) {
            iPadSkyHero
                .id("home-top")
            VStack(alignment: .leading, spacing: 20) {
                weatherStatusCard
                onDutyBanner
                if !statTiles.isEmpty {
                    iPadGlanceRow
                }

                Grid(
                    alignment: .topLeading,
                    horizontalSpacing: HubIPadMetrics.gridGutter,
                    verticalSpacing: 20
                ) {
                    // Row 2: Up Next beside Today, aligned headers & equal height.
                    if hasUpNext && hasToday {
                        GridRow {
                            iPadUpNextSection
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                            todayTimelineSection
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    } else if hasUpNext {
                        GridRow {
                            iPadUpNextSection
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                                .gridCellColumns(2)
                        }
                    } else if hasToday {
                        GridRow {
                            todayTimelineSection
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                                .gridCellColumns(2)
                        }
                    }

                    // Row 3: Groceries beside Kids card, equal height.
                    if let iPadGroceries, hasKids {
                        GridRow {
                            iPadGroceryCard(iPadGroceries)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                            HearthNowCard()
                                .coachAnchor("home.hero")
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    } else if let iPadGroceries {
                        GridRow {
                            iPadGroceryCard(iPadGroceries)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                                .gridCellColumns(2)
                        }
                    } else if hasKids {
                        GridRow {
                            HearthNowCard()
                                .coachAnchor("home.hero")
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                                .gridCellColumns(2)
                        }
                    }

                    // Row 4: Quick Add beside Tonight, aligned headers & equal height.
                    if hasQuickAdd && hasTonight {
                        GridRow {
                            quickAddCard
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                            TonightPlanCard()
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    } else if hasQuickAdd {
                        GridRow {
                            quickAddCard
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                                .gridCellColumns(2)
                        }
                    } else if hasTonight {
                        GridRow {
                            TonightPlanCard()
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                                .gridCellColumns(2)
                        }
                    }

                    if hasWeek {
                        GridRow {
                            weekOutlookCard
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                                .gridCellColumns(2)
                        }
                    }

                    if showDeferredSections {
                        GridRow {
                            MentalLoadBalanceCard()
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                            WeeklyWinsCard()
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    }
                }
                .environment(\.hubFillCardHeight, true)

                skyPredictions
                sundayDigestCard
                if settings.sundayResetEnabled,
                   SundayReset.shouldOfferOnHome(now: Date(), lastCompleted: settings.sundayResetLastCompleted, calendar: .current) {
                    Button {
                        navigation.showSundayReset = true
                    } label: {
                        Label("Start Sunday reset", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.sageSecondary)
                }
                if settings.householdPerson == nil, !(familyProfile.profile?.adults ?? []).isEmpty {
                    identityCard
                }
            }
            .padding(.horizontal, HubIPadMetrics.dashboardPadding)
            .padding(.top, 18)
            .frame(maxWidth: .infinity)
        }
    }

    /// At a Glance on iPad: 3 equal-width, equal-height tiles spanning the
    /// full dashboard width (no empty 4th slot in landscape, no mismatched
    /// heights in portrait).
    private var iPadGlanceRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            SkySectionTitle("At a Glance")
            Grid(
                alignment: .leading,
                horizontalSpacing: HubIPadMetrics.gridGutter,
                verticalSpacing: HubIPadMetrics.gridGutter
            ) {
                GridRow {
                    ForEach(statTiles) { tile in
                        SkyStatTile(tile: tile, horizontal: true) { tab in navigation.tab = tab }
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .environment(\.hubFillCardHeight, true)
        }
    }

    /// iPad Up Next section: shares the exact same outside section title as
    /// Today beside it, uses a background gradient (never a greedy ZStack),
    /// and lists the next few upcoming events so the card has zero empty void.
    @ViewBuilder
    private var iPadUpNextSection: some View {
        if let item = upNextItem {
            let (title, subtitle, kicker): (String, String, String) = {
                switch item {
                case .event(let t, let s, _): return (t, s, "Up next")
                case .task(let t, let s, let overdue): return (t, s, overdue ? "Overdue" : "Due soon")
                }
            }()
            let isAllDay: Bool = {
                if case .event(_, _, let allDay) = item { return allDay }
                return false
            }()
            let watermark: String = {
                switch item {
                case .event: return "calendar"
                case .task: return "checkmark.circle"
                }
            }()
            let following = iPadLaterEntries
            let laterToday = following.filter { !$0.isTomorrow }
            let laterTomorrow = following.filter { $0.isTomorrow }
            VStack(alignment: .leading, spacing: 10) {
                SkySectionTitle("Up Next")
                Button {
                    switch item {
                    case .event: navigation.tab = .schedule
                    case .task: navigation.tab = .todos
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: "clock")
                                    .font(.footnote.weight(.semibold))
                                Text(kicker.uppercased())
                                    .font(.footnote.weight(.semibold))
                                    .tracking(0.8)
                            }
                            .opacity(0.86)
                            Text(title)
                                .font(.system(.title2, weight: .semibold))
                                .tracking(-0.4)
                                .lineLimit(2)
                                .minimumScaleFactor(0.8)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(subtitle)
                                .font(.subheadline.weight(.medium))
                                .opacity(isAllDay ? 0.8 : 0.92)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }

                        if !laterToday.isEmpty {
                            Rectangle()
                                .fill(Color.white.opacity(0.20))
                                .frame(height: 1)
                            iPadLaterList(title: "LATER TODAY", entries: laterToday)
                        }

                        if !laterTomorrow.isEmpty {
                            if laterToday.isEmpty {
                                Rectangle()
                                    .fill(Color.white.opacity(0.20))
                                    .frame(height: 1)
                            }
                            iPadLaterList(title: "TOMORROW", entries: laterTomorrow)
                        }

                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.white)
                    .padding(20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background {
                        LinearGradient(
                            colors: [HubColor.skyDeepSage, HubColor.sageHeroStart, HubColor.sage],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: watermark)
                            .font(.system(size: 88, weight: .ultraLight))
                            .foregroundStyle(.white.opacity(isAllDay ? 0.08 : 0.13))
                            .offset(x: 10, y: 16)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .shadow(color: HubColor.skyDeepSage.opacity(0.20), radius: 14, y: 8)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func iPadLaterList(title: String, entries: [IPadLaterEntry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.caption.weight(.semibold))
                .tracking(0.8)
                .opacity(0.78)
            ForEach(entries) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(entry.event.isAllDay ? "All day" : shortTime(entry.event))
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                        .opacity(0.84)
                        .frame(width: 72, alignment: .leading)
                    Text(HomeUpNext.stripLeadingEmoji(entry.event.displayTitle))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    /// iPad Groceries card: a compact list of up to 8 items (two columns in
    /// the wide landscape card) and a footer link, so it pairs cleanly beside
    /// the Kids card without leaving an empty gap below.
    private func iPadGroceryCard(_ summary: HomeGrocerySummary.Content) -> some View {
        let names = Array(summary.previewNames.prefix(8))
        let hidden = max(0, summary.neededCount - names.count)
        let twoColumns = iPadSkyIsLandscape && names.count > 4
        let split = (names.count + 1) / 2
        return Button {
            navigation.tab = .groceries
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Groceries to get")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(HubColor.ink)
                    Spacer()
                    Text("\(summary.neededCount) items")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(HubColor.muted)
                }
                if twoColumns {
                    HStack(alignment: .top, spacing: 16) {
                        iPadGroceryList(Array(names.prefix(split)))
                        iPadGroceryList(Array(names.dropFirst(split)))
                    }
                } else {
                    iPadGroceryList(names)
                }
                if hidden > 0 {
                    Text("+\(hidden) more")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(HubColor.muted)
                }
                Spacer(minLength: 8)
                Divider()
                HStack {
                    Text("Open Groceries")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HubColor.sageHeroStart)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(HubColor.muted)
                }
            }
            .skyCard(padding: 18)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(summary.accessibilityLabel)
    }

    private func iPadGroceryList(_ names: [String]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                if index > 0 {
                    Divider().opacity(0.6)
                }
                HStack(spacing: 10) {
                    Image(systemName: GroceryGlyph.symbol(for: name))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(HubColor.sageHeroStart)
                        .frame(width: 22)
                    Text(name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(HubColor.ink)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 9)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// iPad hero: greeting and temperature on one line, chips beside them,
    /// and the hourly strip underneath, so the sky stays a band across the
    /// top instead of a tall phone hero.
    private var iPadSkyHero: some View {
        let snapshot = weather.snapshot
        let condition = SkyCondition.from(symbolName: snapshot?.symbolName ?? "sun.max.fill")
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 20) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(greeting.salutation + (greeting.firstName == nil ? "" : ","))
                        .font(.title3.weight(.medium))
                        .foregroundStyle(SkyInk.secondary(skyUsesInk, whiteOpacity: 0.9))
                    if let name = greeting.firstName {
                        Text(name)
                            .font(.system(size: 38, weight: .bold))
                            .tracking(-1)
                            .foregroundStyle(SkyInk.primary(skyUsesInk))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(greeting.spoken)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("home-greeting")

                if let snapshot {
                    Rectangle()
                        .fill(SkyInk.primary(skyUsesInk).opacity(0.25))
                        .frame(width: 1, height: 56)
                    HStack(alignment: .center, spacing: 14) {
                        Text(snapshot.temperature)
                            .font(.system(size: 60, weight: .light))
                            .tracking(-2)
                            .foregroundStyle(SkyInk.primary(skyUsesInk))
                            .lineLimit(1)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(snapshot.conditionDisplay)
                                .font(.headline)
                                .foregroundStyle(SkyInk.primary(skyUsesInk))
                            Text("H:\(snapshot.high)   L:\(snapshot.low)")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(SkyInk.secondary(skyUsesInk, whiteOpacity: 0.88))
                            Link("Weather", destination: weatherAttributionURL)
                                .font(.footnote)
                                .underline()
                                .foregroundStyle(SkyInk.secondary(skyUsesInk, whiteOpacity: 0.85))
                        }
                        .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
                Spacer(minLength: 8)
                skyChips
            }
            .padding(.top, 8)

            if !weather.hourly.isEmpty {
                SkyHourlyStrip(items: weather.hourly)
            }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .top) {
            SkyBackdrop(phase: skyPhase, condition: condition)
                .padding(.top, -160)
                .padding(.bottom, -50)
        }
    }

    private var iPadSkyLeftSections: some View {
        VStack(alignment: .leading, spacing: 22) {
            onDutyBanner
            HearthNowCard()
                .coachAnchor("home.hero")
            skyPredictions
            if reminders.access == .granted && reminders.hasLoaded {
                quickAddCard
            }
            if settings.householdPerson == nil, !(familyProfile.profile?.adults ?? []).isEmpty {
                identityCard
            }
        }
    }

    private var iPadSkyRightSections: some View {
        VStack(alignment: .leading, spacing: 22) {
            skyUpNext
            if showsTodayTimeline {
                todayTimelineSection
            }
            TonightPlanCard()
            if showDeferredSections, !weekEvents.isEmpty || !weekTasksDue.isEmpty {
                weekOutlookCard
            }
            sundayDigestCard
            if settings.sundayResetEnabled,
               SundayReset.shouldOfferOnHome(now: Date(), lastCompleted: settings.sundayResetLastCompleted, calendar: .current) {
                Button {
                    navigation.showSundayReset = true
                } label: {
                    Label("Start Sunday reset", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.sageSecondary)
            }
            if showDeferredSections {
                MentalLoadBalanceCard()
                WeeklyWinsCard()
            }
        }
    }
}

struct HomeSkyHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct HomeSkyWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

// MARK: Section chrome

/// Mockup-style section title above content.
struct SkySectionTitle<Trailing: View>: View {
    var title: String
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(alignment: .center) {
            Text(title)
                .font(.title2.weight(.bold))
                .tracking(-0.4)
                .foregroundStyle(HubColor.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing()
        }
    }
}

extension SkySectionTitle where Trailing == EmptyView {
    init(_ title: String) {
        self.title = title
        self.trailing = { EmptyView() }
    }
}

/// Soft white/charcoal card used by the Sky sections.
struct SkyCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.hubFillCardHeight) private var fillCardHeight
    var padding: CGFloat = 18
    var alignment: Alignment = .topLeading
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: fillCardHeight ? .infinity : nil, alignment: alignment)
            .background(HubColor.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(colorScheme == .dark ? HubColor.cardStroke : HubColor.ink.opacity(0.05), lineWidth: 0.75)
            )
            .shadow(color: Color(hex: 0x1E140A).opacity(colorScheme == .dark ? 0.18 : 0.05), radius: 12, y: 6)
    }
}

extension View {
    func skyCard(padding: CGFloat = 18, alignment: Alignment = .topLeading) -> some View {
        modifier(SkyCardModifier(padding: padding, alignment: alignment))
    }
}

struct SkyIconWell: View {
    var systemName: String
    var tint: Color
    var size: CGFloat = 40
    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.5, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.16), in: Circle())
            .accessibilityHidden(true)
    }
}

/// Small glyph for a grocery chip, chosen by keyword with a generic fallback.
enum GroceryGlyph {
    static func symbol(for name: String) -> String {
        let n = name.lowercased()
        let table: [([String], String)] = [
            (["milk", "yogurt", "cheese", "cream", "butter", "formula"], "waterbottle"),
            (["banana", "apple", "orange", "berr", "grape", "avocado", "fruit", "lemon", "lime", "melon", "peach", "pear"], "carrot"),
            (["chicken", "beef", "pork", "turkey", "meat", "fish", "salmon", "steak", "bacon", "sausage"], "fork.knife"),
            (["bread", "bagel", "tortilla", "bun", "muffin"], "birthday.cake"),
            (["egg"], "oval"),
            (["coffee", "tea"], "cup.and.saucer"),
            (["water", "juice", "soda", "drink", "beer", "wine"], "waterbottle"),
            (["diaper", "wipe", "paper towel", "toilet"], "shippingbox"),
            (["soap", "shampoo", "detergent", "cleaner", "trash bag"], "bubbles.and.sparkles"),
            (["rice", "pasta", "cereal", "oat", "flour", "bean", "chip", "snack", "cracker"], "basket")
        ]
        for (keys, symbol) in table where keys.contains(where: { n.contains($0) }) {
            return symbol
        }
        return "basket"
    }
}

// MARK: At a Glance

extension HomeView {
    var skyGlance: some View {
        VStack(alignment: .leading, spacing: 12) {
            SkySectionTitle("At a Glance")
            let ax = dynamicTypeSize.isAccessibilitySize
            let layout = ax
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
            layout {
                ForEach(statTiles) { tile in
                    SkyStatTile(tile: tile, horizontal: ax) { tab in navigation.tab = tab }
                }
            }
            if let grocerySummary, !grocerySummary.previewNames.isEmpty {
                skyGroceryChips(grocerySummary)
            }
        }
    }

    private func skyGroceryChips(_ summary: HomeGrocerySummary.Content) -> some View {
        Button {
            navigation.tab = .groceries
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Groceries to get")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(HubColor.ink)
                    Spacer()
                    Text("\(summary.neededCount) items")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(HubColor.muted)
                }
                FlowChips {
                    ForEach(summary.previewNames, id: \.self) { name in
                        HStack(spacing: 6) {
                            Image(systemName: GroceryGlyph.symbol(for: name))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(HubColor.sageHeroStart)
                            Text(name)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(HubColor.ink)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(HubColor.sage.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HubColor.sage.opacity(0.22), lineWidth: 0.75))
                    }
                    if summary.remainingCount > 0 {
                        Text("+\(summary.remainingCount) more")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(HubColor.muted)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(HubColor.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            .skyCard(padding: 16)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(summary.accessibilityLabel)
    }
}

struct SkyStatTile: View {
    var tile: HomeView.StatTileModel
    var horizontal: Bool
    var onSelect: (HubTab) -> Void
    @Environment(\.hubIPadWide) private var iPadWide

    private var symbol: String {
        switch tile.id {
        case "overdue": return "exclamationmark.triangle"
        case "dueToday": return "checkmark.circle"
        default: return "basket"
        }
    }

    private var tint: Color {
        switch tile.id {
        case "overdue": return HubColor.sageHeroStart
        case "dueToday": return HubColor.ochre
        default: return HubColor.dustyBlue
        }
    }

    private var valueText: some View {
        Text(tile.value)
            .font(.system(size: 38, weight: .semibold))
            .tracking(-1.2)
            .monospacedDigit()
            .foregroundStyle(HubColor.ink)
            .redacted(reason: tile.isPlaceholder ? .placeholder : [])
    }

    private var labelText: some View {
        Text(tile.label)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(HubColor.muted)
    }

    /// The tile's icon, number and label. A separate opaque view property so
    /// the frame and card modifiers apply to one concrete view type.
    @ViewBuilder
    private var tileLayout: some View {
        let layout = horizontal
            ? AnyLayout(HStackLayout(alignment: .center, spacing: 14))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
        // Group gives the if/else one concrete view type for the modifiers.
        Group {
        if horizontal && iPadWide {
            // iPad: keep icon, number and label on one line when they fit;
            // in a narrow tile (portrait, beside the sidebar) drop the
            // label under the number instead of breaking it mid-word
            // ("Gro-ceries...").
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 14) {
                    SkyIconWell(systemName: symbol, tint: tint)
                    valueText
                    Spacer(minLength: 4)
                    labelText.lineLimit(1).fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                }
                HStack(alignment: .center, spacing: 14) {
                    SkyIconWell(systemName: symbol, tint: tint)
                    VStack(alignment: .leading, spacing: 0) {
                        valueText
                        labelText.lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
            }
        } else {
            layout {
                SkyIconWell(systemName: symbol, tint: tint)
                if !horizontal { Spacer().frame(height: 10) }
                valueText
                if horizontal { Spacer(minLength: 4) }
                labelText
                    .lineLimit(2, reservesSpace: !horizontal)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, horizontal ? 0 : 4)
                if horizontal { Spacer(minLength: 0) }
            }
        }
        }
        // Equal-height tiles in the row, even when one label wraps.
        .frame(maxWidth: .infinity, maxHeight: (horizontal || iPadWide) ? nil : .infinity, alignment: .topLeading)
    }

    var body: some View {
        Button {
            onSelect(tile.destinationTab)
        } label: {
            tileLayout
                .skyCard(padding: 14, alignment: (horizontal && iPadWide) ? .leading : .topLeading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tile.accessibilityLabel ?? "\(tile.value) \(tile.label)")
    }
}

/// Simple wrapping layout for chips.
struct FlowChips: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width == .infinity ? x : width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: Predictions & Up Next

extension HomeView {
    @ViewBuilder
    var skyPredictions: some View {
        if showsFirstKidNextFeed {
            if entitlements.isUnlocked(.predictions) {
                if let nap = jack.summary?.nextNap {
                    skyPredictionRow(symbol: "moon.zzz", title: "Next nap", value: "~\(nap.rangeText)", detail: nil, locked: false, label: nap.displayText)
                } else if jack.summary == nil, let text = cache?.babyNextNapText {
                    skyPredictionRow(symbol: "moon.zzz", title: "Next nap", value: text, detail: nil, locked: false, label: text)
                }
                // Next feed lives in the hero chips and the child card ring;
                // keep the cached fallback visible when there's no summary.
                if jack.summary == nil, let text = cache?.babyNextFeedText {
                    skyPredictionRow(symbol: "waterbottle", title: "Next feed", value: text, detail: nil, locked: false, label: text)
                }
            } else {
                if jack.summary?.nextFeed != nil {
                    skyPredictionRow(symbol: "waterbottle", title: "Next feed", value: "BrightDoor Premium", detail: nil, locked: true, label: "Next feed prediction, BrightDoor Premium")
                }
                if jack.summary?.nextNap != nil {
                    skyPredictionRow(symbol: "moon.zzz", title: "Next nap", value: "BrightDoor Premium", detail: nil, locked: true, label: "Next nap prediction, BrightDoor Premium")
                }
            }
        }
    }

    private func skyPredictionRow(symbol: String, title: String, value: String, detail: String?, locked: Bool, label: String) -> some View {
        Button {
            if locked { showPredictionsPaywall = true } else { navigation.tab = .kids }
        } label: {
            HStack(spacing: 14) {
                SkyIconWell(systemName: locked ? "lock" : symbol, tint: symbol == "moon.zzz" ? HubColor.accentSleep : HubColor.accentFeed, size: 44)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HubColor.muted)
                    Text(value)
                        .font(.title2.weight(.semibold))
                        .tracking(-0.5)
                        .foregroundStyle(HubColor.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HubColor.textTertiary)
            }
            .skyCard(padding: 16)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    var skyUpNext: some View {
        if let item = upNextItem {
            let (title, subtitle, kicker): (String, String, String) = {
                switch item {
                case .event(let t, let s, _): return (t, s, "Up next")
                case .task(let t, let s, let overdue): return (t, s, overdue ? "Overdue" : "Due soon")
                }
            }()
            let isAllDay: Bool = {
                if case .event(_, _, let allDay) = item { return allDay }
                return false
            }()
            let watermark: String = {
                switch item {
                case .event: return "calendar"
                case .task: return "checkmark.circle"
                }
            }()
            Button {
                switch item {
                case .event: navigation.tab = .schedule
                case .task: navigation.tab = .todos
                }
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    LinearGradient(
                        colors: [HubColor.skyDeepSage, HubColor.sageHeroStart, HubColor.sage],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    // CP-27: watermark matches the item type (calendar for
                    // events, a checkmark for to-dos). Quieter for an
                    // all-day fallback.
                    Image(systemName: watermark)
                        .font(.system(size: 104, weight: .ultraLight))
                        .foregroundStyle(.white.opacity(isAllDay ? 0.10 : 0.15))
                        .offset(x: 10, y: 18)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "clock")
                                .font(.footnote.weight(.semibold))
                            Text(kicker.uppercased())
                                .font(.footnote.weight(.semibold))
                                .tracking(0.8)
                        }
                        .opacity(0.86)
                        // Item title at a card-heading size (not display
                        // size), at most 2 lines, shrinking a little before
                        // it truncates.
                        Text(title)
                            .font(.system(.title2, weight: .semibold))
                            .tracking(-0.4)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.trailing, 36)
                        Text(subtitle)
                            .font(.subheadline.weight(.medium))
                            .opacity(isAllDay ? 0.8 : 0.92)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: HubColor.skyDeepSage.opacity(0.22), radius: 14, y: 8)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Sky week strip day: rounded square, brand sage when selected, event and
/// task dots underneath.
struct SkyWeekDay: View {
    var day: Date
    var isToday: Bool
    var isSelected: Bool
    var eventCount: Int
    var taskCount: Int
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(day, format: .dateTime.weekday(.abbreviated))
                    .font(.footnote.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(isSelected ? .white.opacity(0.9) : HubColor.muted)
                Text(day, format: .dateTime.day())
                    .font(.title3.weight(isSelected || isToday ? .bold : .semibold))
                    .foregroundStyle(isSelected ? .white : HubColor.ink)
                HStack(spacing: 3) {
                    if eventCount > 0 {
                        Circle()
                            .fill(isSelected ? Color.white : HubColor.sageHeroStart)
                            .frame(width: 5, height: 5)
                    }
                    if taskCount > 0 {
                        Circle()
                            .fill(isSelected ? Color.white.opacity(0.7) : HubColor.ochre)
                            .frame(width: 5, height: 5)
                    }
                }
                .frame(height: 6)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 66)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected ? HubColor.sageHeroStart : (isToday ? HubColor.sage.opacity(0.16) : HubColor.ink.opacity(0.035)))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide).month().day())), \(eventCount) events, \(taskCount) tasks")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Light status bar and toolbar over the dark top of the sky; once the
/// hero has scrolled away, a cream/charcoal bar keeps the wordmark legible.
struct SkyToolbarScheme: ViewModifier {
    var active: Bool
    var scrolled: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    func body(content: Content) -> some View {
        content
            // Over the sky the bar is dark-styled (white status bar and
            // items). Once scrolled onto the canvas it follows the app's
            // appearance, so system-drawn items turn ink on cream (or
            // light on charcoal in dark mode).
            .toolbarColorScheme(active ? .dark : (scrolled ? colorScheme : nil), for: .navigationBar)
            .toolbarBackground(scrolled ? .visible : .automatic, for: .navigationBar)
            .toolbarBackground(HubColor.canvas, for: .navigationBar)
            .background(alignment: .top) {
                if scrolled {
                    HubColor.canvas
                        .frame(height: 140)
                        .ignoresSafeArea(edges: .top)
                        .allowsHitTesting(false)
                }
            }
    }
}

/// Tracks how far the Sky Home has scrolled (iOS 18+). Keeps the r18
/// `scrolled` flag and also reports the continuous offset so Home's own
/// header can crossfade between its over-sky and scrolled looks.
struct SkyScrollTracker: ViewModifier {
    @Binding var scrolled: Bool
    @Binding var offset: CGFloat
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geo in
                geo.contentOffset.y + geo.contentInsets.top
            } action: { _, value in
                offset = value
                let s = value > 140
                if s != scrolled { scrolled = s }
            }
        } else {
            content
        }
    }
}

/// r20: Home's own pinned header (logo, "BrightDoor", gear, "…"), drawn in
/// place of the system navigation bar items so its colors are ours.
/// Over the sky it is transparent with white content; once the sky has
/// scrolled away it becomes a solid cream (charcoal in dark mode) band with
/// `HubColor.ink` content, crossfading with the scroll offset.
struct SkyHomeHeader: View {
    var progress: CGFloat
    @Binding var showingSettings: Bool
    var onDutyShift: () -> Void
    var handoff: () -> Void
    /// r23: the sky behind the header is pale (morning/day, light mode), so
    /// the over-sky content is dark ink rather than white.
    var inkOverSky: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var p: CGFloat { min(max(progress, 0), 1) }

    var body: some View {
        ZStack {
            row(tint: inkOverSky ? SkyInk.dark : .white)
                .opacity(1 - p)
                .accessibilityHidden(p >= 0.5)
            row(tint: HubColor.ink)
                .opacity(p)
                .accessibilityHidden(p < 0.5)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .frame(minHeight: 44)
        .background(alignment: .bottom) {
            ZStack(alignment: .bottom) {
                HubColor.canvas
                Rectangle()
                    .fill(HubColor.ink.opacity(colorScheme == .dark ? 0.14 : 0.08))
                    .frame(height: 0.5)
            }
            .opacity(p)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: p)
    }

    private func row(tint: Color) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image("BrightDoorLogo")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 34, height: 34)
                    .clipShape(Circle())
                Text("BrightDoor")
                    .font(.title3.weight(.semibold))
                    .fontDesign(.serif)
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("BrightDoor")
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Button {
                showingSettings = true
            } label: {
                icon("gearshape", tint: tint)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("nav-settings")
            Menu {
                Button(action: onDutyShift) {
                    Label("On-duty shift", systemImage: "moon.stars.fill")
                }
                Button(action: handoff) {
                    Label("Hand off", systemImage: "arrow.left.arrow.right.circle")
                }
            } label: {
                icon("ellipsis.circle", tint: tint)
            }
            .accessibilityLabel("More")
        }
    }

    private func icon(_ name: String, tint: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 34, height: 34)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// r22: status bar text over Home. With the navigation bar hidden, SwiftUI
/// ignores `toolbarColorScheme`, and a child controller's
/// `preferredStatusBarStyle` is never consulted. So Home asks the window's
/// root controller directly: its `preferredStatusBarStyle` (and
/// `childForStatusBarStyle`) are swapped for versions that answer with
/// Home's requested style while Home is showing, and fall through to the
/// original behaviour otherwise. Other tabs are unaffected.
@MainActor
enum SkyStatusBar {
    /// nil = default behaviour; true = white (light content); false = dark content.
    static var lightContent: Bool?
    private static var installedClass: AnyClass?

    private static func rootController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        return window?.rootViewController
    }

    static func install() {
        guard let root = rootController() else { return }
        let cls: AnyClass = type(of: root)
        if installedClass === cls { return }
        installedClass = cls
        swap(cls, #selector(getter: UIViewController.preferredStatusBarStyle), #selector(UIViewController.sky_preferredStatusBarStyle))
        swap(cls, #selector(getter: UIViewController.childForStatusBarStyle), #selector(UIViewController.sky_childForStatusBarStyle))
    }

    private static func swap(_ cls: AnyClass, _ original: Selector, _ replacement: Selector) {
        guard let replacementMethod = class_getInstanceMethod(UIViewController.self, replacement) else { return }
        if let originalMethod = class_getInstanceMethod(cls, original) {
            // Remember the implementation `original` resolves to before any change
            // (the class's own or an inherited one).
            let previousIMP = method_getImplementation(originalMethod)
            let added = class_addMethod(cls, original, method_getImplementation(replacementMethod), method_getTypeEncoding(replacementMethod))
            if added {
                // `replacement` still falls through to UIViewController's version,
                // which would recurse; point it at the previous implementation.
                class_replaceMethod(cls, replacement, previousIMP, method_getTypeEncoding(originalMethod))
            } else {
                method_exchangeImplementations(originalMethod, replacementMethod)
            }
        } else {
            class_addMethod(cls, original, method_getImplementation(replacementMethod), method_getTypeEncoding(replacementMethod))
        }
    }

    static func set(lightContent value: Bool?) {
        install()
        guard lightContent != value else { return }
        lightContent = value
        rootController()?.setNeedsStatusBarAppearanceUpdate()
    }
}

extension UIViewController {
    @objc fileprivate func sky_preferredStatusBarStyle() -> UIStatusBarStyle {
        if self === view.window?.rootViewController, let light = SkyStatusBar.lightContent {
            return light ? .lightContent : .darkContent
        }
        // After the swap this calls the original implementation.
        return sky_preferredStatusBarStyle()
    }

    @objc fileprivate func sky_childForStatusBarStyle() -> UIViewController? {
        if self === view.window?.rootViewController, SkyStatusBar.lightContent != nil {
            return nil
        }
        return sky_childForStatusBarStyle()
    }
}

/// Invisible helper that keeps the status bar style in sync with Home.
struct SkyStatusBarStyle: UIViewControllerRepresentable {
    /// nil when Home is not the visible Sky Home.
    var lightContent: Bool?
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ vc: Controller, context: Context) {
        vc.lightContent = lightContent
        vc.apply()
    }
    final class Controller: UIViewController {
        var lightContent: Bool?
        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }
        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            SkyStatusBar.set(lightContent: nil)
        }
        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            apply()
        }
        func apply() {
            guard viewIfLoaded?.window != nil else { return }
            SkyStatusBar.set(lightContent: lightContent)
        }
    }
}
