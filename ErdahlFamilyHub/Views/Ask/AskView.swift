import SwiftUI

struct AskMessage: Identifiable, Equatable {
    enum Role: Equatable {
        case user
        case assistant
    }

    var id: UUID
    var role: Role
    var text: String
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

    @State private var messages: [AskMessage] = []
    @State private var draft = ""
    @State private var busy = false
    @State private var host: AskToolHost?
    @State private var showPaywall = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                transcript
                if !AskAvailability.modelIsReady {
                    Text(AskAvailability.fallbackReason)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                }
                if messages.isEmpty || !AskAvailability.modelIsReady {
                    AskChips(kidName: familyProfile.kidName) { phrase in
                        send(phrase)
                    }
                }
                if !entitlements.isUnlocked(.unlimitedAsk) {
                    askLimitFooter
                }
                composer
            }
            .background(HubBackground())
            .navigationTitle("Ask")
            .navigationBarTitleDisplayMode(.large)
            .hubSettings()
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

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if messages.isEmpty {
                        AskEmptyMark()
                    }
                    ForEach(messages) { message in
                        AskBubble(message: message, person: settings.householdPerson, adults: familyProfile.profile?.adults ?? [], busy: busy)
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
        Text("\(askUsage.remaining) of \(Entitlements.freeAskDailyLimit) free Asks left today")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 4)
    }

    private var composer: some View {
        HStack(spacing: 12) {
            TextField("Ask", text: $draft)
                .textFieldStyle(.plain)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit { send(draft) }
            Button {
                send(draft)
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
            }
            .disabled(busy || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider() }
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
            return
        }
        let command = AskCommandParser.parse(text, family: askFamily)
        let answer = await host?.reply(to: command) ?? "Household data isn’t loaded."
        replace(assistantID, with: answer)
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

private struct AskEmptyMark: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SymbolBadge(systemName: "bubble.left.and.bubble.right.fill", tint: HubColor.sectionAsk, size: 44)
            Text("Ask")
                .font(.title2.weight(.bold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 8)
    }
}

private struct AskChips: View {
    var kidName: String
    var send: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(AskCommandParser.suggestions(kidName: kidName), id: \.self) { phrase in
                    Button {
                        send(phrase)
                    } label: {
                        Text(phrase)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color(.tertiarySystemFill), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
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
