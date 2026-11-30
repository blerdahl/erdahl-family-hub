import SwiftUI
import UIKit

/// The "Hand off" sheet: a friendly summary of the last N hours of care plus
/// today's open to-dos, for a parent taking over. Opened from Home and Kids.
/// Built by `HandoffBuilder`, summarized by `HandoffSummaryText`.
struct HandoffView: View {
    @Environment(JackStore.self) private var jack
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(JackHealthStore.self) private var health
    @Environment(ReminderStore.self) private var reminders
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dismiss) private var dismiss

    @State private var windowHours: Double = 6
    @State private var snapshot: HandoffSnapshot?
    @State private var summaryText = ""
    @State private var isGenerating = false
    @State private var copied = false

    private static let windowOptions: [Double] = [3, 6, 12, 24]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    windowPicker
                    summaryCard
                    if let snapshot {
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            careCard(snapshot, now: context.date)
                        }
                        medicineCard(snapshot)
                        todosCard(snapshot)
                    }
                }
                .padding(16)
                .hubReadableWidth()
            }
            .background(HubBackground())
            .navigationTitle("Hand off")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        // Restarts (cancelling the previous run) whenever the window changes,
        // so a slow summary for an old window never replaces the new one.
        .task(id: windowHours) { await refresh() }
    }

    private var windowPicker: some View {
        Picker("Window", selection: $windowHours) {
            ForEach(Self.windowOptions, id: \.self) { hours in
                Text("Last \(Int(hours))h").tag(hours)
            }
        }
        .pickerStyle(.segmented)
    }

    private var summaryCard: some View {
        HubSectionCard(icon: "arrow.left.arrow.right.circle.fill", title: "Summary", tint: HubColor.sectionHome) {
            VStack(alignment: .leading, spacing: 12) {
                if isGenerating && summaryText.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(summaryText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    Button {
                        copyText()
                    } label: {
                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                    .disabled(summaryText.isEmpty)

                    ShareLink(item: summaryText) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.bordered)
                    .disabled(summaryText.isEmpty)
                }
                .font(.subheadline.weight(.semibold))
            }
        }
    }

    private func careCard(_ snapshot: HandoffSnapshot, now: Date) -> some View {
        HubSectionCard(icon: "figure.and.child.holdinghands", title: familyProfile.kidName, tint: HubColor.jordyn) {
            VStack(alignment: .leading, spacing: 10) {
                careRow(title: "Last feed", event: snapshot.lastFeed, now: now)
                careRow(title: "Last sleep", event: snapshot.lastSleep, now: now)
                careRow(title: "Last diaper", event: snapshot.lastDiaper, now: now)
                if let nextFeed = snapshot.nextFeed {
                    Text(nextFeed.displayText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                if let nextNap = snapshot.nextNap {
                    Text(nextNap.displayText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Recomputes "ago" from `event.time` against `now` rather than using
    /// `event.ago` directly — that string was captured once when the
    /// snapshot was built and never ticks while the sheet stays open.
    private func careRow(title: String, event: HandoffEvent?, now: Date) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .frame(width: 84, alignment: .leading)
            if let event {
                VStack(alignment: .leading, spacing: 1) {
                    Text(event.title)
                        .font(.subheadline.weight(.semibold))
                    Text("\(event.timeLabel) · \(JackSummary.timeSince(from: event.time, to: now))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("None logged")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func medicineCard(_ snapshot: HandoffSnapshot) -> some View {
        if !snapshot.dosesGiven.isEmpty || !snapshot.nextDoses.isEmpty {
            HubSectionCard(icon: "pills.fill", title: "Medicine", tint: Color.red) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(snapshot.dosesGiven) { dose in
                        HStack {
                            Text(dose.name)
                                .font(.subheadline.weight(.semibold))
                            Text(dose.amount)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(dose.timeLabel)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(snapshot.nextDoses) { next in
                        Text("Next \(next.name) dose OK at \(next.timeLabel)\(next.isReady ? " (now)" : "")")
                            .font(.caption)
                            .foregroundStyle(next.isReady ? HubColor.sectionKids : .secondary)
                    }
                }
            }
        }
    }

    private func todosCard(_ snapshot: HandoffSnapshot) -> some View {
        HubSectionCard(icon: "checklist", title: "Due today", tint: HubColor.sectionTodos) {
            if snapshot.todosDueToday.isEmpty {
                Text("Nothing due today 🎉")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(snapshot.todosDueToday) { item in
                        HStack(spacing: 8) {
                            Image(systemName: item.isOverdue ? "exclamationmark.circle.fill" : "circle")
                                .font(.caption)
                                .foregroundStyle(item.isOverdue ? Color.red : .secondary)
                            Text(item.displayTitle)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }

    private func refresh() async {
        let kidID = familyProfile.selectedKid?.id
        let usesFirstKidData = familyProfile.isFirstKid(kidID)
        let feeds = usesFirstKidData ? jack.feedEvents : (kidID.map(nativeLog.feedEvents(forKidID:)) ?? [])
        let sleeps = usesFirstKidData ? jack.sleepEvents : (kidID.map(nativeLog.sleepEvents(forKidID:)) ?? [])
        let diapers = usesFirstKidData ? jack.diaperEvents : (kidID.map(nativeLog.diaperEvents(forKidID:)) ?? [])
        let activeSleepStart = kidID.flatMap { nativeLog.activeSleep(forKidID: $0)?.start }
        let next = HandoffBuilder.make(
            childName: familyProfile.kidName,
            kidID: kidID,
            windowHours: windowHours,
            feeds: feeds,
            sleeps: sleeps,
            diapers: diapers,
            birthdate: familyProfile.kidBirthday,
            activeSleepStart: activeSleepStart,
            calendar: jack.calendar,
            health: health,
            reminders: reminders
        )
        snapshot = next
        isGenerating = true
        let text = await HandoffSummaryText.generate(for: next)
        guard !Task.isCancelled else { return }
        summaryText = text
        isGenerating = false
    }

    private func copyText() {
        guard !summaryText.isEmpty else { return }
        UIPasteboard.general.string = summaryText
        copied = true
        Haptics.tap()
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if copied {
                copied = false
            }
        }
    }
}

#Preview("Hand off") {
    HandoffView()
        .hubPreview()
}
