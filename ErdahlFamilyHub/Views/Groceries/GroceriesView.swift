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
                    GroceryListView(selection: $selection, subtitle: groceriesSubtitle)
                } else {
                    PantryView(selection: $selection, subtitle: pantrySubtitle)
                }
            }
            .sageBrandToolbar(title: selection == .groceries ? "Groceries" : "Pantry")
            .hubSettings()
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

/// The hero + Groceries/Pantry segmented picker, now a plain row at the top
/// of each sub-tab's own `List` instead of sitting in a fixed `VStack`
/// above it — that fixed wrapper, plus Groceries' own category tiles and
/// progress ring (also fixed), used to leave only a sliver of the screen
/// for the actual list (TestFlight 8301). Scrolling it away with the rest
/// of the content gives the list most of the screen back.
struct GroceriesSectionHeaderBar: View {
    var subtitle: String
    @Binding var selection: GroceriesSection

    var body: some View {
        VStack(spacing: 0) {
            SageScreenHeader(subtitle)
            Picker("Section", selection: $selection) {
                Text("Groceries").tag(GroceriesSection.groceries)
                Text("Pantry").tag(GroceriesSection.pantry)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 4)
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}

private struct GroceryListView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(HubSettings.self) private var settings
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(EntitlementStore.self) private var entitlements

    @Binding var selection: GroceriesSection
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
    @State private var showPaywall = false
    @State private var categoryFilter: GroceryAisle?
    @State private var pendingUndo: QuickLogUndo?
    @FocusState private var addFocused: Bool

    var body: some View {
        content
            .infoAlert($infoMessage)
            .toolbar {
                // This tab already shows its own gear (`.hubSettings()`,
                // on the parent `GroceriesView`), so a Menu here — rather
                // than two more standalone toolbar buttons — keeps the
                // trailing toolbar at 2 visible items; a 3rd+ item gets
                // collapsed by the system into a plain "…" that renders
                // blank for custom `SageToolbarIcon` labels (TestFlight
                // 8301 item 6).
                if canEdit {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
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
                        } label: {
                            SageToolbarIcon(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel("More")
                    }
                }
            }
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
            .sheet(isPresented: $showPaywall) {
                PaywallView()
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

    @ViewBuilder
    private var content: some View {
        switch reminders.access {
        case .notDetermined:
            LoadingState(title: "Waiting for Reminders")
                .overlay(alignment: .bottom) {
                    Button("Allow Reminders") {
                        Task { await reminders.prepare() }
                    }
                    .buttonStyle(.sagePrimary)
                    .padding(.horizontal, 48)
                    .padding(.bottom, 32)
                }
        case .granted:
            if !reminders.hasLoaded {
                LoadingState(title: "Loading groceries")
            } else if reminders.resolvedGroceries == nil {
                missingList
            } else {
                groceryBrowser
            }
        case .denied:
            AccessPrompt(
                title: "Reminders Access Is Off",
                systemImage: "cart",
                message: "Turn on Reminders to update Groceries.",
                access: reminders.access,
                request: { Task { await reminders.prepare() } }
            )
        case .restricted:
            AccessPrompt(
                title: "Reminders Are Restricted",
                systemImage: "cart",
                message: "Reminders are restricted on this device.",
                access: reminders.access,
                request: {}
            )
        case .writeOnly:
            AccessPrompt(
                title: "Full Reminders Access",
                systemImage: "cart",
                message: "Full access is needed to show groceries.",
                access: reminders.access,
                request: {}
            )
        }
    }

    private var missingList: some View {
        SageEmptyState(
            systemImage: "cart",
            title: "No Groceries list yet",
            caption: nil,
            tint: HubColor.sage,
            actionTitle: "Create list"
        ) {
            provision(settings.groceriesListName) { id, name in
                settings.setGroceriesList(id: id, name: name)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                .animation(.spring(response: 0.32, dampingFraction: 0.86), value: pendingUndo?.id)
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

    /// Tappable per-category tiles (interaction #2): tapping one filters
    /// `groceryList` down to just that aisle; tapping it again, or the
    /// "Show all" chip, clears it. Works alongside `search`, which narrows
    /// further within whatever `categoryFilter` already selected.
    private var categorySummaryRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ForEach(Array(categoryTiles.enumerated()), id: \.element.aisle) { index, group in
                    SageSummaryTile(
                        value: "\(group.count)",
                        label: group.aisle.title,
                        tint: Self.tileTints[index % Self.tileTints.count],
                        isSelected: categoryFilter == group.aisle,
                        accessibilityValueLabel: "Filter: \(group.count) \(group.aisle.title)",
                        action: { toggleCategoryFilter(group.aisle) }
                    )
                }
            }
            if categoryFilter != nil {
                SageClearFilterChip { categoryFilter = nil }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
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

    private var progressHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            HeroStat(value: "\(incomplete.count)", label: "left to buy", tint: HubColor.sage)
            Spacer()
            ProgressRing(progress: groceryProgress, tint: HubColor.sage)
                .frame(width: 52, height: 52)
        }
        .padding(16)
        .sageCard()
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var groceryList: some View {
        List {
            GroceriesSectionHeaderBar(subtitle: subtitle, selection: $selection)
            if !categoryTiles.isEmpty {
                categorySummaryRow
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if !incomplete.isEmpty {
                progressHeader
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if reminders.resolvedGroceries?.allowsModifications == false {
                Section {
                    Text("Read-only.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if search.isEmpty {
                Section {
                    Group {
                        if entitlements.isUnlocked(.smartSuggestions) {
                            if suggestions.isEmpty {
                                Text("Suggestions appear as you check off items you buy regularly, or mark pantry items low.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                GrocerySuggestionsCard(suggestions: suggestions, canAdd: canEdit, add: addSuggestion)
                            }
                        } else {
                            smartSuggestionsLockedRow
                        }
                    }
                    .padding(14)
                    .sageCard()
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } header: {
                    SageSectionHeader("Suggested")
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
                if aisleGroups.count > 1 {
                    Section {
                        aisleChart
                            .frame(height: 160)
                            .padding(14)
                            .sageCard()
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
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
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder
    private var completedSection: some View {
        if !completed.isEmpty {
            Section {
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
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
                            .foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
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

    private var aisleChart: some View {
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
        .accessibilityLabel("Open groceries by aisle")
    }

    private func aisleHeader(_ group: AisleGroup) -> some View {
        HStack(spacing: 8) {
            Image(systemName: group.aisle.symbolName)
                .font(.caption.weight(.bold))
                .foregroundStyle(aisleTint(group.aisle))
                .frame(width: 22, height: 22)
                .background(aisleTint(group.aisle).opacity(0.16), in: Circle())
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
    /// `GroceryPurchaseHistory`. Apple Reminders stays the source of truth;
    /// this only decides what to offer.
    private var lowPantryNames: [String] {
        reminders.pantryItems
            .filter { !$0.isCompleted && PantryTag.isLow(in: $0.notes) }
            .map(\.displayTitle)
    }

    private var smartSuggestionsLockedRow: some View {
        SagePremiumLockedRow(title: "Smart suggestions from your pantry and rebuy habits") {
            showPaywall = true
        }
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

    private func provision(_ name: String, assign: @escaping (String, String) -> Void) {
        do {
            let result = try reminders.provisionList(named: name)
            assign(result.id, result.name)
            infoMessage = result.info
            Task { await reminders.refresh() }
        } catch {
            reminders.report(error)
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
