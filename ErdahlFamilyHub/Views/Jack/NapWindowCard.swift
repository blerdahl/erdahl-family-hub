import SwiftUI

/// Subtle one-line nudge on the Kids tab: when the next nap window is
/// likely to open, estimated from the median of this kid's wake windows
/// over the trailing week (see `NapWindowEstimate`). Hidden while the kid
/// is already asleep, or without enough recent sleep data for an estimate.
/// Schedules (and replaces, whenever a new sleep changes the estimate) a
/// single local notification ~10 minutes ahead — see `NapWindowNotifier`.
/// Behind `HubSettings.napWindowNudgesEnabled`.
struct NapWindowCard: View {
    @Environment(JackStore.self) private var jack
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(HubSettings.self) private var settings

    var body: some View {
        if let kidID = familyProfile.selectedKid?.id {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                content(kidID: kidID, now: context.date)
            }
        }
    }

    @ViewBuilder
    private func content(kidID: String, now: Date) -> some View {
        let windowStart = estimatedWindowStart(kidID: kidID, now: now)
        Group {
            if let windowStart {
                HStack(spacing: 8) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(HubColor.sage)
                    Text(displayText(windowStart, now: now))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .sageCard()
                .hubAnimation(Motion.standard, value: windowStart, fadeWhenReduced: true)
            }
        }
        .task(id: taskKey(kidID: kidID, windowStart: windowStart)) {
            if let windowStart {
                await NapWindowNotifier.schedule(windowStart: windowStart, kidID: kidID, body: bodyText(windowStart))
            } else {
                NapWindowNotifier.cancel(kidID: kidID)
            }
        }
    }

    private func estimatedWindowStart(kidID: String, now: Date) -> Date? {
        Self.estimatedWindowStart(kidID: kidID, now: now, settings: settings, nativeLog: nativeLog, jack: jack, familyProfile: familyProfile)
    }

    /// Shared with the Kids tab, which only adds this card's list section
    /// while there is an estimate to show (an empty section is a blank gap).
    static func estimatedWindowStart(kidID: String, now: Date, settings: HubSettings, nativeLog: JackNativeLogStore, jack: JackStore, familyProfile: FamilyProfileStore) -> Date? {
        guard settings.napWindowNudgesEnabled, nativeLog.activeSleep(forKidID: kidID) == nil else { return nil }
        let sleeps = familyProfile.isFirstKid(kidID) ? jack.sleepEvents : nativeLog.sleepEvents(forKidID: kidID)
        let windows = NapWindowEstimate.wakeWindowsMinutes(sleeps: sleeps, now: now, calendar: jack.calendar)
        let typical = NapWindowEstimate.median(windows)
        let lastWake = NapWindowEstimate.lastWake(sleeps: sleeps, now: now)
        return NapWindowEstimate.nextWindow(lastWake: lastWake, typicalWakeWindowMinutes: typical, now: now)
    }

    private func taskKey(kidID: String, windowStart: Date?) -> String {
        "\(kidID)-\(windowStart?.timeIntervalSince1970 ?? 0)"
    }

    /// Card wording: past tense once the estimated window has opened.
    private func displayText(_ windowStart: Date, now: Date) -> String {
        guard windowStart < now else { return bodyText(windowStart) }
        return "Nap window opened around \(JackSummary.timeLabel(windowStart, calendar: jack.calendar))"
    }

    private func bodyText(_ windowStart: Date) -> String {
        "Nap window opens around \(JackSummary.timeLabel(windowStart, calendar: jack.calendar))"
    }
}

#Preview("Nap Window") {
    List {
        Section {
            NapWindowCard()
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
        }
    }
    .hubPreview()
}
