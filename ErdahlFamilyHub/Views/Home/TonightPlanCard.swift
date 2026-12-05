import SwiftUI

/// "Tonight" card: proposes who does which open chore/to-do tonight with a
/// greedy assignment (`TonightPlanBuilder`) that weighs last-7-days
/// completed load against tonight's calendar busyness. The list stays fully
/// editable — swap the person, drop an item — and nothing is written to
/// Reminders until Confirm is tapped. BrightDoor Premium, gated by
/// `Entitlements.Feature.tonightPlan`.
struct TonightPlanCard: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(EntitlementStore.self) private var entitlements

    @State private var plan: TonightPlanSnapshot?
    @State private var isConfirmed = false
    @State private var isConfirming = false
    @State private var showPaywall = false

    private var adults: [FamilyAdultProfile] { familyProfile.profile?.adults ?? [] }

    private var candidatePlan: TonightPlanSnapshot {
        TonightPlanBuilder.make(reminders: reminders, schedule: schedule, adults: adults)
    }

    var body: some View {
        if !candidatePlan.isEmpty {
            HubSectionCard(icon: "moon.stars.fill", title: "Tonight", tint: HubColor.sectionTodos) {
                VStack(alignment: .leading, spacing: 12) {
                    if let plan {
                        planList(plan)
                    } else {
                        Text("Split up tonight's open chores and to-dos by who's done the most this week and who's busiest tonight.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button(action: startPlan) {
                            Label("Plan tonight", systemImage: "wand.and.stars")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView()
                    .environment(\.hubSectionStyle, .card)
            }
        }
    }

    private func planList(_ plan: TonightPlanSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(plan.assignments) { assignment in
                row(for: assignment)
            }
            footer(plan)
        }
    }

    private func row(for assignment: TonightAssignment) -> some View {
        HStack(spacing: 10) {
            Image(systemName: assignment.isDropped ? "minus.circle" : "checklist")
                .font(.subheadline)
                .foregroundStyle(assignment.isDropped ? .tertiary : .secondary)
            Text(assignment.item.displayTitle)
                .font(.subheadline.weight(.semibold))
                .strikethrough(assignment.isDropped)
                .foregroundStyle(assignment.isDropped ? Color.secondary : Color.primary)
                .lineLimit(1)
            Spacer()
            if !assignment.isDropped {
                assigneeMenu(for: assignment)
            }
            Button {
                toggleDrop(assignment)
            } label: {
                Image(systemName: assignment.isDropped ? "arrow.uturn.backward.circle" : "xmark.circle")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel(assignment.isDropped ? "Restore \(assignment.item.displayTitle)" : "Drop \(assignment.item.displayTitle)")
        }
    }

    private func assigneeMenu(for assignment: TonightAssignment) -> some View {
        Menu {
            ForEach(adults) { adult in
                Button(adult.name) { setAssignee(HouseholdPerson(adultID: adult.id), for: assignment) }
            }
        } label: {
            if let assignee = assignment.assignee {
                AssigneeChip(person: assignee, adults: adults)
            } else {
                Text("Unassigned")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func footer(_ plan: TonightPlanSnapshot) -> some View {
        HStack(spacing: 10) {
            Button("Regenerate", action: startPlan)
                .buttonStyle(.bordered)
            if isConfirmed {
                Label("Assigned", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(HubColor.sage)
            } else {
                Button("Confirm", action: confirm)
                    .buttonStyle(.borderedProminent)
                    .disabled(isConfirming || plan.assignments.allSatisfy(\.isDropped))
            }
        }
        .font(.subheadline.weight(.semibold))
    }

    private func startPlan() {
        guard entitlements.isUnlocked(.tonightPlan) else {
            showPaywall = true
            return
        }
        plan = candidatePlan
        isConfirmed = false
    }

    private func toggleDrop(_ assignment: TonightAssignment) {
        guard var current = plan, let index = current.assignments.firstIndex(where: { $0.id == assignment.id }) else { return }
        current.assignments[index].isDropped.toggle()
        plan = current
        isConfirmed = false
    }

    private func setAssignee(_ person: HouseholdPerson, for assignment: TonightAssignment) {
        guard var current = plan, let index = current.assignments.firstIndex(where: { $0.id == assignment.id }) else { return }
        current.assignments[index].assignee = person
        plan = current
        isConfirmed = false
    }

    private func confirm() {
        guard let plan else { return }
        let toWrite = plan.assignments.filter { !$0.isDropped }
        isConfirming = true
        Task {
            for assignment in toWrite {
                do {
                    try await reminders.setAssignee(assignment.assignee, id: assignment.item.id)
                } catch {
                    reminders.report(error)
                }
            }
            isConfirming = false
            isConfirmed = true
        }
    }
}

#Preview("Tonight") {
    TonightPlanCard()
        .padding()
        .hubPreview()
}
