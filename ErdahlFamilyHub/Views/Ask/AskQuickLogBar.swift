import SwiftUI

/// Always-visible quick-log row on Ask, so a feed, diaper, or sleep can be
/// logged without asking a question or opening a card first — the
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
    @State private var diaperEditorLaunch: DiaperEditorLaunch?
    @State private var showingSleepSheet = false
    @State private var pendingUndo: QuickLogUndo?

    var body: some View {
        if let kid = familyProfile.selectedKid {
            content(for: kid)
        }
    }

    private func content(for kid: FamilyKidProfile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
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
        .sheet(item: $diaperEditorLaunch) { launch in
            DiaperLogEditorSheet(
                existing: launch.existing,
                initialKind: launch.initialKind,
                startDetailsExpanded: launch.startDetailsExpanded
            )
        }
        .sheet(isPresented: $showingSleepSheet) { SleepLogEditorSheet() }
        .hubAnimation(Motion.standard, value: pendingUndo != nil, fadeWhenReduced: true)
    }

    // MARK: - Buttons

    private func feedButton(_ kid: FamilyKidProfile) -> some View {
        Button {
            showingFeedAmountSheet = true
        } label: {
            Label("Feed", systemImage: "fork.knife")
        }
        .buttonStyle(AskQuickLogButtonStyle(tint: HubColor.sage))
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
                diaperEditorLaunch = DiaperEditorLaunch(startDetailsExpanded: true)
            } label: {
                Label("Log in detail…", systemImage: "square.and.pencil")
            }
        } label: {
            AskQuickLogPillLabel(tint: HubColor.plum) {
                Label("Diaper", systemImage: "drop.fill")
            }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityLabel("Log a diaper")
        .accessibilityHint("Choose wet, dirty, or both. After a quick log, use Add details on the confirmation, or choose Log in detail to add color, consistency, and more.")
    }

    private func sleepButton(_ kid: FamilyKidProfile) -> some View {
        let isAsleep = nativeLog.activeSleep(forKidID: kid.id) != nil
        return Button {
            toggleSleep(kid)
        } label: {
            Label(isAsleep ? "Wake" : "Sleep", systemImage: isAsleep ? "sun.max.fill" : "moon.zzz.fill")
        }
        .buttonStyle(AskQuickLogButtonStyle(tint: HubColor.sage))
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
        beginUndo(
            message: kind.quickLogConfirmation,
            secondaryTitle: "Add details",
            secondaryAction: {
                pendingUndo = nil
                diaperEditorLaunch = DiaperEditorLaunch(existing: entry, startDetailsExpanded: true)
            }
        ) {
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

    private func beginUndo(
        message: String,
        secondaryTitle: String? = nil,
        secondaryAction: (() -> Void)? = nil,
        revert: @escaping () async -> Void
    ) {
        let undo = QuickLogUndo(
            message: message,
            revert: revert,
            secondaryTitle: secondaryTitle,
            secondaryAction: secondaryAction
        )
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

    // MARK: - Data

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

/// Soft-tinted button, bigger and higher-contrast than `AskPillButtonStyle`'s
/// outline chips — this bar is meant for one-handed use at 3am, so its
/// targets stay large and unambiguous rather than blending into the chips —
/// without the saturated solid fill that used to clash with the rest of the
/// Sage palette.
private struct AskQuickLogButtonStyle: ButtonStyle {
    var tint: Color

    func makeBody(configuration: Configuration) -> some View {
        AskQuickLogPillLabel(tint: tint) {
            configuration.label
        }
        .scaleEffect(configuration.isPressed ? 0.96 : 1)
        .opacity(configuration.isPressed ? 0.85 : 1)
        .animation(Motion.snappy, value: configuration.isPressed)
    }
}

/// The one soft-tinted pill look shared by every Ask quick-log button
/// (Feed/Sleep via `AskQuickLogButtonStyle`, Diaper via its `Menu` label),
/// so they can't drift apart in size: a quiet tint wash rather than a
/// saturated block, the icon keeping `tint`'s color while the label itself
/// stays in `HubColor.ink` — the same "tinted icon, ink label" look
/// `SageTile` uses elsewhere in the app.
private struct AskQuickLogPillLabel<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    var tint: Color
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .labelStyle(AskQuickLogLabelStyle(tint: tint))
            .font(.subheadline.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity, minHeight: 28)
            .padding(.vertical, 10)
            .background(fill, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    private var fill: Color {
        tint.opacity(colorScheme == .dark ? 0.2 : 0.16)
    }
}

/// Tints just the icon half of a `Label`, leaving its title in ink — see
/// `AskQuickLogPillLabel`'s own doc comment for why.
private struct AskQuickLogLabelStyle: LabelStyle {
    var tint: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.foregroundStyle(tint)
            configuration.title.foregroundStyle(HubColor.ink)
        }
    }
}

#Preview("Ask Quick Log Bar") {
    AskQuickLogBar()
        .hubPreview()
}
