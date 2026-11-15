import SwiftUI

/// Which way a *new* breast feed is being logged: a live running timer
/// (`NursingTimerCard`) or typed-in minutes (`BreastMinutesFields`) for a
/// feed that already happened. Shared by `QuickFeedAmountSheet` and
/// `FeedLogEditorSheet` so both sheets offer the same choice. Editing an
/// already-saved entry skips this picker entirely and always shows the
/// manual fields, since there's nothing left to time — see
/// `FeedLogEditorSheet.existingEntryBreastSection`.
enum BreastEntryMode: String, Equatable, Sendable {
    case timer
    case manual
}

/// New-feed breast UI: a Timer/Enter manually segmented control, then either
/// the live `NursingTimerCard` or `BreastMinutesFields` plus a Save button.
/// Switching to manual never touches `NursingTimerStore` — a session already
/// running keeps running in the background and is still there if the user
/// switches back to Timer. Used by `QuickFeedAmountSheet`'s Breast tab;
/// `FeedLogEditorSheet` wires the same picker/fields up itself since it
/// shares a single start-time `DatePicker` and toolbar Save across all three
/// feed kinds.
struct NewBreastFeedCard: View {
    var kid: FamilyKidProfile
    @Binding var mode: BreastEntryMode
    var onLog: (_ kidID: String, _ startedAt: Date, _ fields: NativeFeedFields) -> Void
    var onCancelTimer: () -> Void

    @State private var leftMinutesText = ""
    @State private var rightMinutesText = ""
    @State private var start = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("Entry method", selection: $mode) {
                Text("Timer").tag(BreastEntryMode.timer)
                Text("Enter manually").tag(BreastEntryMode.manual)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("nursing-mode-picker")

            switch mode {
            case .timer:
                NursingTimerCard(kid: kid, onStopAndSave: onLog, onCancel: onCancelTimer)
            case .manual:
                BreastMinutesFields(leftMinutesText: $leftMinutesText, rightMinutesText: $rightMinutesText, start: $start)
                manualSaveButton
            }
        }
    }

    private var manualEntry: BreastManualEntry {
        BreastManualEntry(
            leftMinutes: BreastManualEntry.minutes(fromText: leftMinutesText),
            rightMinutes: BreastManualEntry.minutes(fromText: rightMinutesText),
            start: start
        )
    }

    private var manualSaveButton: some View {
        Button {
            guard let fields = manualEntry.fields else { return }
            onLog(kid.id, manualEntry.start, fields)
        } label: {
            Text("Log")
                .font(.headline.weight(.bold))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .tint(HubColor.sage)
        .disabled(!manualEntry.isSavable)
        .accessibilityIdentifier("nursing-manual-save")
    }
}

/// Left/Right minutes entry, plus a start-time picker — the manual
/// alternative to `NursingTimerCard`'s live clock. Also reused (with
/// `showsStart: false`) by `FeedLogEditorSheet` for both a new manually-typed
/// feed and editing an already-saved one, since that sheet already has its
/// own shared start-time `DatePicker` above the kind picker.
struct BreastMinutesFields: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Binding var leftMinutesText: String
    @Binding var rightMinutesText: String
    @Binding var start: Date
    var showsStart: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 10) {
                    minutesField(title: "Left", text: $leftMinutesText, identifier: "nursing-manual-left")
                    minutesField(title: "Right", text: $rightMinutesText, identifier: "nursing-manual-right")
                }
            } else {
                HStack(spacing: 10) {
                    minutesField(title: "Left", text: $leftMinutesText, identifier: "nursing-manual-left")
                    minutesField(title: "Right", text: $rightMinutesText, identifier: "nursing-manual-right")
                }
            }
            if showsStart {
                DatePicker("Start", selection: $start)
                    .accessibilityIdentifier("nursing-manual-start")
            }
        }
    }

    private func minutesField(title: String, text: Binding<String>, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                TextField("0", text: text)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 60)
                    .accessibilityIdentifier(identifier)
                Text("min")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Stepper("", onIncrement: { adjust(text, by: 1) }, onDecrement: { adjust(text, by: -1) })
                    .labelsHidden()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func adjust(_ text: Binding<String>, by delta: Int) {
        let current = BreastManualEntry.minutes(fromText: text.wrappedValue)
        text.wrappedValue = String(max(0, current + delta))
    }
}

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

    @State private var showsShortSessionPrompt = false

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
            if timer.bankedSeconds() < 60 {
                showsShortSessionPrompt = true
            } else {
                stopAndSave()
            }
        } label: {
            Text("Stop & Save")
                .font(.subheadline.weight(.bold))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .tint(HubColor.sage)
        .accessibilityIdentifier("nursing-timer-stop")
        .confirmationDialog("Discard this short session?", isPresented: $showsShortSessionPrompt, titleVisibility: .visible) {
            Button("Discard", role: .destructive) {
                timer.cancel()
                onCancel()
            }
            Button("Save anyway") {
                stopAndSave()
            }
        }
    }

    private func stopAndSave() {
        guard let result = timer.stopAndSave() else { return }
        var fields = NativeFeedFields(feedKind: .breast)
        fields.leftSeconds = result.leftSeconds
        fields.rightSeconds = result.rightSeconds
        onStopAndSave(result.kidID, result.startedAt, fields)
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
