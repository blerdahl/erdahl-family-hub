import Charts
import SwiftUI

/// Opened from the Groceries summary card ("See trip details") or the "…"
/// menu. One scrolling page of soft cards: the labeled aisle ring, the store
/// route with per-aisle progress, items grouped by meal, baby & household
/// essentials, pantry restock ideas, trip history, and the existing smart
/// suggestions. Check-offs and adds go through the same `ReminderStore`
/// paths as the main list.
struct GroceryTripDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(ReminderStore.self) private var reminders
    @Environment(EntitlementStore.self) private var entitlements

    var canEdit: Bool
    var suggestions: [GrocerySuggestion]
    var toggle: (ReminderItem) -> Void
    var addSuggestion: (GrocerySuggestion) -> Void

    @State private var selectedAisle: GroceryAisle?
    @State private var chartSelection: Int?
    @State private var purchaseRecords: [GroceryPurchaseRecord] = []
    @State private var addingIDs: Set<String> = []
    @State private var showOtherItems = false
    @State private var showPaywall = false

    private var items: [ReminderItem] { reminders.groceryItems }
    private var openItems: [ReminderItem] { items.filter { !$0.isCompleted } }
    private var routeGroups: [GroceryTripDetail.RouteGroup] { GroceryTripDetail.routeGroups(items: items) }

    /// Ring slices: open items per aisle in walking order.
    private var ringSlices: [GroceryTripDetail.RouteGroup] {
        routeGroups.filter { $0.remainingCount > 0 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ringCard
                    routeCard
                    mealsCard
                    essentialsCard
                    pantryCard
                    historyCard
                    suggestionsCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
                .hubReadableWidth()
                .hubSheetContent()
            }
            .hubCanvas()
            .navigationTitle("Trip details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("groceries.insightsDone")
                }
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView()
            }
            .onAppear(perform: reloadHistory)
            .onChange(of: items.filter(\.isCompleted).map(\.id)) { _, _ in
                reloadHistory()
            }
            .onChange(of: chartSelection) { _, newValue in
                guard let newValue, let picked = aisle(forCumulative: newValue) else { return }
                selectAisle(picked, toggles: false)
            }
        }
    }

    // MARK: - 1. Aisle ring

    private var ringCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SageSectionHeader("By aisle", systemImage: "chart.pie.fill")

            if items.isEmpty {
                Text("Nothing on the list yet. Add items and they'll show up here by aisle.")
                    .font(.subheadline)
                    .foregroundStyle(HubColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ZStack {
                    ringChart
                    VStack(spacing: 0) {
                        Text("\(openItems.count)")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(HubColor.ink)
                            .monospacedDigit()
                            .hubNumericText()
                            .hubAnimation(Motion.standard, value: openItems.count)
                        Text(openItems.isEmpty ? "all done" : "of \(items.count) left")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(HubColor.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                .frame(height: 200)
                .frame(maxWidth: .infinity)

                VStack(spacing: 4) {
                    ForEach(ringSlices) { group in
                        legendRow(group)
                    }
                }
                .hubAnimation(Motion.standard, value: selectedAisle)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sageCard()
    }

    @ViewBuilder
    private var ringChart: some View {
        if ringSlices.isEmpty {
            Circle()
                .stroke(HubColor.sage, lineWidth: 26)
                .padding(13)
                .accessibilityHidden(true)
        } else {
            Chart(ringSlices) { group in
                SectorMark(
                    angle: .value("Items", group.remainingCount),
                    innerRadius: .ratio(0.64),
                    angularInset: 2
                )
                .foregroundStyle(group.aisle.glanceTint)
                .cornerRadius(5)
                .opacity(selectedAisle == nil || selectedAisle == group.aisle ? 1 : 0.3)
            }
            .chartLegend(.hidden)
            .chartAngleSelection(value: $chartSelection)
            .accessibilityLabel("Open items by aisle")
            .accessibilityValue(ringSlices.map { "\($0.aisle.title) \($0.remainingCount)" }.joined(separator: ", "))
        }
    }

    private func legendRow(_ group: GroceryTripDetail.RouteGroup) -> some View {
        let isSelected = selectedAisle == group.aisle
        let total = max(openItems.count, 1)
        let percent = Int((Double(group.remainingCount) / Double(total) * 100).rounded())
        return Button {
            selectAisle(group.aisle)
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(group.aisle.glanceTint)
                    .frame(width: 10, height: 10)
                Image(systemName: group.aisle.symbolName)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(group.aisle.glanceTint)
                    .frame(width: 20)
                Text(group.aisle.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HubColor.ink)
                Spacer(minLength: 8)
                Text("\(group.remainingCount)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(HubColor.ink)
                    .monospacedDigit()
                Text("\(percent)%")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(HubColor.textSecondary)
                    .monospacedDigit()
                    .frame(minWidth: 40, alignment: .trailing)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? group.aisle.glanceTint.opacity(0.18) : Color.clear)
            )
            .opacity(selectedAisle == nil || isSelected ? 1 : 0.55)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(group.aisle.title), \(group.remainingCount) items, \(percent) percent")
        .accessibilityHint(isSelected ? "Shows every aisle" : "Shows only this aisle in the store route")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Legend taps toggle; chart scrubbing (`toggles: false`) only selects,
    /// so dragging across one slice doesn't flicker it on and off.
    private func selectAisle(_ aisle: GroceryAisle?, toggles: Bool = true) {
        guard toggles || selectedAisle != aisle else { return }
        hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
            if let aisle, selectedAisle != aisle {
                selectedAisle = aisle
            } else {
                selectedAisle = nil
            }
        }
    }

    /// Maps a `chartAngleSelection` value (cumulative item count) to its slice.
    private func aisle(forCumulative value: Int) -> GroceryAisle? {
        var running = 0
        for group in ringSlices {
            running += group.remainingCount
            if value <= running { return group.aisle }
        }
        return ringSlices.last?.aisle
    }

    // MARK: - 2. Store route

    @ViewBuilder
    private var routeCard: some View {
        let allGroups = routeGroups
        let groups = allGroups.filter { selectedAisle == nil || $0.aisle == selectedAisle }
        if !allGroups.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    SageSectionHeader("Store route", systemImage: "figure.walk")
                    Spacer()
                    if selectedAisle != nil {
                        SageClearFilterChip { selectAisle(nil) }
                            .transition(.opacity)
                    }
                }
                ForEach(groups) { group in
                    routeSection(group)
                        .transition(Motion.expand(reduceMotion))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sageCard()
            .hubAnimation(Motion.standard, value: items.map(\.isCompleted), fadeWhenReduced: true)
        }
    }

    private func routeSection(_ group: GroceryTripDetail.RouteGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: group.isDone ? "checkmark" : group.aisle.symbolName)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(group.isDone ? HubColor.sage : group.aisle.glanceTint)
                    .frame(width: 26, height: 26)
                    .background((group.isDone ? HubColor.sage : group.aisle.glanceTint).opacity(0.16), in: Circle())
                    .accessibilityHidden(true)
                Text(group.aisle.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(HubColor.ink)
                Spacer(minLength: 8)
                Text("\(group.checkedCount)/\(group.totalCount)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(HubColor.textSecondary)
                    .monospacedDigit()
                    .hubNumericText()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(group.aisle.title), \(group.checkedCount) of \(group.totalCount) checked")

            SageThinProgressBar(progress: group.progress, tint: group.isDone ? HubColor.sage : group.aisle.glanceTint, height: 5)

            VStack(spacing: 0) {
                ForEach(group.items) { item in
                    routeRow(item)
                        .transition(Motion.listItem(reduceMotion))
                }
            }
        }
    }

    private func routeRow(_ item: ReminderItem) -> some View {
        HStack(alignment: .center, spacing: 10) {
            CheckCircle(
                isOn: item.isCompleted,
                accessibilityLabel: item.isCompleted ? "Mark \(item.displayTitle) not done" : "Mark \(item.displayTitle) done",
                tint: HubColor.sage
            ) {
                toggle(item)
            }
            .disabled(!canEdit)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayTitle)
                    .font(.body)
                    .strikethrough(item.isCompleted, color: .secondary)
                    .foregroundStyle(item.isCompleted ? HubColor.textSecondary : HubColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let meal = GroceryTripDetail.mealName(in: item.notes) {
                    Text("For \(meal)")
                        .font(.caption)
                        .foregroundStyle(HubColor.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }

    // MARK: - 3. By meal

    @ViewBuilder
    private var mealsCard: some View {
        let groups = GroceryTripDetail.mealGroups(items: items)
        let meals = groups.filter { $0.meal != nil }
        if !meals.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SageSectionHeader("By meal", systemImage: "fork.knife")
                ForEach(meals) { group in
                    mealRow(title: group.meal ?? "", items: group.items, systemImage: "fork.knife", tint: HubColor.clay)
                }
                if let other = groups.first(where: { $0.meal == nil }) {
                    otherItemsRow(other.items)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sageCard()
        }
    }

    private func mealRow(title: String, items: [ReminderItem], systemImage: String, tint: Color) -> some View {
        HStack(alignment: .top, spacing: 12) {
            SymbolBadge(systemName: systemImage, tint: tint, size: 32)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(HubColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    Text(items.count == 1 ? "1 item" : "\(items.count) items")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HubColor.textSecondary)
                }
                Text(items.map(\.displayTitle).joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(HubColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func otherItemsRow(_ items: [ReminderItem]) -> some View {
        let preview = 4
        let names = items.map(\.displayTitle)
        let shown = showOtherItems ? names : Array(names.prefix(preview))
        let more = names.count - shown.count
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Other items")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HubColor.ink)
                Spacer()
                Text("\(items.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HubColor.textSecondary)
            }
            Text(shown.joined(separator: ", ") + (more > 0 ? " + \(more) more" : ""))
                .font(.footnote)
                .foregroundStyle(HubColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if names.count > preview {
                Button(showOtherItems ? "Show less" : "Show all") {
                    hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
                        showOtherItems.toggle()
                    }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(HubColor.sectionGroceries)
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: - 4. Essentials

    private var essentialsCard: some View {
        let essentials = GroceryTripDetail.essentials(items: items)
        return VStack(alignment: .leading, spacing: 12) {
            SageSectionHeader("Baby & household essentials", systemImage: "star.fill")
            if essentials.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(HubColor.sage)
                        .accessibilityHidden(true)
                    Text("Essentials covered — no baby or household items needed.")
                        .font(.subheadline)
                        .foregroundStyle(HubColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                if !essentials.baby.isEmpty {
                    mealRow(title: "Baby", items: essentials.baby, systemImage: GroceryAisle.baby.symbolName, tint: HubColor.plum)
                }
                if !essentials.household.isEmpty {
                    mealRow(title: "Household", items: essentials.household, systemImage: GroceryAisle.household.symbolName, tint: HubColor.sage)
                }
                Text("Don't leave the store without these.")
                    .font(.caption)
                    .foregroundStyle(HubColor.textSecondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sageCard()
        .overlay(alignment: .leading) {
            if !essentials.isEmpty {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(HubColor.plum)
                    .frame(width: 4)
                    .padding(.vertical, 18)
                    .accessibilityHidden(true)
            }
        }
    }

    // MARK: - 5. Running low in Pantry

    private var pantryCard: some View {
        let ideas = GroceryTripDetail.lowStockSuggestions(pantry: reminders.pantryItems, groceries: items)
        return VStack(alignment: .leading, spacing: 12) {
            SageSectionHeader("Running low in Pantry", systemImage: "archivebox.fill")
            if ideas.isEmpty {
                Text("Pantry looks good.")
                    .font(.subheadline)
                    .foregroundStyle(HubColor.textSecondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(ideas) { idea in
                        pantryRow(idea)
                            .transition(Motion.listItem(reduceMotion))
                    }
                }
                .hubAnimation(Motion.standard, value: ideas.map(\.id), fadeWhenReduced: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sageCard()
    }

    private func pantryRow(_ idea: GroceryTripDetail.LowStockSuggestion) -> some View {
        let tint: Color = idea.reason == .low ? HubColor.amber : HubColor.terracotta
        let isAdding = addingIDs.contains(idea.id)
        return HStack(spacing: 12) {
            Image(systemName: idea.reason == .low ? "exclamationmark.triangle.fill" : "calendar.badge.exclamationmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(tint.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(idea.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HubColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(idea.reason.rawValue)
                    .font(.caption)
                    .foregroundStyle(HubColor.textSecondary)
            }
            Spacer(minLength: 8)
            if canEdit {
                Button {
                    addFromPantry(idea)
                } label: {
                    Label(isAdding ? "Added" : "Add", systemImage: isAdding ? "checkmark" : "plus")
                        .font(.footnote.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .foregroundStyle(isAdding ? HubColor.sage : Color.white)
                        .background(isAdding ? HubColor.sage.opacity(0.16) : HubColor.sage, in: Capsule())
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .disabled(isAdding)
                .accessibilityLabel("Add \(idea.title) to Groceries")
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func addFromPantry(_ idea: GroceryTripDetail.LowStockSuggestion) {
        guard canEdit else { return }
        Haptics.tap()
        hubWithAnimation(Motion.snappy, reduceMotion: reduceMotion) {
            _ = addingIDs.insert(idea.id)
        }
        Task {
            do { try await reminders.addGrocery(title: idea.title) }
            catch {
                reminders.report(error)
                addingIDs.remove(idea.id)
            }
        }
    }

    // MARK: - 6. Trip history

    private var historyCard: some View {
        let buckets = GroceryTripDetail.weeklyHistory(dates: purchaseRecords.map(\.date))
        let thisWeek = buckets.last?.count ?? 0
        let lastWeek = buckets.count >= 2 ? buckets[buckets.count - 2].count : 0
        let hasHistory = buckets.contains { $0.count > 0 }
        let fullHistory = entitlements.isUnlocked(.fullHistory)
        return VStack(alignment: .leading, spacing: 14) {
            SageSectionHeader("Trip history", systemImage: "chart.bar.fill")
            if !hasHistory {
                Text("Check items off as you shop and your trip history shows up here.")
                    .font(.subheadline)
                    .foregroundStyle(HubColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 12) {
                    historyStat(value: thisWeek, label: "this week", tint: HubColor.sage)
                    historyStat(value: lastWeek, label: "last week", tint: HubColor.muted)
                }
                if let caption = GroceryTripDetail.weekDeltaCaption(thisWeek: thisWeek, lastWeek: lastWeek) {
                    Label(caption, systemImage: thisWeek >= lastWeek ? "arrow.up.right" : "arrow.down.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(HubColor.textSecondary)
                }
                if fullHistory {
                    weeklyChart(buckets)
                    mostBoughtList
                } else {
                    SagePremiumLockedRow(title: "6-week trip chart and most-bought items") {
                        showPaywall = true
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sageCard()
    }

    private func historyStat(value: Int, label: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.system(.title, design: .rounded).weight(.bold))
                .foregroundStyle(HubColor.ink)
                .monospacedDigit()
                .hubNumericText()
                .hubAnimation(Motion.standard, value: value)
            Text(value == 1 ? "item \(label)" : "items \(label)")
                .font(.footnote.weight(.medium))
                .foregroundStyle(HubColor.textSecondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func weeklyChart(_ buckets: [GroceryTripDetail.WeekBucket]) -> some View {
        Chart(buckets) { bucket in
            BarMark(
                x: .value("Week", bucket.start.formatted(.dateTime.month(.abbreviated).day())),
                y: .value("Items", bucket.count)
            )
            .foregroundStyle(bucket.id == buckets.last?.id ? HubColor.sage : HubColor.sage.opacity(0.45))
            .cornerRadius(5)
        }
        .chartYAxis {
            AxisMarks(position: .leading) { _ in
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .frame(height: 140)
        .accessibilityLabel("Items bought per week")
        .accessibilityValue(buckets.map { "\($0.start.formatted(.dateTime.month(.abbreviated).day())): \($0.count)" }.joined(separator: ", "))
    }

    @ViewBuilder
    private var mostBoughtList: some View {
        let top = GroceryTripDetail.mostBought(records: purchaseRecords, limit: 5)
        if !top.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Most bought")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(HubColor.textSecondary)
                ForEach(top) { entry in
                    HStack {
                        Text(entry.name)
                            .font(.subheadline)
                            .foregroundStyle(HubColor.ink)
                        Spacer(minLength: 8)
                        Text("\(entry.count)×")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HubColor.textSecondary)
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func reloadHistory() {
        purchaseRecords = GroceryPurchaseHistory.records()
    }

    // MARK: - Suggested (existing smart suggestions)

    private var suggestionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SageSectionHeader("Suggested", systemImage: "sparkles")
            if entitlements.isUnlocked(.smartSuggestions) {
                if suggestions.isEmpty {
                    Text("Suggestions appear as you check off items you buy regularly, or mark pantry items low.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    GrocerySuggestionsCard(suggestions: suggestions, canAdd: canEdit, add: addSuggestion)
                }
            } else {
                SagePremiumLockedRow(title: "Smart suggestions from your pantry and rebuy habits") {
                    showPaywall = true
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sageCard()
    }
}
