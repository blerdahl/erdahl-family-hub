import SwiftUI

struct AskMessage: Identifiable, Equatable {
    enum Role: Equatable {
        case user
        case assistant
    }

    var id: UUID
    var role: Role
    var text: String
    /// What the question that produced this reply was about, used to pick
    /// the next round of follow-up chips. Set once the reply finishes.
    var topic: AskCardTopic? = nil
    /// The rich visual answer to show under this reply's text, if the
    /// topic had data to show. Nil for plain-text answers.
    var card: AskAnswerCard? = nil
    /// Set when this reply actually did something (logged a feed, added a
    /// reminder, ...) rather than just answering a question — see
    /// `AskToolHost.lastActionResult`.
    var actionResult: AskActionResult? = nil
    /// True once this message's action has been undone, so its "Undo"
    /// button is replaced by a quiet "Undone" label instead of staying
    /// tappable a second time.
    var actionUndone = false
    /// True when the question this reply answers was health-adjacent —
    /// see `AskHealthDisclaimer`. Shows a short "not medical advice" line
    /// under the reply.
    var showsHealthDisclaimer = false
}

struct AskView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(JackStore.self) private var jack
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(HubSettings.self) private var settings
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(AskUsageTracker.self) private var askUsage
    @Environment(HubNavigation.self) private var navigation
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var messages: [AskMessage] = []
    @State private var draft = ""
    @State private var busy = false
    @State private var host: AskToolHost?
    @State private var showPaywall = false
    /// Whether the selected kid's detailed "Today" card is expanded under
    /// the "Your day" tiles — collapsed by default so the screen stays
    /// scannable; remembered across launches.
    @AppStorage("askShowsKidDetails") private var showsKidDetails = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                AskQuickLogBar()
                transcript
                if !AskAvailability.modelIsReady {
                    modelFallbackNotice
                }
                if !entitlements.isUnlocked(.unlimitedAsk) {
                    askLimitFooter
                }
                composer
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(HubBackground())
            .hubSheetContent()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showPaywall) {
                PaywallView()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground {
            HubBackground()
        }
        .task {
            await reminders.prepare()
            await schedule.prepare()
            let next = AskToolHost(reminders: reminders, schedule: schedule, jack: jack, nativeLog: nativeLog, settings: settings, familyProfile: familyProfile)
            host = next
            AskToolHost.current = next
        }
    }

    private var healthDisclaimerRow: some View {
        Text(AskHealthDisclaimer.text)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
    }

    private var modelFallbackNotice: some View {
        Text(AskAvailability.fallbackReason)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 8)
    }

    /// One compact header: the "Ask" title plus the kid-selection chip —
    /// shown for every kid count (not just when there's more than one), so
    /// it always reads as "which kid this sheet is about", not just as a
    /// switcher that appears once a household has more than one child.
    /// Moved up here so the word "Ask" only appears once on screen (it used
    /// to also head the large nav title and the empty-state mark).
    private var header: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    askTitle
                    kidPicker
                }
            } else {
                HStack(spacing: 8) {
                    askTitle
                    Spacer(minLength: 8)
                    kidPicker
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var askTitle: some View {
        Text("Ask")
            .font(.title3.weight(.bold))
            .fontDesign(.serif)
            .foregroundStyle(HubColor.ink)
    }

    private var kids: [FamilyKidProfile] {
        familyProfile.profile?.kids ?? []
    }

    @ViewBuilder
    private var kidPicker: some View {
        if let current = familyProfile.selectedKid {
            Menu {
                ForEach(kids) { kid in
                    Button {
                        selectKid(kid.id)
                    } label: {
                        if kid.id == current.id {
                            Label(displayName(kid), systemImage: "checkmark")
                        } else {
                            Text(displayName(kid))
                        }
                    }
                }
            } label: {
                kidPickerChip(for: current)
            }
            .accessibilityLabel("Logging for \(displayName(current))")
        }
    }

    /// A soft sage-tinted capsule with an avatar initial, the kid's name,
    /// and a down chevron — kept quiet (a wash, not a solid fill) so it
    /// reads as part of the same gentle palette as every other chip on this
    /// screen instead of standing out as a saturated block.
    private func kidPickerChip(for kid: FamilyKidProfile) -> some View {
        HStack(spacing: 8) {
            ZStack {
                Circle().fill(HubColor.sage.opacity(colorScheme == .dark ? 0.32 : 0.22))
                Text(initial(kid))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HubColor.sage.readableOnLight(scheme: colorScheme))
            }
            .frame(width: 26, height: 26)
            .accessibilityHidden(true)
            Text(displayName(kid))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HubColor.ink)
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.caption2.weight(.bold))
                .foregroundStyle(HubColor.muted)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(HubColor.sage.opacity(colorScheme == .dark ? 0.22 : 0.14), in: Capsule())
        .contentShape(Capsule())
    }

    private func initial(_ kid: FamilyKidProfile) -> String {
        String(displayName(kid).prefix(1)).uppercased()
    }

    private func displayName(_ kid: FamilyKidProfile) -> String {
        kid.name.nilIfBlank ?? "Child"
    }

    private func selectKid(_ id: String) {
        guard id != familyProfile.selectedKid?.id else { return }
        familyProfile.selectKid(id)
        Task { await jack.refresh() }
    }

    /// Fills the space between the quick-log bar and the composer: a short
    /// assistant greeting with a real daily brief, a "Today" card with
    /// actual feed/sleep/diaper data, a compact household row, and either
    /// the starter chips (empty state) or the conversation itself —
    /// everything scrolls together so there's never a big empty gap.
    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    topSummary
                    if messages.isEmpty {
                        AskChips(phrases: currentSuggestions, wraps: true) { send($0) }
                            .transition(Motion.expand(reduceMotion))
                    }
                    ForEach(messages) { message in
                        VStack(alignment: .leading, spacing: 10) {
                            AskBubble(message: message, busy: busy)
                            if message.role == .assistant, let card = message.card {
                                AskAnswerCardView(card: card)
                                AskQuickActionsView(card: card) { dismiss() }
                            }
                            if message.role == .assistant, let result = message.actionResult {
                                AskActionResultRow(
                                    result: result,
                                    isUndone: message.actionUndone,
                                    showOpenTab: message.card == nil,
                                    dismissAsk: { dismiss() },
                                    onUndo: { performUndo(for: message.id, result: result) }
                                )
                            }
                            if message.role == .assistant, message.showsHealthDisclaimer, !message.text.isEmpty {
                                healthDisclaimerRow
                            }
                        }
                        .id(message.id)
                        .transition(Motion.listItem(reduceMotion))
                    }
                    if !messages.isEmpty, !busy {
                        AskChips(phrases: currentSuggestions, wraps: true) { send($0) }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: messages) { _, next in
                guard let last = next.last else { return }
                hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
        .hubAnimation(Motion.standard, value: messages.count, fadeWhenReduced: true)
    }

    /// A one-line assistant headline, the family-wide "Your day" tiles
    /// (schedule, to-dos, the selected kid, groceries), and the kid's
    /// detailed "Today" card behind a disclosure — one `TimelineView` tick
    /// drives every "ago"/"since" string so they stay in sync.
    private var topSummary: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let input = dailyBriefInput(now: context.date)
            VStack(alignment: .leading, spacing: 12) {
                AskAssistantIntroBubble(
                    greeting: AskDailyBrief.greeting(for: input.now, calendar: input.calendar, name: input.userFirstName),
                    nudge: AskDailyBrief.nudge(input)
                )
                AskDayGrid(tiles: AskDayTiles.make(input)) { openTile($0) }
                if let kid = familyProfile.selectedKid {
                    kidDetailsToggle(for: kid)
                    if showsKidDetails {
                        AskKidTodayCard(data: kidTodayData(for: kid, now: context.date))
                            .hubAnimation(Motion.gentle, value: kid.id, fadeWhenReduced: true)
                            .transition(Motion.expand(reduceMotion))
                    }
                }
            }
        }
    }

    private func kidDetailsToggle(for kid: FamilyKidProfile) -> some View {
        Button {
            hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
                showsKidDetails.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Text(showsKidDetails ? "Hide \(displayName(kid))’s day" : "More about \(displayName(kid))’s day")
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .rotationEffect(.degrees(showsKidDetails ? 180 : 0))
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(HubColor.sage.readableOnLight(scheme: colorScheme))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
    }

    /// Each "Your day" tile opens its tab, the same way an answer card's
    /// "Open <tab>" button does: switch `HubNavigation` and dismiss Ask.
    private func openTile(_ kind: AskDayTile.Kind) {
        switch kind {
        case .schedule: navigation.tab = .schedule
        case .todos: navigation.tab = .todos
        case .kid: navigation.tab = .kids
        case .groceries: navigation.tab = .groceries
        }
        dismiss()
    }

    private var askLimitFooter: some View {
        Group {
            if askUsage.remaining > 0 {
                Text(remainingQuestionsText(askUsage.remaining))
                    .foregroundStyle(.secondary)
            } else {
                Button {
                    showPaywall = true
                } label: {
                    Text("You’ve used today’s free questions · Unlock unlimited")
                        .foregroundStyle(HubColor.sage.readableOnLight(scheme: colorScheme))
                }
                .buttonStyle(.plain)
            }
        }
        .font(.footnote.weight(.semibold))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 2)
    }

    private func remainingQuestionsText(_ remaining: Int) -> String {
        remaining == 1 ? "1 free question left today" : "\(remaining) free questions left today"
    }

    private var composer: some View {
        HStack(spacing: 10) {
            TextField("Ask me anything or tell me what to log", text: $draft)
                .textFieldStyle(.plain)
                .font(.body)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit { send(draft) }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(HubColor.canvas, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(HubColor.muted.opacity(0.28), lineWidth: 1)
                }
            Button {
                send(draft)
            } label: {
                Image(systemName: "arrow.up")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(canSend ? HubColor.sectionAsk : HubColor.muted.opacity(0.4), in: Circle())
            }
            .disabled(!canSend)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(HubColor.card)
        .overlay(alignment: .top) { Divider() }
    }

    private var canSend: Bool {
        !busy && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        guard askUsage.recordMessage(isPremium: entitlements.isUnlocked(.unlimitedAsk)) else {
            showPaywall = true
            return
        }
        draft = ""
        let assistantID = UUID()
        hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
            messages.append(AskMessage(id: UUID(), role: .user, text: text))
            messages.append(AskMessage(id: assistantID, role: .assistant, text: ""))
        }
        busy = true
        Task {
            await reply(to: text, assistantID: assistantID)
            busy = false
        }
    }

    private func reply(to text: String, assistantID: UUID) async {
        if !reminders.hasLoaded {
            await reminders.prepare()
        }
        if !schedule.hasLoaded {
            await schedule.prepare()
        }
        if host == nil {
            let next = AskToolHost(reminders: reminders, schedule: schedule, jack: jack, nativeLog: nativeLog, settings: settings, familyProfile: familyProfile)
            host = next
            AskToolHost.current = next
        } else {
            AskToolHost.current = host
        }
        if #available(iOS 26, *), AskAvailability.modelIsReady {
            await AskModelChat.shared.respond(to: text, family: askFamily) { partial in
                replace(assistantID, with: partial)
            }
            attachCardIfNeeded(to: assistantID, question: text)
            return
        }
        let command = AskCommandParser.parse(text, family: askFamily)
        let answer = await host?.reply(to: command) ?? "Household data isn’t loaded."
        replace(assistantID, with: answer)
        attachCardIfNeeded(to: assistantID, question: text)
    }

    /// Attaches a rich card to this reply when the question was about feeds,
    /// sleep, diapers, groceries, to-dos, or schedule and there's data to
    /// show — same topic detection either answering path lands on, so a
    /// full-chat and a fallback-parser answer about the same thing look the
    /// same here. Also picks up whatever `AskToolHost.lastActionResult` was
    /// just set to, whether the reply came from a deterministic command or
    /// an on-device tool call — both read/write through the same host.
    private func attachCardIfNeeded(to id: UUID, question: String) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        let topic = AskCardTopic.detect(in: question)
        if let topic {
            messages[index].topic = topic
            messages[index].card = host?.answerCard(for: topic)
        }
        messages[index].showsHealthDisclaimer = AskHealthDisclaimer.applies(question: question, topic: topic)
        messages[index].actionResult = host?.consumeLastActionResult()
    }

    /// Reverts a mutating reply's action and, when it had one, rebuilds its
    /// card from the (now-reverted) live data, so a feed/diaper/sleep/
    /// grocery count shown right above doesn't stay stale after Undo.
    private func performUndo(for id: UUID, result: AskActionResult) {
        guard let undo = result.undo else { return }
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].actionUndone = true
        Task {
            await undo()
            guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
            if let topic = messages[index].topic {
                messages[index].card = host?.answerCard(for: topic)
            }
        }
    }

    /// Follow-ups keyed off whatever the latest finished answer was about;
    /// the empty-state starters once there's no answer yet to follow up on.
    private var currentSuggestions: [String] {
        guard let last = messages.last(where: { $0.role == .assistant && !$0.text.isEmpty }) else {
            return AskDailyBrief.suggestions(dailyBriefInput(now: Date()))
        }
        return AskSuggestions.followUps(after: last.topic, kidName: familyProfile.kidName)
    }

    private var askFamily: AskFamilyContext {
        AskFamilyContext(
            adults: familyProfile.profile?.adults ?? [],
            kidNames: familyProfile.profile?.kids.map(\.name) ?? []
        )
    }

    private func replace(_ id: UUID, with text: String) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].text = text
    }

    // MARK: - Assistant greeting + brief data

    /// The household person's first name, when one's been set in Settings —
    /// used only for the greeting ("Good afternoon, Jordyn!"); nil falls
    /// back to no name rather than a hardcoded one.
    private var greetingFirstName: String? {
        guard let person = settings.householdPerson else { return nil }
        let adults = familyProfile.profile?.adults ?? []
        let full = person.name(in: adults)
        guard full != "Someone" else { return nil }
        return full.split(separator: " ").first.map(String.init)
    }

    private func dailyBriefInput(now: Date) -> AskDailyBriefInput {
        let calendar = Calendar.current
        let remainingEvents = remainingEventsToday
        let next = remainingEvents.first
        var input = AskDailyBriefInput(
            now: now,
            calendar: calendar,
            userFirstName: greetingFirstName,
            todosDueToday: todosDueTodayCount,
            todosOverdue: todosOverdueCount,
            topTodoTitles: pressingTodoTitles,
            nextEventTitle: next?.displayTitle,
            nextEventDate: next?.start,
            eventsRemainingToday: remainingEvents.count,
            groceryCount: openGroceryCount
        )
        guard let kid = familyProfile.selectedKid else { return input }
        let feeds = feedEvents(for: kid)
        let tallyFeeds = feeds.filter(\.countsTowardFeedTally)
        let diapersToday = diaperEvents(for: kid).filter { calendar.isDate($0.start, inSameDayAs: now) && $0.kind != .dry }
        input.kidName = displayName(kid)
        input.lastFeedDate = feeds.max(by: { $0.start < $1.start })?.start
        input.typicalFeedInterval = AskFeedStats.typicalInterval(feedDates: tallyFeeds.map(\.start), now: now, calendar: calendar)
        input.feedsToday = tallyFeeds.filter { calendar.isDate($0.start, inSameDayAs: now) }.count
        input.isAsleep = nativeLog.activeSleep(forKidID: kid.id) != nil
        input.sleepSince = sleepStateSince(for: kid, now: now)
        input.diapersToday = diapersToday.count
        return input
    }

    private func kidTodayData(for kid: FamilyKidProfile, now: Date) -> AskKidTodayData {
        let calendar = Calendar.current
        let feeds = feedEvents(for: kid)
        let dashboard = dashboardData(for: kid, now: now, calendar: calendar)
        let feedsToday = feeds.filter { $0.countsTowardFeedTally && calendar.isDate($0.start, inSameDayAs: now) }.count

        var milkText: String?
        if let today = dashboard?.days.last, today.milk > 0, let unit = dashboard?.milkUnit {
            milkText = VolumeText.string(today.milk, unit: unit, maximumFractionDigits: 1)
        }
        let nursingSeconds = feeds
            .filter { $0.kind == .breast && calendar.isDate($0.start, inSameDayAs: now) }
            .reduce(0.0) { $0 + ($1.leftSeconds ?? 0) + ($1.rightSeconds ?? 0) }
        let nursingMinutesText = nursingSeconds >= 60 ? "\(Int((nursingSeconds / 60).rounded())) min nursing" : nil

        let diapersToday = diaperEvents(for: kid).filter { calendar.isDate($0.start, inSameDayAs: now) }
        let wet = diapersToday.filter { $0.kind == .pee || $0.kind == .both }.count
        let dirty = diapersToday.filter { $0.kind == .poo || $0.kind == .both }.count
        let diaperDetail = lastDiaperDetail(for: kid, now: now)

        let showsPredictions = familyProfile.isFirstKid(kid.id) && entitlements.isUnlocked(.predictions)
        var nextEstimateText: String?
        if showsPredictions {
            let feedText = jack.summary?.nextFeed?.displayText
            let napText = jack.summary?.nextNap?.displayText
            nextEstimateText = [feedText, napText].compactMap { $0 }.nilIfEmpty?.joined(separator: " · ")
        }

        return AskKidTodayData(
            kidName: displayName(kid),
            feedsToday: feedsToday,
            typicalFeedCount: AskFeedStats.typicalDailyCount(dayCounts: dashboard?.days.map(\.feedCount) ?? []),
            typicalIntervalText: AskFeedStats.typicalInterval(
                feedDates: feeds.filter(\.countsTowardFeedTally).map(\.start),
                now: now,
                calendar: calendar
            ).map(JackDashboardData.intervalText),
            milkText: milkText,
            nursingMinutesText: nursingMinutesText,
            sparkline: dashboard?.days.map { Double($0.feedCount) } ?? [],
            sleepTotalText: sleepTotalText(for: kid, now: now),
            longestStretchText: longestSleepStretchText(for: kid, now: now),
            isAsleep: nativeLog.activeSleep(forKidID: kid.id) != nil,
            sleepStateText: sleepStateText(for: kid, now: now),
            wetDiapersToday: wet,
            dirtyDiapersToday: dirty,
            lastDiaperText: diaperDetail?.text,
            lastDiaperColor: diaperDetail?.color,
            nextEstimateText: nextEstimateText
        )
    }

    private func sleepStateSince(for kid: FamilyKidProfile, now: Date) -> Date? {
        if let active = nativeLog.activeSleep(forKidID: kid.id) {
            return active.start
        }
        return sleepEvents(for: kid).filter { $0.end <= now }.max(by: { $0.end < $1.end })?.end
    }

    private func sleepStateText(for kid: FamilyKidProfile, now: Date) -> String? {
        if let active = nativeLog.activeSleep(forKidID: kid.id) {
            return "Asleep since \(JackSummary.timeLabel(active.start, calendar: Calendar.current))"
        }
        guard let lastEnd = sleepEvents(for: kid).filter({ $0.end <= now }).max(by: { $0.end < $1.end })?.end else { return nil }
        return "Awake since \(JackSummary.timeLabel(lastEnd, calendar: Calendar.current))"
    }

    private func longestSleepStretchText(for kid: FamilyKidProfile, now: Date) -> String? {
        let calendar = Calendar.current
        var longest: TimeInterval = 0
        for sleep in sleepEvents(for: kid) where calendar.isDate(sleep.start, inSameDayAs: now) {
            let end = sleep.end > sleep.start ? sleep.end : now
            longest = max(longest, end.timeIntervalSince(sleep.start))
        }
        if let active = nativeLog.activeSleep(forKidID: kid.id), calendar.isDate(active.start, inSameDayAs: now) {
            longest = max(longest, now.timeIntervalSince(active.start))
        }
        guard longest >= 60 else { return nil }
        return JackDashboardData.intervalText(longest)
    }

    private func sleepTotalText(for kid: FamilyKidProfile, now: Date) -> String {
        var seconds = 0.0
        let calendar = Calendar.current
        for sleep in sleepEvents(for: kid) where calendar.isDate(sleep.start, inSameDayAs: now) {
            let end = sleep.end > sleep.start ? sleep.end : now
            seconds += max(0, end.timeIntervalSince(sleep.start))
        }
        if let active = nativeLog.activeSleep(forKidID: kid.id), calendar.isDate(active.start, inSameDayAs: now) {
            seconds += max(0, now.timeIntervalSince(active.start))
        }
        guard seconds > 0 else { return "—" }
        let minutes = Int(seconds / 60)
        let hours = minutes / 60
        let remain = minutes % 60
        if hours == 0 && remain == 0 { return "<1m" }
        if hours == 0 { return "\(remain)m" }
        return "\(hours)h \(remain)m"
    }

    private func lastDiaperDetail(for kid: FamilyKidProfile, now: Date) -> (text: String, color: Color?)? {
        guard let last = diaperEvents(for: kid).max(by: { $0.start < $1.start }) else { return nil }
        let ago = JackSummary.shortTimeSince(from: last.start, to: now)
        let text = last.compactDetailsText.map { "\(ago) · \($0)" } ?? ago
        return (text, last.stoolColor?.swatchColor)
    }

    private func dashboardData(for kid: FamilyKidProfile, now: Date, calendar: Calendar) -> JackDashboardData? {
        if familyProfile.isFirstKid(kid.id) {
            return jack.dashboard
        }
        return JackDashboardData.make(
            feeds: nativeLog.feedEvents(forKidID: kid.id),
            diapers: nativeLog.diaperEvents(forKidID: kid.id),
            sleeps: nativeLog.sleepEvents(forKidID: kid.id),
            preferredUnits: nil,
            now: now,
            calendar: calendar,
            locale: calendar.locale ?? .current
        )
    }

    private func feedEvents(for kid: FamilyKidProfile) -> [JackFeedEvent] {
        familyProfile.isFirstKid(kid.id) ? jack.feedEvents : nativeLog.feedEvents(forKidID: kid.id)
    }

    private func diaperEvents(for kid: FamilyKidProfile) -> [JackDiaperEvent] {
        familyProfile.isFirstKid(kid.id) ? jack.diaperEvents : nativeLog.diaperEvents(forKidID: kid.id)
    }

    private func sleepEvents(for kid: FamilyKidProfile) -> [JackSleepEvent] {
        familyProfile.isFirstKid(kid.id) ? jack.sleepEvents : nativeLog.sleepEvents(forKidID: kid.id)
    }

    // MARK: - Household data

    private var openTodos: [ReminderItem] {
        reminders.todos.filter { !$0.isCompleted }
    }

    private var todosOverdueCount: Int {
        openTodos.filter(\.isOverdue).count
    }

    private var todosDueTodayCount: Int {
        let calendar = Calendar.current
        let now = Date()
        return openTodos.filter { todo in
            guard !todo.isOverdue, let due = todo.dueDate else { return false }
            return calendar.isDate(due, inSameDayAs: now)
        }.count
    }

    private var openGroceryCount: Int {
        reminders.groceryItems.filter { !$0.isCompleted }.count
    }

    /// Timed events today that haven't ended yet, soonest first.
    private var remainingEventsToday: [CalendarEventItem] {
        guard schedule.access == .granted else { return [] }
        let now = Date()
        return schedule.eventsForAsk(on: now).filter { !$0.isAllDay && $0.end > now }
    }

    /// Up to three open to-do titles: overdue first (oldest due first),
    /// then the ones due today (earliest first).
    private var pressingTodoTitles: [String] {
        let calendar = Calendar.current
        let now = Date()
        let overdue = openTodos
            .filter(\.isOverdue)
            .sorted { ($0.dueDate ?? .distantPast) < ($1.dueDate ?? .distantPast) }
        let today = openTodos
            .filter { todo in
                guard !todo.isOverdue, let due = todo.dueDate else { return false }
                return calendar.isDate(due, inSameDayAs: now)
            }
            .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
        return (overdue + today).prefix(3).map(\.title)
    }
}

private extension Array {
    var nilIfEmpty: [Element]? { isEmpty ? nil : self }
}

private struct AskChips: View {
    var phrases: [String]
    var wraps = false
    var send: (String) -> Void

    var body: some View {
        let chips = ForEach(phrases, id: \.self) { phrase in
            Button {
                send(phrase)
            } label: {
                Text(phrase)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HubColor.sectionAsk)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(HubColor.sectionAsk.opacity(0.16), in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(HubColor.sectionAsk.opacity(0.3), lineWidth: 1)
                    }
            }
            .buttonStyle(.plain)
        }
        if wraps {
            AskWrappingHStack(spacing: 8, runSpacing: 8) {
                chips
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { chips }
                    .padding(.vertical, 8)
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
        }
    }
}

/// The assistant's chat-bubble headline: the greeting plus one short nudge
/// ("1 to-do is overdue." / "Here's your day.") — never a paragraph; the
/// "Your day" tiles below carry the detail.
private struct AskAssistantIntroBubble: View {
    @Environment(\.colorScheme) private var colorScheme
    var greeting: String
    var nudge: String

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            assistantAvatar
            VStack(alignment: .leading, spacing: 2) {
                Text(greeting)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(HubColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(nudge)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .sageCard()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var assistantAvatar: some View {
        if colorScheme == .dark {
            SageMoonMark(size: 34)
        } else {
            SageSunMark(size: 34)
        }
    }
}

/// "Your day": glanceable tiles for the schedule, to-dos, the selected kid
/// and groceries — two columns normally (a lone last tile spans both), one
/// column at accessibility text sizes so nothing gets squeezed. Each tile
/// opens its tab.
private struct AskDayGrid: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var tiles: [AskDayTile]
    var onSelect: (AskDayTile.Kind) -> Void

    private var rowStarts: [Int] {
        Array(stride(from: 0, to: tiles.count, by: 2))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your day")
                .font(.headline)
                .fontDesign(.serif)
                .foregroundStyle(HubColor.ink)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 10) {
                        ForEach(tiles) { tile in
                            tileButton(tile)
                        }
                    }
                } else {
                    Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                        ForEach(rowStarts, id: \.self) { start in
                            let row = Array(tiles[start..<min(start + 2, tiles.count)])
                            GridRow {
                                ForEach(row) { tile in
                                    tileButton(tile)
                                        .gridCellColumns(row.count == 1 ? 2 : 1)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func tileButton(_ tile: AskDayTile) -> some View {
        Button {
            onSelect(tile.kind)
        } label: {
            AskDayTileView(tile: tile)
        }
        .buttonStyle(.plain)
        .accessibilityHint(hint(for: tile.kind))
    }

    private func hint(for kind: AskDayTile.Kind) -> String {
        switch kind {
        case .schedule: return "Opens Schedule"
        case .todos: return "Opens To-Dos"
        case .kid: return "Opens the Kids tab"
        case .groceries: return "Opens Groceries"
        }
    }
}

private struct AskDayTileView: View {
    @Environment(\.colorScheme) private var colorScheme
    var tile: AskDayTile

    private var tint: Color {
        switch tile.tone {
        case .attention:
            return HubColor.amber
        case .calm:
            return HubColor.sage
        case .neutral:
            switch tile.kind {
            case .schedule: return HubColor.sectionSchedule
            case .todos: return HubColor.sectionTodos
            case .kid: return HubColor.sectionKids
            case .groceries: return HubColor.sectionGroceries
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: tile.systemImage)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(tint.readableOnLight(scheme: colorScheme))
                    .frame(width: 26, height: 26)
                    .background(
                        tint.opacity(colorScheme == .dark ? 0.28 : 0.18),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .accessibilityHidden(true)
                Text(tile.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(HubColor.textTertiary)
                    .accessibilityHidden(true)
            }
            Text(tile.primary)
                .font(.headline.weight(.bold))
                .foregroundStyle(tile.tone == .attention ? tint.readableOnLight(scheme: colorScheme) : HubColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.numericText())
            Text(tile.secondary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sageCard()
        .contentShape(RoundedRectangle(cornerRadius: SageMetrics.cardRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Plain presentation data for `AskKidTodayCard`, built on the main actor
/// from `JackStore`/`JackNativeLogStore` by `AskView`.
private struct AskKidTodayData {
    var kidName: String
    var feedsToday: Int
    var typicalFeedCount: Int?
    /// "3 hr" etc., only when `AskFeedStats.typicalInterval` had enough
    /// clean data.
    var typicalIntervalText: String?
    var milkText: String?
    var nursingMinutesText: String?
    var sparkline: [Double]
    var sleepTotalText: String
    var longestStretchText: String?
    var isAsleep: Bool
    var sleepStateText: String?
    var wetDiapersToday: Int
    var dirtyDiapersToday: Int
    var lastDiaperText: String?
    var lastDiaperColor: Color?
    var nextEstimateText: String?
}

/// Real feed/sleep/diaper data for the selected kid, in the app's soft
/// Sage card style — replaces the old thin "1h ago" / "<1m" snapshot row.
private struct AskKidTodayCard: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var data: AskKidTodayData

    /// Three columns normally; stacked at accessibility text sizes so the
    /// numbers and captions never get squeezed or clipped.
    private var statsLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
    }

    var body: some View {
        HubSectionCard(icon: "chart.bar.fill", title: "Today for \(data.kidName)", tint: HubColor.sage) {
            VStack(alignment: .leading, spacing: 12) {
                statsLayout {
                    feedBlock
                    sleepBlock
                    diaperBlock
                }
                if data.sparkline.contains(where: { $0 > 0 }) {
                    VStack(alignment: .leading, spacing: 4) {
                        AskFeedSparkline(values: data.sparkline, tint: HubColor.amber)
                        Text("Feeds, last 7 days")
                            .font(.caption2)
                            .foregroundStyle(HubColor.textTertiary)
                    }
                }
                if let next = data.nextEstimateText {
                    Text(next)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HubColor.sage.readableOnLight(scheme: colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var feedBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Feeds", systemImage: "fork.knife")
                .font(.caption.weight(.semibold))
                .foregroundStyle(HubColor.sage.readableOnLight(scheme: colorScheme))
                .lineLimit(1)
            Text("\(data.feedsToday)")
                .font(.title3.weight(.bold))
                .foregroundStyle(HubColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let typical = data.typicalFeedCount {
                Text("usually \(typical)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if let interval = data.typicalIntervalText {
                Text("about every \(interval)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let milk = data.milkText {
                Text(milk)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else if let nursing = data.nursingMinutesText {
                Text(nursing)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var sleepBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Sleep", systemImage: data.isAsleep ? "moon.zzz.fill" : "sun.max.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(HubColor.sage.readableOnLight(scheme: colorScheme))
                .lineLimit(1)
            Text(data.sleepTotalText)
                .font(.title3.weight(.bold))
                .foregroundStyle(HubColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let longest = data.longestStretchText {
                Text("longest \(longest)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if let state = data.sleepStateText {
                Text(state)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var diaperBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Diapers", systemImage: "drop.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(HubColor.plum.readableOnLight(scheme: colorScheme))
                .lineLimit(1)
            Text("\(data.wetDiapersToday) wet · \(data.dirtyDiapersToday) dirty")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(HubColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let lastDiaperText = data.lastDiaperText {
                HStack(alignment: .top, spacing: 5) {
                    if let color = data.lastDiaperColor {
                        Circle().fill(color).frame(width: 7, height: 7).padding(.top, 3)
                    }
                    Text(lastDiaperText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A tiny 7-bar sparkline (oldest to newest, left to right) for the Today
/// card's feed count — plain `Capsule`s sized by simple `CGFloat` math, no
/// `Charts` dependency needed for something this small.
private struct AskFeedSparkline: View {
    var values: [Double]
    var tint: Color

    private var maxValue: Double { max(values.max() ?? 1, 1) }

    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                Capsule()
                    .fill(tint.opacity(0.55))
                    .frame(width: 6, height: barHeight(for: value))
            }
        }
        .frame(height: 22, alignment: .bottom)
        .accessibilityHidden(true)
    }

    private func barHeight(for value: Double) -> CGFloat {
        let ratio = CGFloat(value / maxValue)
        return max(3, ratio * 22)
    }
}

/// Wrapping chip row so starter suggestions aren't clipped in the full-height empty state.
private struct AskWrappingHStack: Layout {
    var spacing: CGFloat = 8
    var runSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal: proposal, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(proposal: ProposedViewSize(width: bounds.width, height: bounds.height), subviews: subviews)
        for (subview, frame) in zip(subviews, result.frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        let maxWidth = proposal.width ?? .infinity
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for subview in subviews {
            // Propose the row width (not `.unspecified`) so a chip longer
            // than one line wraps its text instead of running off the edge.
            let size = subview.sizeThatFits(ProposedViewSize(width: maxWidth.isFinite ? maxWidth : nil, height: nil))
            if x > 0, maxWidth.isFinite, x + size.width > maxWidth {
                x = 0
                y += rowHeight + runSpacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
            usedWidth = max(usedWidth, x - spacing)
        }
        return (CGSize(width: maxWidth.isFinite ? maxWidth : usedWidth, height: y + rowHeight), frames)
    }
}

/// Three animated dots while the assistant is composing a reply — replaces
/// the plain `ProgressView`. Static (no animation) under Reduce Motion,
/// driven by a `TimelineView` tick rather than `@State` so there's nothing
/// to invalidate across view updates.
private struct AskTypingIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if reduceMotion {
                dots(activeIndex: nil)
            } else {
                TimelineView(.periodic(from: .now, by: 0.35)) { context in
                    let tick = Int(context.date.timeIntervalSinceReferenceDate / 0.35)
                    dots(activeIndex: ((tick % 3) + 3) % 3)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Thinking")
    }

    private func dots(activeIndex: Int?) -> some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(HubColor.muted)
                    .frame(width: 6, height: 6)
                    .opacity(activeIndex == index ? 1 : 0.35)
            }
        }
    }
}

private struct AskBubble: View {
    @Environment(\.colorScheme) private var colorScheme

    var message: AskMessage
    var busy: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.role == .assistant {
                assistantAvatar
            } else {
                Spacer(minLength: 48)
            }
            bubble
            if message.role == .assistant {
                Spacer(minLength: 48)
            }
        }
    }

    @ViewBuilder
    private var assistantAvatar: some View {
        if colorScheme == .dark {
            SageMoonMark(size: 26)
        } else {
            SageSunMark(size: 26)
        }
    }

    @ViewBuilder
    private var bubble: some View {
        if message.role == .assistant && message.text.isEmpty && busy {
            AskTypingIndicator()
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(HubColor.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else {
            Text(message.text)
                .font(.body.weight(.medium))
                .foregroundStyle(foreground)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private var background: Color {
        switch message.role {
        case .user:
            return colorScheme == .dark ? HubColor.sage.deepened(by: 0.2, scheme: .dark) : HubColor.sage
        case .assistant:
            return HubColor.card
        }
    }

    private var foreground: Color {
        switch message.role {
        case .user:
            return .white
        case .assistant:
            return Color.primary
        }
    }
}

#Preview("Ask") {
    AskView()
        .hubPreview()
}
