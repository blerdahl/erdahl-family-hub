import Charts
import SwiftUI

/// Pushed from Settings for a private look at the Mental-load balance,
/// regardless of whether `HubSettings.mentalLoadHomeVisible` is on.
/// `MentalLoadBalanceCard` reuses `MentalLoadBalanceContent` to show the
/// same chart inline on Home once that toggle is on. BrightDoor Premium,
/// gated by `Entitlements.Feature.mentalLoadView`.
struct MentalLoadBalanceView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(FamilyProfileStore.self) private var familyProfile

    var body: some View {
        ScrollView {
            MentalLoadBalanceContent(reminders: reminders, adults: familyProfile.profile?.adults ?? [])
                .padding(16)
        }
        .hubCanvas()
        .navigationTitle("Mental load")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Window picker, neutral bar chart, and gentle copy comparing tasks
/// noticed/planned to tasks finished per adult. No scores or rankings —
/// just the two counts side by side.
struct MentalLoadBalanceContent: View {
    @Environment(\.homeWowType) private var wow
    var reminders: ReminderStore
    var adults: [FamilyAdultProfile]

    @State private var window: MentalLoadWindow = .sevenDays

    private var snapshot: MentalLoadSnapshot {
        MentalLoadBuilder.make(reminders: reminders, adults: adults, window: window)
    }

    var body: some View {
        let snapshot = snapshot
        VStack(alignment: .leading, spacing: 12) {
            Picker("Window", selection: $window) {
                ForEach(MentalLoadWindow.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)

            if snapshot.isEmpty {
                Text("Nothing noticed, planned, or finished by either adult in the last \(window.title) yet.")
                    .font(wow ? .body : .subheadline)
                    .foregroundStyle(.secondary)
            } else {
                chart(snapshot)
                    .frame(height: 180)
                Text("Noticed & planned vs. finished, over the last \(window.title). A shared view, not a scoreboard.")
                    .font(wow ? .subheadline : .caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private struct Datum: Identifiable {
        var id: String { "\(adultID)-\(kind)" }
        var adultID: String
        var name: String
        var kind: String
        var count: Int
    }

    private func chart(_ snapshot: MentalLoadSnapshot) -> some View {
        let data = snapshot.tallies.flatMap { tally in
            [
                Datum(adultID: tally.adultID, name: tally.name, kind: "Noticed & planned", count: tally.added),
                Datum(adultID: tally.adultID, name: tally.name, kind: "Finished", count: tally.completed)
            ]
        }
        return Chart(data) { datum in
            BarMark(
                x: .value("Adult", datum.name),
                y: .value("Count", datum.count)
            )
            .position(by: .value("Kind", datum.kind))
            .foregroundStyle(by: .value("Kind", datum.kind))
            .cornerRadius(4)
        }
        .chartForegroundStyleScale([
            "Noticed & planned": HubColor.sectionFamily,
            "Finished": HubColor.sage
        ])
        .chartLegend(position: .bottom, alignment: .center)
        .accessibilityLabel(accessibilityLabel(snapshot))
    }

    private func accessibilityLabel(_ snapshot: MentalLoadSnapshot) -> String {
        snapshot.tallies
            .map { "\($0.name): \($0.added) noticed and planned, \($0.completed) finished" }
            .joined(separator: ". ")
    }
}

#Preview("Mental load") {
    NavigationStack {
        MentalLoadBalanceView()
    }
    .hubPreview()
}
