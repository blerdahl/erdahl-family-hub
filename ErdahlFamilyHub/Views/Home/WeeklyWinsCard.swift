import SwiftUI

/// Settings > Notifications > Engagement's "Streaks & weekly wins" toggle:
/// a quiet, non-guilt recap of days logged and to-dos done, plus a light
/// logging-streak chip once it's actually worth calling out. Never mentions
/// a day with no activity — see `EngagementStreaks` for the pure stats.
/// Shown on Home below the existing cards, and in `WeekInReviewView`.
struct WeeklyWinsCard: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(JackStore.self) private var jack
    @Environment(HubSettings.self) private var settings
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(FamilyProfileStore.self) private var familyProfile

    private var stats: EngagementStreaksData {
        EngagementStreaks.load(reminders: reminders, jack: jack, nativeLog: nativeLog, familyProfile: familyProfile)
    }

    private func winLines(_ stats: EngagementStreaksData) -> [String] {
        [stats.daysActiveLine, stats.todosDoneLine, stats.logsLine].compactMap { $0 }
    }

    var body: some View {
        if settings.streaksEnabled {
            content(stats)
        }
    }

    @ViewBuilder
    private func content(_ stats: EngagementStreaksData) -> some View {
        if stats.hasAnyWins {
            HubSectionCard(icon: "sparkles", title: "Weekly wins", tint: HubColor.sage, titleOutside: true) {
                VStack(alignment: .leading, spacing: 10) {
                    if let streakChipText = stats.streakChipText {
                        SageSummaryChip(systemImage: "flame.fill", label: streakChipText, tint: HubColor.sage)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(winLines(stats), id: \.self) { line in
                            Text(line)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.primary)
                        }
                    }
                }
            }
        }
    }
}

#Preview("Weekly wins card") {
    WeeklyWinsCard()
        .padding()
        .hubPreview()
}
