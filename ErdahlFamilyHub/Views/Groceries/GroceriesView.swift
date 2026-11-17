import Charts
import SwiftUI

/// Which half of the merged Groceries tab is showing. Persisted so the tab
/// reopens on whichever side was last used.
enum GroceriesSection: String {
    case groceries
    case pantry
}

struct GroceriesView: View {
    @AppStorage("groceriesSectionSelection") private var selection: GroceriesSection = .groceries
    @Environment(ReminderStore.self) private var reminders

    var body: some View {
        NavigationStack {
            Group {
                if selection == .groceries {
                    GroceryListView(subtitle: groceriesSubtitle)
                } else {
                    PantryView(subtitle: pantrySubtitle)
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
            .sageBrandToolbar(title: selection == .groceries ? "Groceries" : "Pantry")
        }
    }

    /// Open grocery items left to buy — the same count `GroceryListView`'s
    /// own `incomplete` already derives, read here too so the header above
    /// it can show a one-line status without that private state leaking out.
    private var groceriesSubtitle: String {
        let count = reminders.groceryItems.filter { !$0.isCompleted }.count
        if count == 0 { return "All stocked up" }
        return count == 1 ? "1 item to get" : "\(count) items to get"
    }

    /// Pantry items that are expired or due within two days — mirrors
    /// `PantryView`'s own `useSoonItems` filter.
    private var pantrySubtitle: String {
        let soon = reminders.pantryItems.filter { item in
            !item.isCompleted && item.dueDate.map { UseByStatus.evaluate($0) != .ok } == true
        }.count
        if soon == 0 { return "Pantry looking good" }
        return soon == 1 ? "1 item to use soon" : "\(soon) items to use soon"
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
    @Binding var selection: GroceriesSection

    var body: some View {
        segmentedPicker
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
            .overlay(alignment: .bottom) { Divider() }
    }

    @ViewBuilder
    private var segmentedPicker: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Picker("Section", selection: $selection) {
                Text("Groceries").tag(GroceriesSection.groceries)
                Text("Pantry").tag(GroceriesSection.pantry)
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("groceries.segment")
        } else {
            Picker("Section", selection: $selection) {
                Text("Groceries").tag(GroceriesSection.groceries)
                Text("Pantry").tag(GroceriesSection.pantry)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("groceries.segment")
        }
    }
}

private struct GroceryListView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(MealPlanStore.self) private var mealPlanStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var subtitle: String

    @State private var newItem = ""
    @State private var search = ""
    @State private var showCompleted = false
    @State private var showingRecipe = false
    @State private var recipeMessage: String?
    @State private var renameTarget: ReminderItem?
    @State private var renameText = ""
    @State private var confirmClear = false
    @State private var infoMessage: String?
    @State private var showingStoreMode = false
    @State private var showingInsights = false
    @State private var showingMealPlanner = false
    @State private var categoryFilter: GroceryAisle?
    @State private var pendingUndo: QuickLogUndo?
    @State private var showingNewList = false
    @State private var customListRenameTarget: HouseholdListDefinition?
    @State private var customListDeleteTarget: HouseholdListDefinition?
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
                            Label("View Insights", systemImage: "chart.pie.fill")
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
            .sheet(isPresented: $showingRecipe, onDismiss: {
                if let recipeMessage {
                    infoMessage = recipeMessage
                    self.recipeMessage = nil
                }
            }) {
                RecipeImportSheet { message in
                    recipeMessage = message
                }
            }
            .fullScreenCover(isPresented: $showingStoreMode) {
                StoreModeView()
            }
            .sheet(isPresented: $showingMealPlanner) {
                MealPlannerSheet(week: mealPlanStore.week(containing: Date()))
            }
            .sheet(isPresented: $showingNewList) {
                CustomListEditorSheet(editing: nil)
            }
            .sheet(item: $customListRenameTarget) { target in
                CustomListEditorSheet(editing: target)
            }
            .confirmationDialog(
                "Delete “\(customListDeleteTarget?.name ?? "")”?",
                isPresented: customListDeletePresented,
                titleVisibility: .visible
            ) {
                Button("Delete List", role: .destructive) { deleteCustomList() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Its items will be removed from BrightDoor. This cannot be undone.")
            }
            .sheet(isPresented: $showingInsights) {
                GroceriesInsightsSheet(
                    incompleteCount: incomplete.count,
                    progress: groceryProgress,
                    aisleGroups: aisleGroups,
                    aisleTint: aisleTint,
                    suggestions: suggestions,
                    canEdit: canEdit,
                    addSuggestion: addSuggestion
                )
            }
            .onAppear {
                Task { await reminders.prepare() }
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
                .hubAnimation(.spring(response: 0.32, dampingFraction: 0.86), value: pendingUndo?.id)
            }
    }

    /// Top 3 categories by open-item count, amber/sage/mauve — always
    /// computed from every open item regardless of `categoryFilter` or
    /// `search`, so tapping one tile (or typing a search) never makes
    /// another tile disappear out from under the user.
    private var categoryTiles: [(aisle: GroceryAisle, count: Int)] {
        let grouped = Dictionary(grouping: reminders.groceryItems.filter { !$0.isCompleted }, by: \.aisle)
        let groups = GroceryAisle.allCases.compactMap { aisle -> (aisle: GroceryAisle, count: Int)? in
            guard let items = grouped[aisle], !items.isEmpty else { return nil }
            return (aisle, items.count)
        }
        return Array(groups.sorted { $0.count > $1.count }.prefix(3))
    }

    private static let tileTints: [Color] = [HubColor.amber, HubColor.sage, HubColor.plum]

    /// One-line horizontally-scrolling stand-in (TestFlight 11501) for the
    /// per-category tiles, the "left to buy" hero stat/progress ring, the
    /// aisle donut chart, and the Suggested card, which together used to
    /// leave only a sliver of the screen for the actual list. The per-aisle
    /// chips keep their old tap-to-filter behavior (interaction #2); the
    /// "left to buy" stat and the trailing "Insights" chip both open
    /// `GroceriesInsightsSheet`, where the chart/ring/suggestions moved.
    private var groceriesSummaryChipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                SageSummaryChip(value: "\(incomplete.count)", label: "left", tint: HubColor.sage) {
                    showingInsights = true
                }
                .accessibilityIdentifier("groceries.summary.left")
                ForEach(Array(categoryTiles.enumerated()), id: \.element.aisle) { index, group in
                    SageSummaryChip(
                        value: "\(group.count)",
                        label: group.aisle.title,
                        tint: Self.tileTints[index % Self.tileTints.count],
                        isSelected: categoryFilter == group.aisle
                    ) {
                        toggleCategoryFilter(group.aisle)
                    }
                }
                if categoryFilter != nil {
                    SageClearFilterChip { categoryFilter = nil }
                }
                SageSummaryChip(systemImage: "chart.pie.fill", label: "Insights", tint: HubColor.sage) {
                    showingInsights = true
                }
                .accessibilityIdentifier("groceries.insightsButton")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
        .accessibilityIdentifier("groceries.summary")
    }

    private func toggleCategoryFilter(_ aisle: GroceryAisle) {
        categoryFilter = (categoryFilter == aisle) ? nil : aisle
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
            SageScreenHeader(subtitle)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            if !incomplete.isEmpty {
                groceriesSummaryChipRow
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Section {
                MealPlanWeekCard(week: mealPlanStore.week(containing: Date())) {
                    showingMealPlanner = true
                }
                .padding(14)
                .sageCard()
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            customListsSection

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
        .hubCanvas()
        .sageTabBarClearance()
        .hubReadableWidth()
        .scrollDismissesKeyboard(.interactively)
    }

    /// Ben and Jordyn's own lists on top of the five built-in buckets —
    /// Costco, Target, Packing, etc. (see `HouseholdListDefinition`). Always
    /// shown, even with zero lists, so "New list" stays discoverable rather
    /// than hidden behind an empty section that never renders.
    private var customListsSection: some View {
        Section {
            ForEach(reminders.customLists) { list in
                NavigationLink {
                    CustomListDetailView(list: list)
                } label: {
                    customListRow(list)
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        customListDeleteTarget = list
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    Button {
                        customListRenameTarget = list
                    } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                    .tint(HubColor.sage)
                }
                .contextMenu {
                    Button("Rename", systemImage: "pencil") { customListRenameTarget = list }
                    Button("Delete", systemImage: "trash", role: .destructive) { customListDeleteTarget = list }
                }
            }
            Button {
                showingNewList = true
            } label: {
                Label("New list", systemImage: "plus.circle.fill")
            }
            .foregroundStyle(HubColor.sage)
            .accessibilityIdentifier("customlists.new")
            if reminders.customLists.isEmpty {
                Text("Make your own list — Costco, Target, Packing — on top of Groceries and Pantry.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            SageSectionHeader("Your lists")
        }
    }

    private func customListRow(_ list: HouseholdListDefinition) -> some View {
        HStack(spacing: 12) {
            Image(systemName: list.icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HubColor.sage)
                .frame(width: 30, height: 30)
                .background(HubColor.sage.opacity(0.16), in: Circle())
            Text(list.name)
                .foregroundStyle(.primary)
            Spacer()
            let count = reminders.openCustomListItemCount(listID: list.id)
            if count > 0 {
                Text("\(count)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var customListDeletePresented: Binding<Bool> {
        Binding(
            get: { customListDeleteTarget != nil },
            set: { if !$0 { customListDeleteTarget = nil } }
        )
    }

    private func deleteCustomList() {
        guard let target = customListDeleteTarget else { return }
        Task {
            do { try await reminders.deleteCustomList(id: target.id) }
            catch { reminders.report(error) }
        }
    }

    @ViewBuilder
    private var completedSection: some View {
        if !completed.isEmpty {
            Section {
                Button {
                    hubWithAnimation(.spring(response: 0.32, dampingFraction: 0.86), reduceMotion: reduceMotion) {
                        showCompleted.toggle()
                    }
                } label: {
                    HStack {
                        Text("Completed")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("\(completed.count)")
                            .foregroundStyle(.secondary)
                        Image(systemName: showCompleted ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HubColor.textTertiary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityValue(showCompleted ? "Expanded" : "Collapsed")
                .accessibilityHint(showCompleted ? "Hides completed items" : "Shows completed items")
                if showCompleted {
                    ForEach(completed) { item in
                        row(item, showsAisle: false)
                    }
                }
                Button("Clear", role: .destructive) { confirmClear = true }
                    .disabled(!canEdit)
            }
        }
    }

    private func aisleHeader(_ group: AisleGroup) -> some View {
        HStack(spacing: 8) {
            Image(systemName: group.aisle.symbolName)
                .font(.caption.weight(.bold))
                .foregroundStyle(aisleTint(group.aisle))
                .frame(width: 22, height: 22)
                .background(aisleTint(group.aisle).opacity(0.16), in: Circle())
                .accessibilityHidden(true)
            Text(group.aisle.title)
            Text("\(group.items.count)")
                .foregroundStyle(.secondary)
        }
        .font(.subheadline.weight(.semibold))
        .textCase(nil)
    }

    private func row(_ item: ReminderItem, showsAisle: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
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
                        .strikethrough(item.isCompleted, color: .secondary)
                        .foregroundStyle(item.isCompleted ? Color.secondary : Color.primary)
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
            }
            .buttonStyle(.plain)

            if let person = item.assignee {
                PersonMark(person: person)
            }
        }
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
                Image(systemName: "plus.circle.fill")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
            }
            .disabled(newItem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Add item")
            .accessibilityIdentifier("grocery-add-button")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider() }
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

    private var groceryProgress: Double {
        let total = filtered.count
        guard total > 0 else { return 0 }
        return Double(completed.count) / Double(total)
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
        switch aisle {
        case .produce:
            return Color.accentColor
        case .meat:
            return Color("HubHoney")
        case .dairy:
            return HubColor.ben
        case .bakery:
            return HubColor.ochre
        case .pantry:
            return HubColor.clay
        case .frozen:
            return HubColor.dustyBlue
        case .beverages:
            return HubColor.jordyn
        case .household:
            return Color.accentColor.opacity(0.75)
        case .baby:
            return HubColor.jordyn.opacity(0.85)
        case .other:
            return Color.secondary
        }
    }

    private var renamePresented: Binding<Bool> {
        Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )
    }

    private func addItem() {
        let title = newItem
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Task {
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

/// "Left to buy"/progress ring, the aisle breakdown donut, and the
/// Suggested card — all previously fixed rows at the top of the Groceries
/// list (TestFlight 8301's original "only a sliver for the list" problem,
/// then 11501's follow-up to collapse them further) — now live here, a
/// sheet opened from `groceriesSummaryChipRow` or the "…" toolbar menu
/// instead of always-visible real estate above the list.
private struct GroceriesInsightsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(EntitlementStore.self) private var entitlements
    @State private var showPaywall = false

    var incompleteCount: Int
    var progress: Double
    var aisleGroups: [AisleGroup]
    var aisleTint: (GroceryAisle) -> Color
    var suggestions: [GrocerySuggestion]
    var canEdit: Bool
    var addSuggestion: (GrocerySuggestion) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(alignment: .center, spacing: 12) {
                        HeroStat(value: "\(incompleteCount)", label: "left to buy", tint: HubColor.sage)
                        Spacer()
                        ProgressRing(progress: progress, tint: HubColor.sage)
                            .frame(width: 52, height: 52)
                    }
                    .padding(.vertical, 6)
                }
                if aisleGroups.count > 1 {
                    Section {
                        Chart(aisleGroups) { group in
                            SectorMark(
                                angle: .value("Items", group.items.count),
                                innerRadius: .ratio(0.62),
                                angularInset: 2
                            )
                            .foregroundStyle(aisleTint(group.aisle))
                            .cornerRadius(4)
                        }
                        .chartLegend(.hidden)
                        .frame(height: 160)
                        .accessibilityLabel("Open groceries by aisle")
                    } header: {
                        SageSectionHeader("By aisle")
                    }
                }
                Section {
                    if entitlements.isUnlocked(.smartSuggestions) {
                        if suggestions.isEmpty {
                            Text("Suggestions appear as you check off items you buy regularly, or mark pantry items low.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            GrocerySuggestionsCard(suggestions: suggestions, canAdd: canEdit, add: addSuggestion)
                        }
                    } else {
                        SagePremiumLockedRow(title: "Smart suggestions from your pantry and rebuy habits") {
                            showPaywall = true
                        }
                    }
                } header: {
                    SageSectionHeader("Suggested")
                }
            }
            .listStyle(.insetGrouped)
            .hubCanvas()
            .navigationTitle("Insights")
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
        }
    }
}

#Preview("Groceries") {
    GroceriesView()
        .hubPreview()
}
