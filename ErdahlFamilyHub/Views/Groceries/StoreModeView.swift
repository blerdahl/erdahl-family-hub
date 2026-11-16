import SwiftUI
import UIKit

/// Full-screen shopping list: unchecked items grouped by aisle with large tap
/// targets. Tapping an item reuses the same `setCompleted` call as the
/// checkbox in Groceries, so it stocks the pantry through the usual logic.
struct StoreModeView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dismiss) private var dismiss

    @State private var initialTotal: Int?

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Store Mode")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .onAppear {
            if initialTotal == nil {
                initialTotal = remaining.count
            }
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            if total > 0 {
                progressHeader
            }
            list
        }
        .background(HubBackground())
    }

    private var progressHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            HeroStat(value: "\(checkedCount)", label: "of \(total) checked", tint: HubColor.sectionGroceries)
            Spacer()
            ProgressRing(progress: progress, tint: HubColor.sectionGroceries)
                .frame(width: 52, height: 52)
        }
        .padding(16)
        .sageCard()
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private var list: some View {
        if remaining.isEmpty {
            SageEmptyState(
                systemImage: "checkmark.circle.fill",
                title: total > 0 ? "Everything's checked off" : "Nothing to buy",
                caption: nil,
                tint: HubColor.sage
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(groups) { group in
                    Section {
                        ForEach(group.items) { item in
                            row(item)
                        }
                    } header: {
                        header(group)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .hubCanvas()
        }
    }

    private func row(_ item: ReminderItem) -> some View {
        Button {
            check(item)
        } label: {
            HStack(spacing: 16) {
                Image(systemName: "circle")
                    .font(.system(size: 28))
                    .foregroundStyle(HubColor.sage)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.displayTitle)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.primary)
                    if let person = item.assignee {
                        Text(person.name(in: familyProfile.profile?.adults ?? []))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canEdit)
        .accessibilityHint("Mark as bought")
    }

    private func header(_ group: StoreAisleGroup) -> some View {
        HStack(spacing: 10) {
            Image(systemName: group.aisle.symbolName)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(HubColor.sectionGroceries)
                .frame(width: 26, height: 26)
                .background(HubColor.sectionGroceries.opacity(0.16), in: Circle())
                .accessibilityHidden(true)
            Text(group.aisle.title)
            Text("\(group.items.count)")
                .foregroundStyle(.secondary)
        }
        .font(.headline)
        .textCase(nil)
    }

    private func check(_ item: ReminderItem) {
        guard canEdit else { return }
        Haptics.tap()
        Task {
            do { try await reminders.setCompleted(true, id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private var canEdit: Bool {
        reminders.resolvedGroceries?.allowsModifications == true
    }

    private var remaining: [ReminderItem] {
        reminders.groceryItems.filter { !$0.isCompleted }
    }

    private var groups: [StoreAisleGroup] {
        let grouped = Dictionary(grouping: remaining, by: \.aisle)
        return GroceryAisle.allCases.compactMap { aisle in
            guard let items = grouped[aisle], !items.isEmpty else { return nil }
            let sorted = items.sorted {
                $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending
            }
            return StoreAisleGroup(aisle: aisle, items: sorted)
        }
    }

    private var total: Int { initialTotal ?? remaining.count }

    private var checkedCount: Int {
        max(0, total - remaining.count)
    }

    private var progress: Double {
        total > 0 ? Double(checkedCount) / Double(total) : 0
    }
}

private struct StoreAisleGroup: Identifiable {
    var aisle: GroceryAisle
    var items: [ReminderItem]
    var id: String { aisle.id }
}

#Preview("Store Mode") {
    StoreModeView()
        .hubPreview()
}
