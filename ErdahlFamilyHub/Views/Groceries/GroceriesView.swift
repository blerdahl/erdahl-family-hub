import Charts
import SwiftUI

/// Which half of the merged Groceries tab is showing. Persisted so the tab
/// reopens on whichever side was last used.
enum GroceriesSection: String {
    case groceries
    case pantry
}

struct GroceriesView: View {
    @Environment(HubNavigation.self) private var navigation
    @Environment(ReminderStore.self) private var reminders
    @AppStorage("groceriesSectionSelection") private var selection: GroceriesSection = .groceries
    /// Owned here, above the Groceries/Pantry switch, so rebuilding
    /// `GroceryListView` can't close the recipe sheet.
    @State private var showingRecipe = false
    @State private var recipeSession = RecipeImportSession()
    @State private var recipeMessage: String?
    /// Recipe link or text handed off by the Share Extension, passed to the
    /// hosted `RecipeImportSheet` so it imports it once.
    @State private var incomingRecipe: PendingSharedRecipe?

    var body: some View {
        NavigationStack {
            Group {
                if selection == .groceries {
                    GroceryListView(showingRecipe: $showingRecipe, recipeMessage: $recipeMessage)
                } else {
                    PantryView()
                }
            }
            // Pinned here, outside either sub-tab's own `List`, so it never
            // scrolls away (TestFlight 11501) — it used to be the first row
            // of whichever list was showing, which meant switching sub-tabs
            // while scrolled down left no visible way back to the other one
            // without scrolling to the top first.
            .safeAreaInset(edge: .top, spacing: 0) {
                GroceriesSegmentedBar(selection: $selection)
            }
            .sageScreenTitleToolbar(
                title: selection == .groceries ? "Groceries and household goods" : "Pantry",
                displayTitle: selection == .groceries ? "Groceries" : "Pantry"
            )
        }
        .sheet(isPresented: $showingRecipe, onDismiss: {
            incomingRecipe = nil
            recipeSession.draft = nil
        }) {
            RecipeImportSheet(session: recipeSession, initialShared: incomingRecipe) { message in
                recipeMessage = message
            }
        }
        .onAppear {
            openPendingSharedRecipeIfNeeded()
        }
        .onChange(of: navigation.pendingSharedRecipe) { _, _ in
            openPendingSharedRecipeIfNeeded()
        }
    }

    /// Opens the recipe sheet hosted here (above the Groceries/Pantry
    /// switch) with a recipe shared from another app.
    private func openPendingSharedRecipeIfNeeded() {
        guard navigation.pendingSharedRecipe != nil else { return }
        selection = .groceries
        guard reminders.resolvedGroceries?.allowsModifications == true,
              let pending = navigation.pendingSharedRecipe else { return }
        navigation.pendingSharedRecipe = nil
        incomingRecipe = pending
        showingRecipe = true
    }

}

/// Groceries/Pantry segmented control, pinned under the nav bar by
/// `GroceriesView`'s own `safeAreaInset(edge: .top)` (TestFlight 11501) —
/// it used to be a plain row at the top of each sub-tab's own `List`, which
/// meant it scrolled away with everything else. At accessibility Dynamic
/// Type sizes a two-segment `.segmented` control gets too cramped for both
/// labels to stay legible, so it falls back to a `.menu`-styled picker
/// there instead, same pattern as `SageKidSwitcher`'s own accessibility-size
/// fallback.
struct GroceriesSegmentedBar: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.hubIPadWide) private var iPadWide
    @Binding var selection: GroceriesSection

    var body: some View {
        segmentedPicker
            .padding(.horizontal, iPadWide ? HubIPadMetrics.listPadding : 16)
            .padding(.vertical, 8)
            .hubReadableWidth()
            .sagePinnedBar()
    }

    @ViewBuilder
    private var segmentedPicker: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Picker("Section", selection: $selection) {
                Text("Groceries & Home").tag(GroceriesSection.groceries)
                Text("Pantry").tag(GroceriesSection.pantry)
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("groceries.segment")
        } else {
            // Same Sage segmented control as To-Dos/Chores, so the two
            // tabs' headers match (TestFlight 29901 polish).
            SageSegmentedControl(
                segments: [
                    SageSegment(value: GroceriesSection.groceries, title: "Groceries & Home", accessibilityIdentifier: "groceries.segment.groceries"),
                    SageSegment(value: GroceriesSection.pantry, title: "Pantry", accessibilityIdentifier: "groceries.segment.pantry")
                ],
                selection: $selection
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("groceries.segment")
        }
    }
}

private struct GroceryListView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(MealPlanStore.self) private var mealPlanStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hubIPadWide) private var iPadWide

    @State private var newItem = ""
    @State private var isAdding = false
    @State private var search = ""
    @State private var showCompleted = false
    @Binding var showingRecipe: Bool
    @Binding var recipeMessage: String?
    @State private var renameTarget: ReminderItem?
    @State private var renameText = ""
    @State private var confirmClear = false
    @State private var infoMessage: String?
    @State private var showingStoreMode = false
    @State private var showingInsights = false
    @State private var showingMealPlanner = false
    @State private var categoryFilter: GroceryAisle?
    @State private var pendingUndo: QuickLogUndo?
    @FocusState private var addFocused: Bool

    var body: some View {
        content
            .infoAlert($infoMessage)
            .toolbar {
                // Overflow only here. `.hubSettings()` below supplies the
                // shared Settings gear as the rightmost item in its own
                // glass group, matching every other tab (TestFlight
                // 27101). A Menu — rather than more standalone toolbar
                // buttons — keeps the trailing toolbar at 2 visible
                // items; a 3rd+ item gets collapsed by the system into
                // a plain "…" that renders blank for custom
                // `SageToolbarIcon` labels (TestFlight 8301 item 6).
                // Always shown (not gated on `canEdit`) now that it
                // also opens Insights, which is useful read-only.
                ToolbarItem(id: "groceries.more", placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showingInsights = true
                        } label: {
                            Label("Trip Details", systemImage: "chart.pie.fill")
                        }
                        if canEdit {
                            Divider()
                            Button {
                                showingRecipe = true
                            } label: {
                                Label("Add from Recipe", systemImage: "fork.knife")
                            }
                            Button {
                                showingStoreMode = true
                            } label: {
                                Label("Store Mode", systemImage: "storefront")
                            }
                        }
                    } label: {
                        SageToolbarIcon(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More")
                }
            }
            .hubSettings()
            .fullScreenCover(isPresented: $showingStoreMode) {
                StoreModeView()
            }
            .sheet(isPresented: $showingMealPlanner) {
                MealPlannerSheet(week: mealPlanStore.week(containing: Date()))
            }
            .sheet(isPresented: $showingInsights) {
                GroceryTripDetailView(
                    canEdit: canEdit,
                    suggestions: suggestions,
                    toggle: toggle,
                    addSuggestion: addSuggestion
                )
            }
            .onAppear {
                Task { await reminders.prepare() }
            }
            .onChange(of: recipeMessage) { _, message in
                guard let message else { return }
                infoMessage = message
                recipeMessage = nil
            }
            .alert("Rename item", isPresented: renamePresented) {
                TextField("Item", text: $renameText)
                Button("Save") { saveRename() }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog(
                "Clear completed items?",
                isPresented: $confirmClear,
                titleVisibility: .visible
            ) {
                Button("Clear Completed", role: .destructive) {
                    Task {
                        do { try await reminders.clearCompletedGroceries() }
                        catch { reminders.report(error) }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Removes them from the shared list.")
            }
    }

    /// Groceries lives in the app's own CloudKit-synced storage (see
    /// `HouseholdListStore`), so there's no Reminders permission wall or
    /// missing-list state to show — only a brief first load.
    @ViewBuilder
    private var content: some View {
        Group {
            if !reminders.hasLoaded {
                LoadingState(title: "Loading groceries")
            } else {
                groceryBrowser
            }
        }
        .background(HubBackground())
    }

    private var groceryBrowser: some View {
        groceryList
            .background(HubBackground())
            .searchable(text: $search, prompt: "Search")
            .refreshable { await reminders.refresh() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    if let pendingUndo {
                        SageUndoToast(undo: pendingUndo, onUndo: undoToggle)
                    }
                    if canEdit {
                        addBar
                    }
                }
                .hubAnimation(Motion.standard, value: pendingUndo?.id, fadeWhenReduced: true)
                // Same centered column as the list above on iPad; no-op on iPhone.
                .hubReadableWidth()
            }
    }

    private func toggleCategoryFilter(_ aisle: GroceryAisle) {
        hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
            categoryFilter = (categoryFilter == aisle) ? nil : aisle
        }
    }

    private func beginUndo(message: String, revert: @escaping () async -> Void) {
        let undo = QuickLogUndo(message: message, revert: revert)
        pendingUndo = undo
        Task {
            try? await Task.sleep(for: .seconds(4))
            if pendingUndo?.id == undo.id {
                pendingUndo = nil
            }
        }
    }

    private func undoToggle() {
        guard let pendingUndo else { return }
        self.pendingUndo = nil
        Task { await pendingUndo.revert() }
    }

    private var groceryList: some View {
        List {
            // Glance + meal-plan cards share one `Section` so the gap
            // between them is just row insets, not a full grouped-section
            // break — `.listStyle(.insetGrouped)`'s own section spacing
            // (plus the old hills-header leftover space) used to read as a
            // ~60pt gap here.
            Section {
                if iPadWide {
                    GroceryGlanceCard(
                        summary: GroceryTripSummary.make(from: reminders.groceryItems),
                        selectedAisle: categoryFilter,
                        onSelectAisle: toggleCategoryFilter,
                        onClearFilter: {
                            hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
                                categoryFilter = nil
                            }
                        },
                        onInsights: { showingInsights = true }
                    )
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    MealPlanWeekCard(week: mealPlanStore.week(containing: Date())) {
                        showingMealPlanner = true
                    }
                    .padding(14)
                    .sageCard()
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else {
                    compactProgressHeader(summary: GroceryTripSummary.make(from: reminders.groceryItems))
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    compactMealPlanPill(week: mealPlanStore.week(containing: Date()))
                        .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 4, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }

            if reminders.resolvedGroceries?.allowsModifications == false {
                Section {
                    Text("Read-only.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if incomplete.isEmpty && completed.isEmpty {
                Section {
                    SageEmptyState(
                        systemImage: "cart",
                        title: search.isEmpty ? "Nothing to buy" : "No matches",
                        caption: search.isEmpty ? "Add an item below to get started." : nil,
                        tint: HubColor.sage,
                        actionTitle: search.isEmpty && canEdit ? "Add an item" : nil
                    ) {
                        addFocused = true
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } else {
                ForEach(aisleGroups) { group in
                    Section {
                        ForEach(group.items) { item in
                            row(item, showsAisle: false)
                        }
                    } header: {
                        aisleHeader(group)
                    }
                }
                completedSection
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(12)
        .hubIPadListInsets()
        .hubCanvas()
        .sageTabBarClearance()
        .hubReadableWidth()
        .scrollDismissesKeyboard(.interactively)
        .hubAnimation(Motion.standard, value: reminders.groceryItems.filter { !$0.isCompleted }.map(\.id), fadeWhenReduced: true)
    }

    @ViewBuilder
    private var completedSection: some View {
        if !completed.isEmpty {
            Section {
                Button {
                    hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
                        showCompleted.toggle()
                    }
                } label: {
                    HStack(spacing: 10) {
                        SageRowIcon(systemImage: "checkmark", tint: HubColor.sage, size: 26)
                        Text("Completed")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HubColor.ink)
                        Spacer()
                        SageCountBadge(count: completed.count)
                        Image(systemName: showCompleted ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HubColor.textTertiary)
                    }
                    .padding(.leading, 10)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(showCompleted ? "Expanded" : "Collapsed")
                .accessibilityHint(showCompleted ? "Hides completed items" : "Shows completed items")
                .sageListRow()
                if showCompleted {
                    ForEach(completed) { item in
                        row(item, showsAisle: false)
                    }
                }
                Button("Clear", role: .destructive) { confirmClear = true }
                    .disabled(!canEdit)
                    .padding(.leading, 10)
                    .frame(minHeight: 44)
                    .sageListRow()
            }
        }
    }

    /// Direction B compact grocery progress header for iPhone:
    /// "11 to get  1 of 12 checked   Trip details >" + thin sage progress bar.
    private func compactProgressHeader(summary: GroceryTripSummary.Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(summary.totalCount == 0 ? "Nothing on the list" : (summary.remainingCount == 0 ? "All stocked up" : "\(summary.remainingCount) to get"))
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(HubColor.ink)
                if let progressLabel = summary.progressLabel {
                    Text(progressLabel)
                        .font(.subheadline)
                        .foregroundStyle(HubColor.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Button {
                    showingInsights = true
                } label: {
                    HStack(spacing: 3) {
                        Text("Trip details")
                            .font(.subheadline.weight(.medium))
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(HubColor.sage)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("groceries.tripDetails")
            }
            if summary.totalCount > 0 {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(HubColor.ink.opacity(0.08))
                        Capsule()
                            .fill(HubColor.sage)
                            .frame(width: max(summary.checkedCount > 0 ? 18 : 0, geo.size.width * summary.progress))
                    }
                }
                .frame(height: 5)
                .accessibilityHidden(true)
            }
            if let activeAisle = categoryFilter {
                HStack(spacing: 8) {
                    Text("Filtered: \(activeAisle.title)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HubColor.muted)
                    SageClearFilterChip {
                        hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
                            categoryFilter = nil
                        }
                    }
                }
            }
        }
    }

    /// Direction B compact dinner-tonight pill for iPhone — single calm row
    /// above the first aisle section, properly clipped/truncated so it never
    /// overflows the pill edges.
    private func compactMealPlanPill(week: MealPlanWeek) -> some View {
        let calendar = Calendar.current
        let todayDinner = week.days.first(where: { calendar.isDateInToday($0.date) })?.dinner?.title.nilIfBlank
        let plannedCount = week.days.filter { $0.dinner?.title.nilIfBlank != nil }.count
        return Button {
            showingMealPlanner = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "fork.knife")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(HubColor.sage)
                if let todayDinner {
                    HStack(spacing: 0) {
                        Text("Dinner tonight")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HubColor.ink)
                        Text(" · \(todayDinner)")
                            .font(.subheadline)
                            .foregroundStyle(HubColor.muted)
                    }
                    .lineLimit(1)
                    .truncationMode(.tail)
                } else if plannedCount > 0 {
                    Text("This week's dinners · \(plannedCount) planned")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(HubColor.ink)
                        .lineLimit(1)
                } else {
                    Text("Plan this week's dinners")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(HubColor.ink)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(HubColor.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: Color.black.opacity(0.04), radius: 3, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("groceries.mealPlan")
    }

    private func aisleHeader(_ group: AisleGroup) -> some View {
        SageListSectionHeader(
            systemImage: group.aisle.symbolName,
            title: group.aisle.title,
            count: group.items.count,
            tint: aisleTint(group.aisle)
        )
    }

    private func row(_ item: ReminderItem, showsAisle: Bool) -> some View {
        HStack(alignment: .center, spacing: 6) {
            CheckCircle(
                isOn: item.isCompleted,
                accessibilityLabel: item.isCompleted ? "Mark \(item.displayTitle) not done" : "Mark \(item.displayTitle) done",
                tint: HubColor.sage
            ) {
                toggle(item)
            }

            Button {
                beginRename(item)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.displayTitle)
                        .font(.body.weight(.medium))
                        .strikethrough(item.isCompleted, color: .secondary)
                        .foregroundStyle(item.isCompleted ? HubColor.textSecondary : HubColor.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .multilineTextAlignment(.leading)
                    if !item.isCompleted && reminders.pantryContains(title: item.displayTitle) {
                        InPantryBadge()
                    }
                    if let notes = item.notesBody.nilIfBlank {
                        Text(notes)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if showsAisle {
                        Label(item.aisle.title, systemImage: item.aisle.symbolName)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sageSeparatorAligned()

            if let person = item.assignee {
                PersonMark(person: person)
            }
        }
        .sageListRow()
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                toggle(item)
            } label: {
                Label(item.isCompleted ? "Not Done" : "Done", systemImage: "checkmark")
            }
            .tint(HubColor.sectionGroceries)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                remove(item)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
        .contextMenu {
            Button("Rename", systemImage: "pencil") { beginRename(item) }
            ForEach(familyProfile.profile?.adults ?? []) { adult in
                Button("Assign to \(adult.name)") {
                    assign(item, to: HouseholdPerson(adultID: adult.id))
                }
            }
            if item.assignee != nil {
                Button("Clear assignment") { assign(item, to: nil) }
            }
            Button("Aisle: Automatic") { setAisle(item, to: nil) }
            ForEach(GroceryAisle.allCases) { aisle in
                Button("Aisle: \(aisle.title)") { setAisle(item, to: aisle) }
            }
            Button("Delete", systemImage: "trash", role: .destructive) { remove(item) }
        }
        .accessibilityIdentifier("grocery-item-\(item.displayTitle)")
        .transition(Motion.listItem(reduceMotion))
    }

    private var addBar: some View {
        HStack(spacing: 12) {
            TextField("Add an item", text: $newItem)
                .textFieldStyle(.plain)
                .focused($addFocused)
                .submitLabel(.done)
                .onSubmit(addItem)
                .accessibilityIdentifier("grocery-add-field")
                .coachAnchor("groceries.addField")
            Button(action: addItem) {
                SageAddButtonLabel()
            }
            .buttonStyle(.plain)
            .disabled(newItem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Add item")
            .accessibilityIdentifier("grocery-add-button")
        }
        .sageAddField()
    }

    private var canEdit: Bool {
        reminders.resolvedGroceries?.allowsModifications == true
    }

    /// Pantry items marked running low, feeding `GrocerySuggestionEngine`
    /// alongside the on-device purchase-history log — see
    /// `GroceryPurchaseHistory`. `HouseholdListStore` stays the source of
    /// truth; this only decides what to offer.
    private var lowPantryNames: [String] {
        reminders.pantryItems
            .filter { !$0.isCompleted && PantryTag.isLow(in: $0.notes) }
            .map(\.displayTitle)
    }

    private var suggestions: [GrocerySuggestion] {
        GrocerySuggestionEngine.suggestions(
            history: GroceryPurchaseHistory.records(),
            openGroceryTitles: reminders.groceryItems.filter { !$0.isCompleted }.map(\.displayTitle),
            pantryNames: reminders.pantryItems.filter { !$0.isCompleted }.map(\.displayTitle),
            lowPantryNames: lowPantryNames
        )
    }

    private func addSuggestion(_ suggestion: GrocerySuggestion) {
        guard canEdit else { return }
        Task {
            do { try await reminders.addGrocery(title: suggestion.displayName) }
            catch { reminders.report(error) }
        }
    }

    private var incomplete: [ReminderItem] {
        filtered.filter { !$0.isCompleted }
    }

    private var completed: [ReminderItem] {
        filtered.filter(\.isCompleted)
    }

    private var filtered: [ReminderItem] {
        var items = reminders.groceryItems.sortedForShopping()
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            items = items.filter {
                $0.displayTitle.localizedStandardContains(query)
                    || $0.notesBody.localizedStandardContains(query)
                    || $0.aisle.title.localizedStandardContains(query)
                    || $0.assignee?.rawValue.localizedStandardContains(query) == true
            }
        }
        if let categoryFilter {
            items = items.filter { $0.aisle == categoryFilter }
        }
        return items
    }

    private func assign(_ item: ReminderItem, to person: HouseholdPerson?) {
        guard canEdit else { return }
        Task {
            do { try await reminders.setAssignee(person, id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func setAisle(_ item: ReminderItem, to aisle: GroceryAisle?) {
        guard canEdit else { return }
        Task {
            do { try await reminders.setAisle(aisle, id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private var aisleGroups: [AisleGroup] {
        let grouped = Dictionary(grouping: incomplete, by: \.aisle)
        return GroceryAisle.allCases.compactMap { aisle in
            guard let items = grouped[aisle], !items.isEmpty else { return nil }
            return AisleGroup(aisle: aisle, items: items)
        }
    }

    private func aisleTint(_ aisle: GroceryAisle) -> Color {
        aisle.glanceTint
    }

    private var renamePresented: Binding<Bool> {
        Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )
    }

    private func addItem() {
        let title = newItem
        guard !isAdding, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        isAdding = true
        Task {
            defer { isAdding = false }
            do {
                try await reminders.addGrocery(title: title)
                newItem = ""
            } catch {
                reminders.report(error)
            }
        }
    }

    private func toggle(_ item: ReminderItem) {
        guard canEdit else { return }
        Haptics.tap()
        let newValue = !item.isCompleted
        Task {
            do { try await reminders.setCompleted(newValue, id: item.id) }
            catch { reminders.report(error) }
        }
        // Only offer undo for the completing direction (interaction #4) —
        // swiping/tapping an already-completed item back to open is
        // already itself the "undo" of an earlier check-off.
        guard newValue else { return }
        beginUndo(message: "Checked off \(item.displayTitle)") {
            do { try await reminders.setCompleted(false, id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func remove(_ item: ReminderItem) {
        guard canEdit else { return }
        Task {
            do { try await reminders.delete(id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func beginRename(_ item: ReminderItem) {
        guard canEdit else { return }
        renameText = item.title
        renameTarget = item
    }

    private func saveRename() {
        guard let target = renameTarget else { return }
        let title = renameText
        Task {
            do { try await reminders.rename(target, to: title) }
            catch { reminders.report(error) }
        }
    }
}

private struct AisleGroup: Identifiable {
    var aisle: GroceryAisle
    var items: [ReminderItem]
    var id: String { aisle.id }
}

#Preview("Groceries") {
    GroceriesView()
        .hubPreview()
}
