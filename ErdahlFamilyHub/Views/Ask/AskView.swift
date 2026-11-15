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

    @State private var messages: [AskMessage] = []
    @State private var draft = ""
    @State private var busy = false
    @State private var host: AskToolHost?
    @State private var showPaywall = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                AskQuickLogBar()
                transcript
                if !AskAvailability.modelIsReady {
                    Text(AskAvailability.fallbackReason)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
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
            .background(HubBackground())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showPaywall) {
                PaywallView()
            }
        }
        .task {
            await reminders.prepare()
            await schedule.prepare()
            let next = AskToolHost(reminders: reminders, schedule: schedule, jack: jack, nativeLog: nativeLog, settings: settings, familyProfile: familyProfile)
            host = next
            AskToolHost.current = next
        }
    }

    /// One compact header: the "Ask" title plus — only when there's more
    /// than one kid, same rule `AskQuickLogBar` used to gate its own
    /// "Logging for <name>" row — the switcher that used to live there.
    /// Moved up here so the word "Ask" only appears once on screen (it used
    /// to also head the large nav title and the empty-state mark) and so
    /// the switcher reads as "which kid the whole sheet is about" rather
    /// than something buried under the quick-log pills.
    private var header: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize, kids.count > 1 {
                VStack(alignment: .leading, spacing: 8) {
                    askTitle
                    kidPicker
                }
            } else {
                HStack(spacing: 8) {
                    askTitle
                    Spacer(minLength: 8)
                    if kids.count > 1 {
                        kidPicker
                    }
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
                HStack(spacing: 4) {
                    Text("Logging for \(displayName(current))")
                        .font(.caption.weight(.bold))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(HubColor.muted)
            }
        }
    }

    private func displayName(_ kid: FamilyKidProfile) -> String {
        kid.name.nilIfBlank ?? "Child"
    }

    private func selectKid(_ id: String) {
        guard id != familyProfile.selectedKid?.id else { return }
        familyProfile.selectKid(id)
        Task { await jack.refresh() }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if messages.isEmpty {
                        Text("Ask a question, or log a feed, diaper, or sleep right above.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, 8)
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
                        }
                        .id(message.id)
                    }
                }
                .padding(16)
            }
            .onChange(of: messages) { _, next in
                guard let last = next.last else { return }
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }

    private var askLimitFooter: some View {
        Text("\(askUsage.remaining) of \(Entitlements.freeAskDailyLimit) free today")
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 2)
    }

    private var composer: some View {
        HStack(spacing: 10) {
            TextField("Ask, or tell me what to log", text: $draft)
                .textFieldStyle(.plain)
                .font(.subheadline)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit { send(draft) }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(HubColor.canvas, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(HubColor.muted.opacity(0.18), lineWidth: 1)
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
        if let topic = AskCardTopic.detect(in: question) {
            messages[index].topic = topic
            messages[index].card = host?.answerCard(for: topic)
        }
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
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(HubColor.sectionAsk)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(HubColor.sectionAsk.opacity(0.12), in: Capsule())
                            .overlay {
                                Capsule().strokeBorder(HubColor.sectionAsk.opacity(0.35), lineWidth: 1)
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
