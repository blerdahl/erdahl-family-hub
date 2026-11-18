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
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                AskQuickLogBar()
                if let kid = familyProfile.selectedKid {
                    kidSnapshot(for: kid)
                        .hubAnimation(snapshotAnimation, value: kid.id)
                }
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

    /// Fills the space between the snapshot and the composer. The empty
    /// state (icon, short hint, wrapping starter chips) lives here so the
    /// sheet stays full-height without a blank band; chips fade out once a
    /// conversation starts.
    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if messages.isEmpty {
                        emptyConversation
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
                        .transition(messageTransition)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: messages) { _, next in
                guard let last = next.last else { return }
                hubWithAnimation(messageAnimation, reduceMotion: reduceMotion) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
        .hubAnimation(messageAnimation, value: messages.count)
    }

    private var emptyConversation: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(HubColor.sectionAsk)
                    .frame(width: 44, height: 44)
                    .background(HubColor.sectionAsk.opacity(0.16), in: Circle())
                    .accessibilityHidden(true)
                Text("Ask a question, or log a feed, diaper, or sleep right above.")
                    .font(.body)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            AskChips(phrases: currentSuggestions, wraps: true) { phrase in
                send(phrase)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
        .transition(emptyTransition)
    }

    private var snapshotAnimation: Animation? {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.35, dampingFraction: 0.86)
    }

    private var messageAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.32, dampingFraction: 0.86)
    }

    private var messageTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .move(edge: .bottom).combined(with: .opacity)
    }

    private var emptyTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98))
    }

    private func kidSnapshot(for kid: FamilyKidProfile) -> some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            AskKidSnapshotCard(
                lastFeedText: lastFeedText(for: kid, now: context.date),
                lastDiaperText: lastDiaperText(for: kid, now: context.date),
                sleepText: sleepTotalText(for: kid, now: context.date),
                detailLine: snapshotDetailLine(for: kid, now: context.date)
            )
        }
    }

    private func lastFeedText(for kid: FamilyKidProfile, now: Date) -> String {
        guard let last = feedEvents(for: kid).max(by: { $0.start < $1.start }) else { return "—" }
        return JackSummary.shortTimeSince(from: last.start, to: now)
    }

    private func lastDiaperText(for kid: FamilyKidProfile, now: Date) -> String {
        guard let last = diaperEvents(for: kid).max(by: { $0.start < $1.start }) else { return "—" }
        let ago = JackSummary.shortTimeSince(from: last.start, to: now)
        if let details = last.compactDetailsText, !details.isEmpty {
            return "\(ago) · \(details)"
        }
        return ago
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

    private func snapshotDetailLine(for kid: FamilyKidProfile, now: Date) -> String? {
        var parts: [String] = []
        let feedsToday = feedEvents(for: kid).filter { Calendar.current.isDate($0.start, inSameDayAs: now) }.count
        if feedsToday == 1 { parts.append("1 feed today") }
        else if feedsToday > 1 { parts.append("\(feedsToday) feeds today") }
        if familyProfile.isFirstKid(kid.id), entitlements.isUnlocked(.predictions) {
            if let next = jack.summary?.nextFeed?.displayText {
                parts.append(next)
            }
            if let nap = jack.summary?.nextNap?.displayText {
                parts.append(nap)
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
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
        hubWithAnimation(messageAnimation, reduceMotion: reduceMotion) {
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
                        Capsule().strokeBorder(HubColor.sectionAsk.opacity(0.45), lineWidth: 1)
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

private struct AskKidSnapshotCard: View {
    var lastFeedText: String
    var lastDiaperText: String
    var sleepText: String
    var detailLine: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                snapshotStat(systemImage: "fork.knife", title: "Feed", value: lastFeedText, tint: HubColor.amber)
                snapshotStat(systemImage: "drop.fill", title: "Diaper", value: lastDiaperText, tint: HubColor.plum)
                snapshotStat(systemImage: "moon.zzz.fill", title: "Sleep", value: sleepText, tint: HubColor.sage)
            }
            if let detailLine {
                Text(detailLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .sageCard()
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Feed \(lastFeedText), Diaper \(lastDiaperText), Sleep \(sleepText)\(detailLine.map { ", \($0)" } ?? "")")
    }

    private func snapshotStat(systemImage: String, title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
            let size = subview.sizeThatFits(.unspecified)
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
