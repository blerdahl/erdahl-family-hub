import SwiftUI

/// Always-visible quick-log row on Ask, so a feed, diaper, or sleep can be
/// logged without asking a question or opening a card first — Ben's
/// "do-everything" Ask request. Writes through the same
/// `JackNativeLogStore` save/delete path as the Kids tab
/// (`FeedLogSection`/`DiaperLogSection`/`SleepLogSection`) and Home's
/// `HearthNowCard`, so entries, widgets, and the sleep Live Activity all
/// stay in sync no matter where a log came from. There's no quick-log
/// button here for pumping: the app has no native pump data model to write
/// to yet, so one isn't invented for this bar.
struct AskQuickLogBar: View {
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(JackStore.self) private var jack
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(NursingTimerStore.self) private var nursingTimer

    @State private var showingFeedAmountSheet = false
    @State private var showingFeedSheet = false
    @State private var showingDiaperSheet = false
    @State private var showingSleepSheet = false
    @State private var pendingUndo: QuickLogUndo?

    private var kids: [FamilyKidProfile] {
        familyProfile.profile?.kids ?? []
    }

    var body: some View {
        if let kid = familyProfile.selectedKid {
            content(for: kid)
        }
    }

    private func content(for kid: FamilyKidProfile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if kids.count > 1 {
                kidSwitcher(current: kid)
            }
            HStack(spacing: 8) {
                feedButton(kid)
                diaperButton(kid)
                sleepButton(kid)
            }
            if let pendingUndo {
                QuickLogUndoBar(undo: pendingUndo, onUndo: undo)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(HubColor.card)
        .overlay(alignment: .bottom) {
            Divider()
        }
        .sheet(isPresented: $showingFeedSheet) { FeedLogEditorSheet() }
        .sheet(isPresented: $showingFeedAmountSheet) {
            QuickFeedAmountSheet(kid: kid, lastFeed: lastFeed(for: kid), preferBreastTab: nursingTimer.session != nil) { kidID, startedAt, fields in
                quickLogFeed(kidID: kidID, startedAt: startedAt, fields: fields)
            }
        }
        .sheet(isPresented: $showingDiaperSheet) { DiaperLogEditorSheet() }
        .sheet(isPresented: $showingSleepSheet) { SleepLogEditorSheet() }
        .animation(.default, value: pendingUndo != nil)
    }

    // MARK: - Kid switcher

    private func kidSwitcher(current: FamilyKidProfile) -> some View {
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

    // MARK: - Buttons

    private func feedButton(_ kid: FamilyKidProfile) -> some View {
        Button {
            showingFeedAmountSheet = true
        } label: {
            Label("Feed", systemImage: "fork.knife")
        }
        .buttonStyle(AskQuickLogButtonStyle(tint: HubColor.terracotta))
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                showingFeedSheet = true
            }
        )
        .accessibilityHint("Long press for bottle, nursing, or solids detail")
    }

    /// A `Menu` (Wet/Dirty/Both, plus a detail editor) rather than a
    /// `Button`, so it can't take `AskQuickLogButtonStyle` directly — its
    /// label draws the exact same capsule via `AskQuickLogPillLabel`, so all
    /// three pills share one width, height, font, and fill (TestFlight 8601:
    /// the old Menu + trailing chevron rendered shorter and narrower).
    private func diaperButton(_ kid: FamilyKidProfile) -> some View {
        Menu {
            Button {
                quickLogDiaper(kid, kind: .pee)
            } label: {
                Label("Wet", systemImage: "drop.fill")
            }
            Button {
                quickLogDiaper(kid, kind: .poo)
            } label: {
                Label("Dirty", systemImage: "toilet.fill")
            }
            Button {
                quickLogDiaper(kid, kind: .both)
            } label: {
                Label("Both", systemImage: "2.circle.fill")
            }
            Divider()
            Button {
                showingDiaperSheet = true
            } label: {
                Label("Log in detail…", systemImage: "square.and.pencil")
            }
        } label: {
            AskQuickLogPillLabel(tint: HubColor.sage) {
                Label("Diaper", systemImage: "drop.fill")
            }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityLabel("Log a diaper")
        .accessibilityHint("Choose wet, dirty, or both")
    }

    private func sleepButton(_ kid: FamilyKidProfile) -> some View {
        let isAsleep = nativeLog.activeSleep(forKidID: kid.id) != nil
        return Button {
            toggleSleep(kid)
        } label: {
            Label(isAsleep ? "Wake" : "Sleep", systemImage: isAsleep ? "sun.max.fill" : "moon.zzz.fill")
        }
        .buttonStyle(AskQuickLogButtonStyle(tint: isAsleep ? HubColor.ochre : HubColor.dustyBlue))
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                showingSleepSheet = true
            }
        )
        .accessibilityHint("Long press to log sleep manually")
    }

    // MARK: - Actions

    private func quickLogFeed(kidID: String, startedAt: Date, fields: NativeFeedFields) {
        let entry = NativeLogEntry.feed(kidID: kidID, start: startedAt, fields: fields)
        Haptics.tap()
        Task {
            await nativeLog.save(entry)
            jack.recomputeFromCache()
        }
        beginUndo(message: "Logged a feed") {
            await nativeLog.delete(id: entry.id)
            jack.recomputeFromCache()
        }
    }

    private func quickLogDiaper(_ kid: FamilyKidProfile, kind: JackDiaperKind) {
        let entry = NativeLogEntry.diaper(kidID: kid.id, kind: kind)
        Haptics.tap()
        Task {
            await nativeLog.save(entry)
            jack.recomputeFromCache()
        }
        beginUndo(message: "Logged a diaper") {
            await nativeLog.delete(id: entry.id)
            jack.recomputeFromCache()
        }
    }

    private func toggleSleep(_ kid: FamilyKidProfile) {
        Haptics.tap()
        if let active = nativeLog.activeSleep(forKidID: kid.id) {
            var updated = active
            updated.sleep?.end = Date()
            Task {
                await nativeLog.save(updated)
                jack.recomputeFromCache()
            }
            beginUndo(message: "Logged sleep end") {
                await nativeLog.save(active)
                jack.recomputeFromCache()
            }
        } else {
            let entry = NativeLogEntry.sleep(kidID: kid.id)
            Task {
                await nativeLog.save(entry)
            }
            beginUndo(message: "Started sleep") {
                await nativeLog.delete(id: entry.id)
            }
        }
    }

    private func beginUndo(message: String, revert: @escaping () async -> Void) {
        let undo = QuickLogUndo(message: message, revert: revert)
        pendingUndo = undo
        Task {
            try? await Task.sleep(for: .seconds(5))
            if pendingUndo?.id == undo.id {
                pendingUndo = nil
            }
        }
    }

    private func undo() {
        guard let pendingUndo else { return }
        self.pendingUndo = nil
        Task { await pendingUndo.revert() }
    }

    private func selectKid(_ id: String) {
        guard id != familyProfile.selectedKid?.id else { return }
        familyProfile.selectKid(id)
        Task { await jack.refresh() }
    }

    // MARK: - Data

    private func displayName(_ kid: FamilyKidProfile) -> String {
        kid.name.nilIfBlank ?? "Child"
    }

    /// The family's first kid's last feed is read from `jack`'s cached data
    /// (matching `HearthNowCard`'s own `QuickFeedAmountSheet` prefill);
    /// every other kid only has what's logged natively.
    private func lastFeed(for kid: FamilyKidProfile) -> JackFeedEvent? {
        let events = familyProfile.isFirstKid(kid.id)
            ? jack.feedEvents
            : nativeLog.feedEvents(forKidID: kid.id)
        return events.max(by: { $0.start < $1.start })
    }
}

/// Filled capsule button, bigger and higher-contrast than `AskPillButtonStyle`'s
/// outline chips — this bar is meant for one-handed use at 3am, so its
/// targets stay large and unambiguous rather than blending into the chips.
private struct AskQuickLogButtonStyle: ButtonStyle {
    var tint: Color

    func makeBody(configuration: Configuration) -> some View {
        AskQuickLogPillLabel(tint: tint) {
            configuration.label
        }
        .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// The one capsule look shared by every Ask quick-log pill (Feed/Sleep via
/// `AskQuickLogButtonStyle`, Diaper via its `Menu` label), so they can't
/// drift apart in size. Dark mode only deepens the fill — see
/// `SagePrimaryButtonStyle`'s doc comment for why a raw dark-mode accent
/// needs `deepened` under white text. Light mode's fill is untouched.
private struct AskQuickLogPillLabel<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    var tint: Color
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity, minHeight: 28)
            .padding(.vertical, 10)
            .background(fill, in: Capsule())
            .contentShape(Capsule())
    }

    private var fill: Color {
        colorScheme == .dark ? tint.deepened(by: 0.2, scheme: .dark) : tint
    }
}

#Preview("Ask Quick Log Bar") {
    AskQuickLogBar()
        .hubPreview()
}
