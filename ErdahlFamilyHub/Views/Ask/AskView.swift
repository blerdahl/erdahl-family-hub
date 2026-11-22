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
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var messages: [AskMessage] = []
    @State private var draft = ""
    @State private var busy = false
    @State private var host: AskToolHost?
    @State private var showPaywall = false
    /// Cached so the body doesn't rescan every store on every streamed
    /// token — refreshed on appear, every minute, and after each reply.
    @State private var brief: AskDailyBriefInput?
    @FocusState private var focused: Bool

    private let briefTick = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                transcript
                if !AskAvailability.modelIsReady {
                    modelFallbackNotice
                }
                if !entitlements.isUnlocked(.unlimitedAsk), askUsage.remaining <= 0 {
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
            // Warm the on-device model first so its load overlaps the
            // reminders/calendar loading below instead of waiting on it.
            if #available(iOS 26, *), AskAvailability.modelIsReady {
                AskModelChat.shared.prewarm(family: askFamily)
            }
            refreshBrief()
            await reminders.prepare()
            await schedule.prepare()
            let next = AskToolHost(reminders: reminders, schedule: schedule, jack: jack, nativeLog: nativeLog, settings: settings, familyProfile: familyProfile)
            host = next
            AskToolHost.current = next
            refreshBrief()
        }
        .onReceive(briefTick) { _ in
            refreshBrief()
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
        refreshBrief()
        Task { await jack.refresh() }
    }

    /// Fills the space between the header and the composer: one compact
    /// greeting card, up to three suggestion chips, and the conversation —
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
                            if message.role == .assistant, let result = message.actionResult {
                                AskActionResultRow(
                                    result: result,
                                    isUndone: message.actionUndone,
                                    showOpenTab: true,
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
            .onChange(of: messages.count) { _, _ in
                guard let last = messages.last else { return }
                hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .onChange(of: busy) { _, isBusy in
                guard !isBusy, let last = messages.last else { return }
                proxy.scrollTo(last.id, anchor: .bottom)
            }
        }
        .hubAnimation(Motion.standard, value: messages.count, fadeWhenReduced: true)
    }

    /// One compact sage card: the assistant's greeting and nudge, plus a
    /// short second line summarizing the day across the whole family. Reads
    /// the cached `brief` so the body doesn't rescan every store on every
    /// render while a reply streams in.
    private var topSummary: some View {
        let input = brief ?? dailyBriefInput(now: Date())
        return AskAssistantIntroBubble(
            greeting: AskDailyBrief.greeting(for: input.now, calendar: input.calendar, name: input.userFirstName),
            nudge: AskDailyBrief.nudge(input),
            dayLine: AskDailyBrief.dayLine(input)
        )
    }

    private func refreshBrief() {
        brief = dailyBriefInput(now: Date())
    }

    private var askLimitFooter: some View {
        Button {
            showPaywall = true
        } label: {
            Text("You’ve used today’s free questions · Unlock unlimited")
                .foregroundStyle(HubColor.sage.readableOnLight(scheme: colorScheme))
        }
        .buttonStyle(.plain)
        .font(.footnote.weight(.semibold))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 2)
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
        draft = ""
        let userID = UUID()
        let assistantID = UUID()
        hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
            messages.append(AskMessage(id: userID, role: .user, text: text))
            messages.append(AskMessage(id: assistantID, role: .assistant, text: ""))
        }
        busy = true
        Task {
            await reply(to: text, userID: userID, assistantID: assistantID)
            refreshBrief()
            busy = false
        }
    }

    /// Three answer paths, fastest first, so only open-ended questions ever
    /// wait on the on-device model: a deterministic command (log a feed,
    /// add a reminder, what's overdue, ...), then a handful of common
    /// read-only questions `AskInstantAnswers` recognizes, then the model —
    /// given a compact facts block instead of read-only tools, so it rarely
    /// needs a tool-call round trip either.
    private func reply(to text: String, userID: UUID, assistantID: UUID) async {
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
        guard let host else {
            replace(assistantID, with: "Household data isn’t loaded.")
            attachReplyMetadata(to: assistantID, question: text)
            return
        }

        let command = AskCommandParser.parse(text, family: askFamily)
        if command != .unrecognized {
            let answer = await host.reply(to: command)
            replace(assistantID, with: answer)
            attachReplyMetadata(to: assistantID, question: text)
            return
        }

        let kidNames = familyProfile.profile?.kids.map(\.name) ?? []
        if let intent = AskInstantAnswers.intent(for: text, kidNames: kidNames) {
            let input = dailyBriefInput(now: Date())
            if let answer = instantAnswer(intent, host: host, input: input) {
                replace(assistantID, with: answer)
                attachReplyMetadata(to: assistantID, question: text)
                return
            }
        }

        if #available(iOS 26, *), AskAvailability.modelIsReady {
            // Instant command and AskInstantAnswers replies above do not
            // consume the free on-device model budget — only this path does.
            guard askUsage.recordMessage(isPremium: entitlements.isUnlocked(.unlimitedAsk)) else {
                abandonPendingExchange(userID: userID, assistantID: assistantID)
                showPaywall = true
                return
            }
            let input = dailyBriefInput(now: Date())
            let lists = host.factsLists(now: input.now)
            let facts = AskDailyBrief.modelFacts(
                input,
                todoTitles: lists.todos,
                groceryTitles: lists.groceries,
                pantryTitles: lists.pantry,
                eventLines: lists.events
            )
            await AskModelChat.shared.respond(to: text, family: askFamily, facts: facts) { partial in
                replace(assistantID, with: partial)
            }
            attachReplyMetadata(to: assistantID, question: text)
            return
        }

        let answer = await host.reply(to: command)
        replace(assistantID, with: answer)
        attachReplyMetadata(to: assistantID, question: text)
    }

    private func instantAnswer(_ intent: AskInstantIntent, host: AskToolHost, input: AskDailyBriefInput) -> String? {
        switch intent {
        case .todos:
            return host.openTasks(person: nil)
        case .groceries:
            return host.listGroceries()
        case .nextEvent, .nextFeed, .lastDiaper, .lastSleep:
            return AskInstantAnswers.answer(intent, input: input)
        }
    }

    /// Drops the just-sent exchange when a free-tier model question is
    /// blocked, so the chat isn't left with an empty assistant bubble.
    private func abandonPendingExchange(userID: UUID, assistantID: UUID) {
        messages.removeAll { $0.id == userID || $0.id == assistantID }
    }

    /// Sets the follow-up topic and picks up whatever
    /// `AskToolHost.lastActionResult` was just set to, whether the reply
    /// came from a deterministic command or an on-device tool call — both
    /// read/write through the same host.
    private func attachReplyMetadata(to id: UUID, question: String) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        let topic = AskCardTopic.detect(in: question)
        messages[index].topic = topic
        messages[index].showsHealthDisclaimer = AskHealthDisclaimer.applies(question: question, topic: topic)
        messages[index].actionResult = host?.consumeLastActionResult()
    }

    /// Reverts a mutating reply's action.
    private func performUndo(for id: UUID, result: AskActionResult) {
        guard let undo = result.undo else { return }
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].actionUndone = true
        Task {
            await undo()
            refreshBrief()
        }
    }

    /// Follow-ups keyed off whatever the latest finished answer was about;
    /// the empty-state starters once there's no answer yet to follow up on.
    private var currentSuggestions: [String] {
        guard let last = messages.last(where: { $0.role == .assistant && !$0.text.isEmpty }) else {
            let input = brief ?? dailyBriefInput(now: Date())
            return AskDailyBrief.suggestions(input, limit: 3)
        }
        return Array(AskSuggestions.followUps(after: last.topic, kidName: familyProfile.kidName).prefix(3))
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
        input.lastDiaperDate = diaperEvents(for: kid).max(by: { $0.start < $1.start })?.start
        return input
    }

    private func sleepStateSince(for kid: FamilyKidProfile, now: Date) -> Date? {
        if let active = nativeLog.activeSleep(forKidID: kid.id) {
            return active.start
        }
        return sleepEvents(for: kid).filter { $0.end <= now }.max(by: { $0.end < $1.end })?.end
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
/// ("1 to-do is overdue." / "Here's your day."), plus one short second line
/// summarizing the day across the whole family — never a paragraph.
private struct AskAssistantIntroBubble: View {
    @Environment(\.colorScheme) private var colorScheme
    var greeting: String
    var nudge: String
    var dayLine: String?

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
                if let dayLine {
                    Text(dayLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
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
