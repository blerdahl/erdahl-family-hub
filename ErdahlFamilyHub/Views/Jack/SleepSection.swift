import Charts
import SwiftUI

/// Nap and night sleep patterns for the Kids tab, computed from sleeps
/// logged natively (see `SleepLogSection`) with a simple clock-time rule.
/// General guidance only, not medical advice — see the info button.
struct SleepSection: View {
    @Environment(JackStore.self) private var jack
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(EntitlementStore.self) private var entitlements

    @State private var showingNapPaywall = false

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    /// `jack` only ever tracks the family's first kid (`familyProfile.firstKidID`),
    /// so `jack.sleepPattern` only applies to that kid — every other kid
    /// gets the same pattern computed from their own native sleep log.
    private var pattern: JackSleepPatternData? {
        guard let kidID = familyProfile.selectedKid?.id else { return nil }
        if familyProfile.isFirstKid(kidID) {
            return jack.sleepPattern
        }
        return JackSleepPatternData.make(sleeps: nativeLog.sleepEvents(forKidID: kidID), now: jack.clock(), calendar: jack.calendar)
    }

    var body: some View {
        if let pattern {
            Section {
                if pattern.hasData {
                    statsGrid(pattern)
                    sleepChart(pattern)
                        .frame(height: 160)
                        .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
                    Text(typicalDayText(pattern))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("No sleep logged this week.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                nextNapRow
            } header: {
                HStack {
                    Text("Sleep")
                    Spacer()
                    InfoButton(
                        title: "Sleep",
                        message: "General guidance, not medical advice. Naps and night sleep are split from \(familyProfile.kidName)’s logged sleep using a simple clock-time rule (sessions starting between 6pm and 6am count as night sleep); it isn’t a clinical assessment. Talk to \(familyProfile.kidName)’s pediatrician about questions on sleep."
                    )
                }
            }
        }
    }

    private func statsGrid(_ pattern: JackSleepPatternData) -> some View {
        LazyVGrid(columns: columns, spacing: 12) {
            if let naps = pattern.typicalNapsPerDayText {
                statTile(symbol: "sun.max.fill", tint: Color("HubHoney"), value: naps, label: "naps/day")
            }
            if let daytime = pattern.typicalDaytimeText {
                statTile(symbol: "cloud.sun.fill", tint: HubColor.sectionKids, value: daytime, label: "daytime sleep")
            }
            if let night = pattern.typicalNightText {
                statTile(symbol: "moon.stars.fill", tint: HubColor.accentSleep, value: night, label: "night sleep")
            }
            if let bedtime = pattern.typicalBedtimeText {
                statTile(symbol: "bed.double.fill", tint: HubColor.jordyn, value: bedtime, label: "typical bedtime")
            }
            if let wake = pattern.typicalWakeTimeText {
                statTile(symbol: "alarm.fill", tint: HubColor.ben, value: wake, label: "typical wake")
            }
            if let wakings = pattern.typicalNightWakingsText {
                statTile(symbol: "moon.zzz.fill", tint: .secondary, value: wakings, label: "night wakings")
            }
        }
        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
        .listRowBackground(Color.clear)
    }

    /// Next nap window (see `JackSummary.nextNapEstimate`), computed the
    /// same way `pattern` is: the first kid reads `jack.summary`, every
    /// other kid recomputes from their own native sleep log.
    private var nextNap: JackNextNapEstimate? {
        guard let kidID = familyProfile.selectedKid?.id else { return nil }
        if familyProfile.isFirstKid(kidID) {
            return jack.summary?.nextNap
        }
        return JackSummary.nextNapEstimate(
            sleeps: nativeLog.sleepEvents(forKidID: kidID),
            activeSleepStart: nativeLog.activeSleep(forKidID: kidID)?.start,
            birthdate: familyProfile.selectedKid?.birthday,
            now: jack.clock(),
            calendar: jack.calendar
        )
    }

    private var isAsleepNow: Bool {
        guard let kidID = familyProfile.selectedKid?.id else { return false }
        return nativeLog.activeSleep(forKidID: kidID) != nil
    }

    /// A quieter row under the sleep stats, not a second hero — "Asleep
    /// now" while a nap/night sleep is running, the predicted window once
    /// unlocked, or a one-line Premium teaser when locked and a prediction
    /// would otherwise be available.
    @ViewBuilder
    private var nextNapRow: some View {
        if isAsleepNow {
            Text("Asleep now")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        } else if entitlements.isUnlocked(.predictions) {
            if let nextNap {
                Text(nextNap.displayText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        } else if nextNap != nil {
            Button {
                showingNapPaywall = true
            } label: {
                HStack(spacing: 8) {
                    Text("Next nap prediction — BrightDoor Premium")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "lock.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showingNapPaywall) {
                PaywallView()
            }
        }
    }

    private func statTile(symbol: String, tint: Color, value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SymbolBadge(systemName: symbol, tint: tint, size: 32)
            Text(value)
                .font(.title3.weight(.bold))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
        .hubCard(radius: 18)
        .accessibilityElement(children: .combine)
    }

    private func sleepChart(_ pattern: JackSleepPatternData) -> some View {
        let peak = max(pattern.days.map { $0.daytimeMinutes + $0.nightMinutes }.max() ?? 0, 1)
        return Chart(pattern.sleepBars) { bar in
            BarMark(
                x: .value("Day", bar.start, unit: .day),
                y: .value("Minutes", bar.minutes)
            )
            .foregroundStyle(by: .value("Type", bar.type))
            .cornerRadius(4)
        }
        .chartForegroundStyleScale([
            "Day": Color("HubHoney"),
            "Night": HubColor.accentSleep
        ])
        .chartLegend(position: .bottom, alignment: .leading)
        .chartYScale(domain: 0.0...peak)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
            }
        }
        .chartYAxis(.hidden)
        .accessibilityLabel("Daytime and night sleep minutes per day for the last 7 days")
    }

    /// A plain-language recap of the stats above, so the numbers read as
    /// one typical day rather than a row of disconnected tiles.
    private func typicalDayText(_ pattern: JackSleepPatternData) -> String {
        var sentences: [String] = []
        if let napsText = pattern.typicalNapsPerDayText, let naps = pattern.typicalNapsPerDay {
            let rounded = Int(naps.rounded())
            sentences.append("\(familyProfile.kidName) usually naps about \(napsText) time\(rounded == 1 ? "" : "s") a day.")
        }
        if let daytime = pattern.typicalDaytimeText, let night = pattern.typicalNightText {
            sentences.append("That's roughly \(daytime) of daytime sleep and \(night) overnight.")
        }
        if let bedtime = pattern.typicalBedtimeText, let wake = pattern.typicalWakeTimeText {
            sentences.append("Bedtime is usually around \(bedtime), waking around \(wake).")
        }
        // "Sleeps through the night" (or a wakings count) needs more than
        // one completed night logged — one night isn't enough to call a
        // pattern "typical."
        if let wakings = pattern.typicalNightWakings, pattern.nightsWithDataCount > 1 {
            let rounded = Int(wakings.rounded())
            sentences.append(
                rounded <= 0
                    ? "\(familyProfile.kidName) typically sleeps through the night."
                    : "\(familyProfile.kidName) typically wakes about \(rounded) time\(rounded == 1 ? "" : "s") overnight."
            )
        }
        guard !sentences.isEmpty else { return "Not enough sleep logged yet this week for a typical day." }
        return sentences.joined(separator: " ")
    }
}
