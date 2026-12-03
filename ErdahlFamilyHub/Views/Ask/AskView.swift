import SwiftUI
import UIKit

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

/// Where the spoken conversation is right now.
private enum VoiceMode: Equatable {
    case idle
    case listening
    case thinking
    case speaking
}

struct AskView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(JackStore.self) private var jack
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(JackGrowthStore.self) private var growth
    @Environment(JackMemoryStore.self) private var memories
    @Environment(HubSettings.self) private var settings
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(AskUsageTracker.self) private var askUsage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(HubNavigation.self) private var navigation

    @State private var messages: [AskMessage] = []
    @State private var draft = ""
    @State private var busy = false
    @State private var host: AskToolHost?
    @State private var showPaywall = false
    /// Cached so the body doesn't rescan every store on every streamed
    /// token — refreshed on appear, every minute, and after each reply.
    @State private var brief: AskDailyBriefInput?
    @State private var detent: PresentationDetent = .medium
    /// Voice mode: a spoken conversation (listen, answer aloud, listen
    /// again) running through the same pipeline as typed messages.
    @State private var voiceMode: VoiceMode = .idle
    @State private var voiceNotice: VoiceReadiness?
    @State private var voiceTask: Task<Void, Never>?
    @State private var voiceRunID: UUID?
    @State private var listener = VoiceListener()
    @State private var speaker = VoiceSpeaker()
    #if DEBUG
    @State private var voiceProbe = VoiceTestProbe.shared
    #endif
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
                if let notice = voiceNotice, let message = notice.message {
                    voiceNoticeRow(message: message, offersSettings: notice.offersSettings)
                }
                #if DEBUG
                voiceTestProbeChrome
                #endif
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
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationBackground {
            HubBackground()
        }
        .onChange(of: focused) { _, isFocused in
            guard isFocused else { return }
            hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
                detent = .large
            }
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
            let next = makeHost()
            host = next
            AskToolHost.current = next
            refreshBrief()
            // Opened from Home's mic button: start listening right away.
            if navigation.requestAskListening {
                navigation.requestAskListening = false
                startVoiceMode()
            } else {
                #if DEBUG
                if VoiceTestProbe.shared.autoStart {
                    startVoiceMode()
                }
                #endif
            }
        }
        .onDisappear { endVoiceMode() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { endVoiceMode() }
        }
        .onChange(of: listener.transcript) { _, text in
            if voiceMode == .listening { draft = text }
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

    /// One compact header: just the "Ask" title. There is no child picker —
    /// Ask reads every child's data and works out which child a question or
    /// a log request is about from the name in it (or asks).
    private var header: some View {
        HStack(spacing: 8) {
            askTitle
            Spacer(minLength: 8)
            // On iPad the sheet is a centered card where swiping down is far
            // less discoverable (and a keyboard or pointer user has no
            // gesture at all), so give it a Close button like other iPad sheets.
            if horizontalSizeClass == .regular || UIDevice.current.userInterfaceIdiom == .pad {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(HubColor.muted)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("ask-close")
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

    private func makeHost() -> AskToolHost {
        AskToolHost(
            reminders: reminders,
            schedule: schedule,
            jack: jack,
            nativeLog: nativeLog,
            settings: settings,
            familyProfile: familyProfile,
            growth: growth,
            memories: memories
        )
    }

    private var kids: [FamilyKidProfile] {
        familyProfile.profile?.kids ?? []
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
                .disabled(voiceMode != .idle)
                .submitLabel(.send)
                .onSubmit { send(draft) }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(HubColor.canvas, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(HubColor.muted.opacity(0.28), lineWidth: 1)
                }
            micButton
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
        // Typing (or a chip) takes over from a spoken conversation.
        if voiceMode != .idle { endVoiceMode() }
        draft = ""
        Task { _ = await submit(text) }
    }

    /// Sends one user message through the whole Ask pipeline and returns the
    /// assistant's final text — nil when the free-question limit blocked it.
    /// Typed and spoken messages both come through here.
    private func submit(_ text: String) async -> String? {
        let userID = UUID()
        let assistantID = UUID()
        hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
            messages.append(AskMessage(id: userID, role: .user, text: text))
            messages.append(AskMessage(id: assistantID, role: .assistant, text: ""))
        }
        busy = true
        await reply(to: text, userID: userID, assistantID: assistantID)
        refreshBrief()
        busy = false
        return messages.first(where: { $0.id == assistantID })?.text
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
            let next = makeHost()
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

        host.currentQuestion = text

        // "Sam" after "Which kid is this for?" finishes the log request.
        if let finished = await host.completePendingAction(with: text) {
            replace(assistantID, with: finished)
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
            if let answer = instantAnswer(intent, host: host, input: input, question: text) {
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
                eventLines: lists.events,
                kids: host.kidFacts(now: input.now)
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

    private func instantAnswer(_ intent: AskInstantIntent, host: AskToolHost, input: AskDailyBriefInput, question: String) -> String? {
        switch intent {
        case .todos:
            return host.openTasks(person: nil)
        case .groceries:
            return host.listGroceries()
        case .nextEvent:
            return AskInstantAnswers.answer(intent, input: input)
        case .nextFeed, .lastDiaper, .lastSleep:
            // The child named in the question, or every child.
            return AskMultiKidAnswers.answer(
                intent,
                kids: host.kidFacts(for: question, now: input.now),
                now: input.now,
                calendar: input.calendar
            ) ?? AskInstantAnswers.answer(intent, input: input)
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
        return Array(AskSuggestions.followUps(after: last.topic, kidName: familyProfile.kidName, kidCount: kids.count).prefix(3))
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

    // MARK: - Voice

    private var voiceActive: Bool { voiceMode != .idle }

    private var micSymbol: String {
        switch voiceMode {
        case .idle: return "mic.fill"
        case .listening: return "waveform"
        case .thinking: return "ellipsis"
        case .speaking: return "speaker.wave.2.fill"
        }
    }

    private var micLabel: String {
        switch voiceMode {
        case .idle: return "Talk to Ask"
        case .speaking: return "Stop speaking and listen"
        case .listening, .thinking: return "Stop voice conversation"
        }
    }

    private var micStateText: String {
        switch voiceMode {
        case .idle: return ""
        case .listening: return "Listening"
        case .thinking: return "Thinking"
        case .speaking: return "Speaking"
        }
    }

    private var micButton: some View {
        Button {
            toggleVoice()
        } label: {
            Image(systemName: micSymbol)
                .font(.headline.weight(.bold))
                .foregroundStyle(voiceActive ? Color.white : HubColor.sectionAsk)
                .symbolEffect(.pulse, isActive: voiceMode == .listening && !reduceMotion)
                .frame(width: 34, height: 34)
                .background(
                    voiceActive
                        ? HubColor.sectionAsk
                        : HubColor.sectionAsk.opacity(colorScheme == .dark ? 0.28 : 0.16),
                    in: Circle()
                )
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(micLabel)
        .accessibilityValue(micStateText)
        .accessibilityHint("Starts listening. Say done to stop.")
        .accessibilityIdentifier("ask-mic")
    }


    #if DEBUG
    /// Hidden, DEBUG-only hook so a UI test can read what voice would have
    /// spoken without using the real speaker or a physical mic.
    @ViewBuilder
    private var voiceTestProbeChrome: some View {
        if voiceProbe.isEnabled {
            Text(voiceProbe.lastSpoken)
                .frame(width: 1, height: 1)
                .opacity(0)
                .accessibilityIdentifier("voice-spoken-last")
                .accessibilityLabel(voiceProbe.lastSpoken)
                .accessibilityValue(voiceProbe.lastSpoken)
                .accessibilityHidden(voiceProbe.lastSpoken.isEmpty)
                .allowsHitTesting(false)
        }
    }
    #endif

    private func voiceNoticeRow(message: String, offersSettings: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(message)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("voice-notice")
            if offersSettings {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(HubColor.sage.readableOnLight(scheme: colorScheme))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
    }

    /// Tap: start; tap while it talks: interrupt and listen; tap while it
    /// listens or thinks: end the conversation.
    private func toggleVoice() {
        switch voiceMode {
        case .idle:
            startVoiceMode()
        case .speaking:
            Haptics.tap()
            speaker.stop()
        case .listening, .thinking:
            endVoiceMode()
        }
    }

    private func startVoiceMode() {
        guard voiceMode == .idle, voiceTask == nil, !busy else { return }
        let id = UUID()
        voiceRunID = id
        voiceNotice = nil
        focused = false
        draft = ""
        Haptics.start()
        voiceMode = .listening
        voiceTask = Task { @MainActor in
            await runVoiceLoop(id: id)
            finishVoiceRun(id: id)
        }
    }

    /// Ends the spoken conversation right away (second tap, typing, leaving
    /// Ask, backgrounding). The loop's own cleanup is a no-op afterwards.
    private func endVoiceMode() {
        guard voiceRunID != nil else { return }
        let wasActive = voiceMode != .idle
        let task = voiceTask
        voiceRunID = nil
        voiceTask = nil
        task?.cancel()
        listener.cancel()
        speaker.stop()
        VoiceAudioSession.deactivate()
        voiceMode = .idle
        draft = ""
        if wasActive { Haptics.stop() }
    }

    private func finishVoiceRun(id: UUID) {
        guard voiceRunID == id else { return }
        voiceRunID = nil
        voiceTask = nil
        listener.cancel()
        speaker.stop()
        VoiceAudioSession.deactivate()
        voiceMode = .idle
        draft = ""
        Haptics.stop()
    }

    private func voiceIsCurrent(_ id: UUID) -> Bool {
        !Task.isCancelled && voiceRunID == id
    }

    /// listen -> Ask -> speak -> listen, until the person ends it.
    private func runVoiceLoop(id: UUID) async {
        let names = familyProfile.profile?.kids.map(\.name) ?? []
        let contextual = names + ["diaper", "bottle", "nap", "grocery", "groceries"]
        var announced = false
        while voiceIsCurrent(id) {
            voiceMode = .listening
            if !announced {
                announced = true
                AccessibilityNotification.Announcement("Listening").post()
            }
            let result = await listener.listen(contextualStrings: contextual)
            guard voiceIsCurrent(id) else { return }
            draft = ""
            switch result {
            case .unavailable(let state):
                voiceNotice = state
                return
            case .noSpeech, .cancelled:
                return
            case .heard(let heard):
                voiceMode = .thinking
                let step = await VoiceConversationLoop.handleHeard(
                    heard,
                    submit: { text in
                        voiceMode = .thinking
                        let answer = await submit(text)
                        guard voiceIsCurrent(id) else { return .cancelled }
                        if let answer { return .reply(answer) }
                        return .blocked
                    },
                    undo: { performVoiceUndo() },
                    open: { openLatestTab() },
                    speak: { text in
                        guard voiceIsCurrent(id) else { return }
                        voiceMode = .speaking
                        await speaker.speak(text)
                    }
                )
                guard voiceIsCurrent(id) else { return }
                switch step {
                case .continue:
                    break
                case .finished:
                    return
                }
            }
        }
    }

    /// Voice for the Undo button: the latest reply that did something.
    private func performVoiceUndo() -> Bool {
        guard let message = messages.last(where: { $0.role == .assistant && $0.actionResult?.undo != nil && !$0.actionUndone }),
              let result = message.actionResult else { return false }
        performUndo(for: message.id, result: result)
        return true
    }

    /// Voice for the Open button on the latest reply that has one.
    private func openLatestTab() -> Bool {
        guard let tab = messages.last(where: { $0.role == .assistant && $0.actionResult?.openTab != nil })?.actionResult?.openTab else {
            return false
        }
        navigation.tab = tab
        dismiss()
        return true
    }

    // MARK: - Assistant greeting + brief data

    /// The household person's first name, when one's been set in Settings —
    /// used only for the greeting ("Good afternoon, Sam!"); nil falls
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
        input.kidCount = kids.count
        // The greeting card's kid line only makes sense with one child; with
        // several, per-child state lives in `AskToolHost.kidFacts`.
        guard kids.count == 1, let kid = kids.first else { return input }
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

    private func displayName(_ kid: FamilyKidProfile) -> String {
        kid.name.nilIfBlank ?? "Child"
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
