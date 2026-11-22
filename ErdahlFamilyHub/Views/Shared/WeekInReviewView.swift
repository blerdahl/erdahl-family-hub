import SwiftUI

/// Sunday evening recap: who finished what around the house, a child's feeding
/// and sleep trend, and what's coming up next week. Opened by tapping the
/// weekly summary notification; recomputed live rather than replaying the
/// notification's own numbers, so it always matches what's in the app now.
struct WeekInReviewView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(JackStore.self) private var jack
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dismiss) private var dismiss

    @State private var summary: WeeklySummaryData?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let summary {
                    content(summary)
                } else {
                    LoadingState(title: "Adding up the week")
                }
            }
            .hubCanvas()
            .navigationTitle("Sunday digest")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                if let summary {
                    ToolbarItem(placement: .confirmationAction) {
                        ShareLink(item: WeeklySummaryShareText.make(summary, childName: familyProfile.firstKidName)) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("Share weekly summary")
                    }
                }
            }
        }
        .task {
            await reminders.prepare()
            await schedule.prepare()
            summary = await WeeklySummary.load(
                reminders: reminders,
                schedule: schedule,
                jack: jack,
                adults: familyProfile.profile?.adults ?? []
            )
        }
    }

    private func content(_ summary: WeeklySummaryData) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(summary.weekRangeText)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            choresCard(summary)

            if summary.groceriesCompletedCount > 0 {
                groceriesCard(summary)
            }

            if summary.hasJackData {
                jackCard(summary)
            }

            WeeklyWinsCard()

            nextWeekCard(summary)
        }
        .padding(16)
        .hubReadableWidth()
    }

    private func choresCard(_ summary: WeeklySummaryData) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("To-dos and chores")
                .font(.headline)
            HStack(spacing: 12) {
                ForEach(summary.completedByAdult) { row in
                    personTile(person: HouseholdPerson(adultID: row.id), count: row.count)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubCard()
    }

    private func groceriesCard(_ summary: WeeklySummaryData) -> some View {
        HStack(spacing: 12) {
            SymbolBadge(systemName: "cart.fill", tint: HubColor.sectionGroceries, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(summary.groceriesCompletedCount)")
                    .font(.title3.weight(.bold))
                Text(summary.groceriesCompletedCount == 1 ? "grocery item checked off" : "grocery items checked off")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubCard()
    }

    private func personTile(person: HouseholdPerson, count: Int) -> some View {
        HStack(spacing: 10) {
            PersonMark(person: person, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(count)")
                    .font(.title3.weight(.bold))
                Text("done")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func jackCard(_ summary: WeeklySummaryData) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // `jack` only ever tracks the family's first kid, so this is
            // always that kid's data (see `FamilyProfileStore.firstKidName`)
            // regardless of which kid the Kids tab currently has selected.
            Text("\(familyProfile.firstKidName) this week")
                .font(.headline)
            if let feedingText = summary.feedingAverageText {
                trendRow(
                    symbol: "waterbottle.fill",
                    tint: Color("HubHoney"),
                    value: feedingText,
                    trendText: summary.feedingTrendText,
                    direction: summary.feedingTrendDirection
                )
            }
            if let feedCountText = summary.feedCountText {
                statLine(symbol: "fork.knife", tint: Color("HubHoney"), text: feedCountText)
            }
            if let sleepText = summary.sleepTotalText {
                trendRow(
                    symbol: "moon.zzz.fill",
                    tint: HubColor.dustyBlue,
                    value: sleepText,
                    trendText: summary.sleepTrendText,
                    direction: summary.sleepTrendDirection
                )
            }
            if let sleepAverageText = summary.sleepAverageText {
                statLine(symbol: "moon.zzz.fill", tint: HubColor.dustyBlue, text: sleepAverageText)
            }
            if let diaperCountText = summary.diaperCountText {
                statLine(symbol: "drop.fill", tint: HubColor.plum, text: diaperCountText)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubCard()
    }

    private func trendRow(
        symbol: String,
        tint: Color,
        value: String,
        trendText: String?,
        direction: JackTrendDirection?
    ) -> some View {
        HStack(spacing: 12) {
            SymbolBadge(systemName: symbol, tint: tint, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.body.weight(.semibold))
                if let trendText {
                    HStack(spacing: 4) {
                        if let direction {
                            Image(systemName: direction.symbolName)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        Text(trendText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func statLine(symbol: String, tint: Color, text: String) -> some View {
        HStack(spacing: 12) {
            SymbolBadge(systemName: symbol, tint: tint, size: 32)
            Text(text)
                .font(.body.weight(.semibold))
        }
    }

    @ViewBuilder
    private func nextWeekCard(_ summary: WeeklySummaryData) -> some View {
        if summary.upcomingEvents.isEmpty {
            HStack(spacing: 12) {
                SymbolBadge(systemName: "calendar", tint: HubColor.sectionSchedule, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(summary.dueNextWeekCount)")
                        .font(.title3.weight(.bold))
                    Text("due next week")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hubCard()
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("Next week")
                    .font(.headline)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(summary.upcomingEvents) { event in
                        HStack(spacing: 10) {
                            Text(event.dayLabel)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 84, alignment: .leading)
                            Text(event.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                        }
                    }
                }
                if summary.dueNextWeekCount > 0 {
                    Divider()
                    Text(summary.dueNextWeekCount == 1 ? "1 due next week" : "\(summary.dueNextWeekCount) due next week")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hubCard()
        }
    }
}

#Preview("Week in review") {
    WeekInReviewView()
        .hubPreview()
}
