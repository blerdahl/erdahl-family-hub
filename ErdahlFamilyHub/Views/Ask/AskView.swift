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

/// Reports `AskView`'s whole compact content column's natural height, so
/// the sheet's detent can hug it instead of opening at a fixed `.medium`
/// half-screen with empty space below the chips when there's no
/// conversation yet. Only meaningful once `transcript`'s own greedy
/// `ScrollView` has been pinned to `AskHintHeightKey`'s measured height
/// (see `AskView.transcript`) — otherwise this would just report however
/// much space the sheet happened to propose.
private struct AskCompactHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

/// Reports the empty-state hint row's own natural height — measured inside
/// `transcript`'s `ScrollView`, which (unlike a plain `VStack`) always
/// proposes its content a decoupled, generous height regardless of the
/// `ScrollView`'s own ambient frame, so this is a reliable "how tall does
/// the hint actually want to be" independent of whatever height the sheet
/// currently happens to be. See `AskView.transcript`.
private struct AskHintHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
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
    @FocusState private var focused: Bool

    /// Measured natural height of the hint row inside `transcript`, once
    /// pinned (see `transcript`) — used to stop that `ScrollView` from
    /// greedily filling the sheet when there's no conversation yet.
    @State private var hintHeight: CGFloat = 0
    /// Measured natural height of the whole compact column (header through
    /// composer) once `transcript` is pinned to `hintHeight` — see
    /// `AskCompactHeightKey`. Only trusted while `messages.isEmpty`.
    @State private var compactHeight: CGFloat = 0
    /// Starts generous (`.medium`, the sheet's old fixed starting detent)
    /// so the very first measurement pass gets proposed plenty of room to
    /// report `compactHeight` accurately, rather than being measured while
    /// already squeezed into a too-small guess.
    @State private var activeDetent: PresentationDetent = .medium

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                AskQuickLogBar()
                transcript
                if !AskAvailability.modelIsReady {
                    modelFallbackNotice
                }
                if !busy {
                    AskChips(phrases: currentSuggestions) { phrase in
                        send(phrase)
                    }
                }
                if !entitlements.isUnlocked(.unlimitedAsk) {
                    askLimitFooter
                }
                composer
            }
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: AskCompactHeightKey.self, value: proxy.size.height)
                }
            )
            .background(HubBackground())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showPaywall) {
                PaywallView()
            }
        }
        .presentationDetents(sheetDetents, selection: $activeDetent)
        .presentationDragIndicator(.visible)
        .onPreferenceChange(AskCompactHeightKey.self) { height in
            guard height > 0 else { return }
            compactHeight = height
            if messages.isEmpty, !focused {
                activeDetent = .height(height)
            }
        }
        .onChange(of: focused) { _, isFocused in
            guard messages.isEmpty else { return }
            activeDetent = isFocused ? .large : (compactHeight > 0 ? .height(compactHeight) : .medium)
        }
        .onChange(of: messages.isEmpty) { _, isEmpty in
            guard isEmpty else {
                if activeDetent != .large { activeDetent = .medium }
                return
            }
            activeDetent = focused ? .large : (compactHeight > 0 ? .height(compactHeight) : .medium)
        }
        .task {
            await reminders.prepare()
            await schedule.prepare()
            let next = AskToolHost(reminders: reminders, schedule: schedule, jack: jack, nativeLog: nativeLog, settings: settings, familyProfile: familyProfile)
            host = next
            AskToolHost.current = next
        }
    }

    /// The empty state (`.height(compactHeight)`) only once it's been
    /// measured; `.medium`/`.large` otherwise (before the first measurement,
    /// and always once there's a conversation) — matches whatever
    /// `activeDetent` is currently set to in each case.
    private var sheetDetents: Set<PresentationDetent> {
        if messages.isEmpty, compactHeight > 0 {
            return [.height(compactHeight), .large]
        }
        return [.medium, .large]
    }

    private var emptyHint: some View {
        Text("Ask a question, or log a feed, diaper, or sleep right above.")
            .font(.body)
            .foregroundStyle(HubColor.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 10)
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

    /// Filled sage capsule with an avatar initial, the kid's name, and a
    /// down chevron — replaces the old small caption-sized gray text, which
    /// read as low-contrast secondary copy rather than a tappable control
    /// ("make the visual for selecting the kid easier to see"). Uses
    /// the same selected-chip fill `SageKidSwitcher` uses (sage, deepened
    /// in dark mode under white text) since `FamilyKidProfile` has no
    /// stored accent color of its own.
    private func kidPickerChip(for kid: FamilyKidProfile) -> some View {
        HStack(spacing: 8) {
            ZStack {
                Circle().fill(Color.white.opacity(0.92))
                Text(initial(kid))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(kidChipFill)
            }
            .frame(width: 26, height: 26)
            .accessibilityHidden(true)
            Text(displayName(kid))
                .font(.body.weight(.semibold))
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.caption.weight(.bold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(kidChipFill, in: Capsule())
        .contentShape(Capsule())
    }

    private func initial(_ kid: FamilyKidProfile) -> String {
        String(displayName(kid).prefix(1)).uppercased()
    }

    // Dark mode only — see `SageKidSwitcher`'s own doc comment for why a
    // raw dark-mode sage token needs `deepened` under white text.
    private var kidChipFill: Color {
        colorScheme == .dark ? HubColor.sage.deepened(by: 0.2, scheme: .dark) : HubColor.sage
    }

    private func displayName(_ kid: FamilyKidProfile) -> String {
        kid.name.nilIfBlank ?? "Child"
    }

    private func selectKid(_ id: String) {
        guard id != familyProfile.selectedKid?.id else { return }
        familyProfile.selectKid(id)
        Task { await jack.refresh() }
    }

    /// When there's a conversation, this is exactly the old behavior: a
    /// `ScrollView` that fills whatever space the header/quick-log bar/
    /// chips/footer/composer leave it, scrolling and auto-scrolling to the
    /// newest message. When empty, `.frame(height:)` pins it to just
    /// `emptyHint`'s own measured height instead of letting the (otherwise
    /// greedy) `ScrollView` stretch to fill the rest of the sheet — that
    /// stretch was the "big gap for no reason" flagged in feedback, since the old
    /// `.medium` sheet had nothing else to fill that space with once there
    /// was no conversation yet.
    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if messages.isEmpty {
                        emptyHint
                    }
                    ForEach(messages) { message in
                        VStack(alignment: .leading, spacing: 10) {
                            AskBubble(message: message, person: settings.householdPerson, adults: familyProfile.profile?.adults ?? [], busy: busy)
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
                    }
                }
                .padding(16)
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: AskHintHeightKey.self, value: geo.size.height)
                    }
                )
            }
            .frame(height: messages.isEmpty ? max(hintHeight, 1) : nil)
            .onPreferenceChange(AskHintHeightKey.self) { height in
                guard messages.isEmpty, height > 0 else { return }
                hintHeight = height
            }
            .onChange(of: messages) { _, next in
                guard let last = next.last else { return }
                hubWithAnimation(.easeOut(duration: 0.2), reduceMotion: reduceMotion) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }

    private var askLimitFooter: some View {
        Text("\(askUsage.remaining) of \(Entitlements.freeAskDailyLimit) free today")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 2)
    }

    private var composer: some View {
        HStack(spacing: 10) {
            TextField("Ask, or tell me what to log", text: $draft)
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
        messages.append(AskMessage(id: UUID(), role: .user, text: text))
        messages.append(AskMessage(id: assistantID, role: .assistant, text: ""))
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
            return AskSuggestions.starters(kidName: familyProfile.kidName)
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
}

private struct AskChips: View {
    var phrases: [String]
    var send: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(phrases, id: \.self) { phrase in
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
                                Capsule().strokeBorder(HubColor.sectionAsk.opacity(0.45), lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 8)
        }
        // A fixed inset on the scroll content (rather than padding inside
        // the `HStack`) keeps the fade mask below aligned to the row's own
        // edges, not to wherever the first/last chip happens to start.
        .contentMargins(.horizontal, 16, for: .scrollContent)
        // Fade only the 16pt inset on each edge so chips never look clipped
        // mid-scroll, and the first/last chip is fully opaque once you reach
        // either end (a percentage fade would keep eating into the last chip).
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .white], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 16)
                Color.white
                LinearGradient(colors: [.white, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 16)
            }
        }
    }
}

private struct AskBubble: View {
    @Environment(\.colorScheme) private var colorScheme

    var message: AskMessage
    var person: HouseholdPerson?
    var adults: [FamilyAdultProfile]
    var busy: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            if message.role == .user {
                Spacer(minLength: 48)
            }
            bubble
            if message.role == .assistant {
                Spacer(minLength: 48)
            }
        }
    }

    @ViewBuilder
    private var bubble: some View {
        if message.role == .assistant && message.text.isEmpty && busy {
            ProgressView()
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
            return person?.color(in: adults) ?? HubColor.sectionAsk
        case .assistant:
            return HubColor.card
        }
    }

    private var foreground: Color {
        switch message.role {
        case .user:
            return colorScheme == .dark ? Color.black.opacity(0.88) : Color.white
        case .assistant:
            return Color.primary
        }
    }
}

#Preview("Ask") {
    AskView()
        .hubPreview()
}
