import SwiftUI

/// Shared Sage-styled nursing timer: Left/Right tiles to start or switch
/// sides, a big elapsed clock for the whole session, each side's running
/// total, Switch Side, Stop & Save, and Cancel — the iPhone equivalent of
/// the watch's `WatchNursingTimerView`. Embedded in `QuickFeedAmountSheet`'s
/// Breast tab and `FeedLogEditorSheet`'s Breast kind for a *new* feed.
/// `kid` is only used to start a brand-new session — a session already
/// running for a different kid is shown and controlled as-is, since only
/// one session can run at a time.
struct NursingTimerCard: View {
    @Environment(NursingTimerStore.self) private var timer
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var kid: FamilyKidProfile
    var onStopAndSave: (_ kidID: String, _ startedAt: Date, _ fields: NativeFeedFields) -> Void
    var onCancel: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 16) {
                if let session = timer.session {
                    if session.kidID != kid.id {
                        Text("Feeding \(resolvedKidName(for: session.kidID))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(HubColor.muted)
                    }
                    Text(Self.timeText(timer.elapsedSeconds(now: context.date)))
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(HubColor.amber)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .accessibilityLabel("Elapsed \(Self.accessibleTimeText(timer.elapsedSeconds(now: context.date)))")
                } else {
                    Text("Tap a side to start the timer.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                sideRow(session: timer.session, now: context.date)

                if timer.session != nil {
                    controlStack
                }
            }
        }
    }

    private func resolvedKidName(for kidID: String) -> String {
        familyProfile.profile?.kids.first(where: { $0.id == kidID })?.name.nilIfBlank ?? "child"
    }

    @ViewBuilder
    private func sideRow(session: NursingSession?, now: Date) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 10) {
                sideTile(.left, session: session, now: now)
                sideTile(.right, session: session, now: now)
            }
        } else {
            HStack(spacing: 10) {
                sideTile(.left, session: session, now: now)
                sideTile(.right, session: session, now: now)
            }
        }
    }

    private func sideTile(_ side: NursingSide, session: NursingSession?, now: Date) -> some View {
        let isActive = session?.currentSide == side
        let seconds = timer.seconds(for: side, now: now)
        return SageTile(
            systemImage: side == .left ? "arrow.left" : "arrow.right",
            title: side == .left ? "Left" : "Right",
            tint: isActive ? HubColor.amber : Color.secondary,
            action: { timer.selectSide(kidID: kid.id, side: side) }
        ) {
            Text(Self.timeText(seconds))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
        }
        .accessibilityIdentifier(side == .left ? "nursing-timer-left" : "nursing-timer-right")
        .accessibilityLabel("\(side == .left ? "Left" : "Right"), \(Self.accessibleTimeText(seconds))\(isActive ? ", active" : "")")
    }

    @ViewBuilder
    private var controlStack: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 10) {
                switchSideButton
                stopAndSaveButton
                cancelButton
            }
        } else {
            VStack(spacing: 10) {
                switchSideButton
                HStack(spacing: 10) {
                    stopAndSaveButton
                    cancelButton
                }
            }
        }
    }

    private var switchSideButton: some View {
        Button {
            timer.switchSide()
        } label: {
            Text(timer.session?.currentSide == .left ? "Switch to right" : "Switch to left")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .tint(HubColor.amber)
        .accessibilityIdentifier("nursing-timer-switch")
    }

    private var stopAndSaveButton: some View {
        Button {
            guard let result = timer.stopAndSave() else { return }
            var fields = NativeFeedFields(feedKind: .breast)
            fields.leftSeconds = result.leftSeconds
            fields.rightSeconds = result.rightSeconds
            onStopAndSave(result.kidID, result.startedAt, fields)
        } label: {
            Text("Stop & Save")
                .font(.subheadline.weight(.bold))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .tint(HubColor.sage)
        .accessibilityIdentifier("nursing-timer-stop")
    }

    private var cancelButton: some View {
        Button {
            timer.cancel()
            onCancel()
        } label: {
            Text("Cancel")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("nursing-timer-cancel")
    }

    private static func timeText(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    private static func accessibleTimeText(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return "\(total / 60) minutes \(total % 60) seconds"
    }
}

/// "Feeding in progress" chip shown on Home and Kids whenever a nursing
/// session is running — even if it belongs to a kid other than the one
/// currently displayed on that card, since the session belongs to the kid
/// it was started for (same rule as the watch). Tapping reopens the timer.
struct NursingProgressChip: View {
    @Environment(NursingTimerStore.self) private var timer
    @Environment(FamilyProfileStore.self) private var familyProfile
    var action: () -> Void

    var body: some View {
        if let session = timer.session {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Button(action: action) {
                    HStack(spacing: 8) {
                        Image(systemName: "timer")
                            .foregroundStyle(HubColor.amber)
                        Text("Feeding \(kidName(for: session.kidID)) · \(Self.timeText(timer.elapsedSeconds(now: context.date)))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HubColor.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(HubColor.muted)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(HubColor.amber.opacity(0.14), in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .accessibilityIdentifier("nursing-timer-chip")
        }
    }

    private func kidName(for kidID: String) -> String {
        familyProfile.profile?.kids.first(where: { $0.id == kidID })?.name.nilIfBlank ?? "child"
    }

    private static func timeText(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
