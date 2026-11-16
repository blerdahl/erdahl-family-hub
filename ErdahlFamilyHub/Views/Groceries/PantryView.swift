import SwiftUI

struct InPantryBadge: View {
    var body: some View {
        Text("In pantry")
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(HubColor.sectionPantry.opacity(0.16), in: Capsule())
            .foregroundStyle(HubColor.sectionPantry)
    }
}

struct PantryLowBadge: View {
    var body: some View {
        Text("Low")
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(HubColor.ochre.opacity(0.16), in: Capsule())
            .foregroundStyle(HubColor.ochre)
    }
}

/// Shows how urgent a pantry item’s use-by date is. Red once it has passed,
/// orange within two days, otherwise a neutral date label.
struct UseByChip: View {
    var date: Date

    var body: some View {
        Text(label)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(0.16), in: Capsule())
            .foregroundStyle(tint)
    }

    private var status: UseByStatus {
        UseByStatus.evaluate(date)
    }

    private var label: String {
        status == .expired ? "Expired" : "Use by \(dateText)"
    }

    private var dateText: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "today" }
        if calendar.isDateInTomorrow(date) { return "tomorrow" }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    private var tint: Color {
        switch status {
        case .expired: return .red
        case .soon: return HubColor.ochre
        case .ok: return .secondary
        }
    }
}

struct PantryView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(HubSettings.self) private var settings
    @Environment(EntitlementStore.self) private var entitlements

    var subtitle: String

    @State private var newItem = ""
    @State private var search = ""
    @State private var showingIntake = false
    @State private var infoMessage: String?
    @State private var customDateTarget: ReminderItem?
    @State private var mealIdeas: [MealIdea] = []
    @State private var mealIdeaSource: MealIdeaSource = .builtIn
    @State private var mealIdeasLoading = false
    @State private var restockSuggestions: [PantryRestockSuggestion] = []
    @State private var restockSource: PantryRestockSource = .builtIn
    @State private var restockLoading = false
    @State private var showPaywall = false
    @FocusState private var addFocused: Bool

    var body: some View {
        content
            .infoAlert($infoMessage)
            .toolbar {
                ToolbarItem(id: "pantry.scan", placement: .topBarTrailing) {
                    Button {
                        showingIntake = true
                    } label: {
                        SageToolbarIcon(systemName: "barcode.viewfinder")
                    }
                    .accessibilityLabel("Scan or photograph")
                    .disabled(!canEdit)
                }
            }
            .hubSettings()
            .sheet(isPresented: $showingIntake) {
                PantryIntakeSheet()
            }
            .sheet(item: $customDateTarget) { item in
                UseByDateSheet(
                    initialDate: item.dueDate ?? Date(),
                    onSave: { date in setUseBy(date, item: item) },
                    onClear: item.dueDate != nil ? { setUseBy(nil, item: item) } : nil
                )
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView()
            }
            .task { await openListIfNeeded() }
            .task(id: mealIdeaKey) { await loadMealIdeas() }
            .task(id: restockKey) { await loadRestockSuggestions() }
    }

    @ViewBuilder
    private var content: some View {
        switch reminders.access {
        case .notDetermined:
            LoadingState(title: "Waiting for Reminders")
        case .granted:
            if !reminders.hasLoaded && reminders.pantryItems.isEmpty && reminders.resolvedPantry == nil {
                LoadingState(title: "Loading pantry")
            } else {
                pantryBrowser
            }
        case .denied:
            AccessPrompt(
                title: "Reminders Access Is Off",
                systemImage: "archivebox",
                message: "Turn on Reminders to update Pantry.",
                access: reminders.access,
                request: { Task { await reminders.prepare() } }
            )
        case .restricted:
            AccessPrompt(
                title: "Reminders Are Restricted",
                systemImage: "archivebox",
                message: "Reminders are restricted on this device.",
                access: reminders.access,
                request: {}
            )
        case .writeOnly:
            AccessPrompt(
                title: "Full Reminders Access",
                systemImage: "archivebox",
                message: "Full access is needed to show the pantry.",
                access: reminders.access,
                request: {}
            )
        }
    }

    private var pantryBrowser: some View {
        pantryList
            .background(HubBackground())
            .searchable(text: $search, prompt: "Search")
            .refreshable { await reminders.refresh() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if canEdit {
                    addBar
                }
            }
    }

    private var pantryList: some View {
        List {
            SageScreenHeader(subtitle)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            if reminders.resolvedPantry?.allowsModifications == false {
                Section {
                    Text("Read-only.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            if groups.isEmpty {
                Section {
                    SageEmptyState(
                        systemImage: "archivebox",
                        title: search.isEmpty ? "Nothing stocked" : "No matches",
                        caption: search.isEmpty ? "Add an item below to start tracking your pantry." : nil,
                        tint: HubColor.moss,
                        actionTitle: search.isEmpty && canEdit ? "Add an item" : nil
                    ) {
                        addFocused = true
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } else {
                Section {
                    Group {
                        if entitlements.isUnlocked(.smartSuggestions) {
                            PantryRestockCard(
                                suggestions: restockSuggestions,
                                source: restockSource,
                                isLoading: restockLoading,
                                canAddGroceries: canAddToGroceries,
                                alreadyOnGroceryList: isOnGroceryList,
                                add: addRestockSuggestion
                            )
                        } else {
                            smartSuggestionsLockedRow(title: "Restock soon, picked for you")
                        }
                    }
                    .padding(14)
                    .sageCard()
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } header: {
                    SageSectionHeader("Restock soon")
                }
                Section {
                    Group {
                        if entitlements.isUnlocked(.smartSuggestions) {
                            MealIdeasCard(
                                ideas: mealIdeas,
                                source: mealIdeaSource,
                                isLoading: mealIdeasLoading,
                                canAddGroceries: canAddToGroceries,
                                addMissing: addMissingToGroceries
                            )
                        } else {
                            smartSuggestionsLockedRow(title: "Meal ideas from what's on hand")
                        }
                    }
                    .padding(14)
                    .sageCard()
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } header: {
                    SageSectionHeader("Meal ideas")
                }
                if !useSoonItems.isEmpty {
                    Section {
                        ForEach(useSoonItems) { item in
                            pantryRow(item)
                        }
                    } header: {
                        SageSectionHeader("Use soon")
                    }
                }
                ForEach(groups) { group in
                    Section {
                        ForEach(group.items) { item in
                            pantryRow(item)
                        }
                    } header: {
                        PantrySectionHeader(aisle: group.aisle, count: group.items.count)
                    }
                }
            }
            SageBottomSpacer()
        }
        .listStyle(.insetGrouped)
        .hubCanvas()
        .hubReadableWidth()
        .scrollDismissesKeyboard(.interactively)
    }

    private var addBar: some View {
        HStack(spacing: 12) {
            TextField("Add an item", text: $newItem)
                .textFieldStyle(.plain)
                .focused($addFocused)
                .submitLabel(.done)
                .onSubmit(addItem)
            Button(action: addItem) {
                Image(systemName: "plus.circle.fill")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
            }
            .disabled(newItem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Add item")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    private func smartSuggestionsLockedRow(title: String) -> some View {
        SagePremiumLockedRow(title: title) {
            showPaywall = true
        }
    }

    private func pantryRow(_ item: ReminderItem) -> some View {
        PantryRow(item: item, canEdit: canEdit) {
            useUp(item)
        } setCategory: { category in
            setCategory(category, item: item)
        } markLow: {
            markRunningLow(item)
        } setUseBy: { date in
            setUseBy(date, item: item)
        } pickCustomDate: {
            customDateTarget = item
        }
    }

    private var canEdit: Bool {
        reminders.resolvedPantry?.allowsModifications != false && reminders.access == .granted
    }

    private var canAddToGroceries: Bool {
        reminders.resolvedGroceries?.allowsModifications == true
    }

    /// Changes when the active pantry items or their use-by dates change, so
    /// the meal-idea generation reruns only when it actually matters.
    private var mealIdeaKey: String {
        reminders.pantryItems
            .filter { !$0.isCompleted }
            .map { "\($0.id)|\($0.dueDate?.timeIntervalSinceReferenceDate ?? 0)" }
            .sorted()
            .joined(separator: ",")
    }

    /// Changes when the active pantry items, their use-by dates, or their
    /// low flag change, so the restock-suggestion generation reruns only
    /// when it actually matters.
    private var restockKey: String {
        reminders.pantryItems
            .filter { !$0.isCompleted }
            .map { "\($0.id)|\($0.dueDate?.timeIntervalSinceReferenceDate ?? 0)|\(PantryTag.isLow(in: $0.notes))" }
            .sorted()
            .joined(separator: ",")
    }

    /// Expired or due within two days, soonest first.
    private var useSoonItems: [ReminderItem] {
        filtered
            .filter { item in
                guard let dueDate = item.dueDate else { return false }
                return UseByStatus.evaluate(dueDate) != .ok
            }
            .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
    }

    private var groups: [PantryGroup] {
        let grouped = Dictionary(grouping: filtered, by: category(for:))
        return GroceryAisle.allCases.compactMap { aisle in
            guard let items = grouped[aisle], !items.isEmpty else { return nil }
            let sorted = items.sorted {
                $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending
            }
            return PantryGroup(aisle: aisle, items: sorted)
        }
    }

    private var filtered: [ReminderItem] {
        let items = reminders.pantryItems.filter { !$0.isCompleted }
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return items }
        return items.filter { item in
            item.displayTitle.localizedStandardContains(query)
                || item.notes.localizedStandardContains(query)
                || category(for: item).title.localizedStandardContains(query)
        }
    }

    private func category(for item: ReminderItem) -> GroceryAisle {
        if let stored = PantryTag.category(in: item.notes) {
            return stored
        }
        return AisleClassifier.classify(item.displayTitle)
    }

    private func addItem() {
        let title = newItem
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Task {
            do {
                _ = try await reminders.addPantryItems([title])
                newItem = ""
            } catch {
                reminders.report(error)
            }
        }
    }

    private func useUp(_ item: ReminderItem) {
        guard canEdit else { return }
        Haptics.tap()
        Task {
            do { try await reminders.delete(id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func setCategory(_ category: GroceryAisle?, item: ReminderItem) {
        guard canEdit else { return }
        Task {
            do { try await reminders.setPantryCategory(category, id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func markRunningLow(_ item: ReminderItem) {
        guard canEdit else { return }
        Haptics.tap()
        Task {
            do {
                let result = try await reminders.markPantryItemRunningLow(item)
                infoMessage = result.message
            } catch {
                reminders.report(error)
            }
        }
    }

    private func setUseBy(_ date: Date?, item: ReminderItem) {
        guard canEdit else { return }
        Task {
            do { try await reminders.setPantryUseBy(date, id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func loadMealIdeas() async {
        guard entitlements.isUnlocked(.smartSuggestions), !mealIdeaKey.isEmpty else {
            mealIdeas = []
            return
        }
        mealIdeasLoading = true
        let result = await MealIdeaSuggestions.make(pantryItems: reminders.pantryItems)
        guard !Task.isCancelled else { return }
        mealIdeas = result.ideas
        mealIdeaSource = result.source
        mealIdeasLoading = false
    }

    private func addMissingToGroceries(_ idea: MealIdea) {
        guard canAddToGroceries else { return }
        let additions = idea.missingIngredients.map { GroceryAddition(title: $0, notes: "") }
        guard !additions.isEmpty else { return }
        Task {
            do {
                let result = try await reminders.addGroceries(additions)
                infoMessage = result.message
            } catch {
                reminders.report(error)
            }
        }
    }

    private func loadRestockSuggestions() async {
        guard entitlements.isUnlocked(.smartSuggestions), !restockKey.isEmpty else {
            restockSuggestions = []
            return
        }
        restockLoading = true
        let result = await PantryRestockSuggestions.make(pantryItems: reminders.pantryItems)
        guard !Task.isCancelled else { return }
        restockSuggestions = result.suggestions
        restockSource = result.source
        restockLoading = false
    }

    private func isOnGroceryList(_ name: String) -> Bool {
        let key = PantryName.matchKey(name)
        guard !key.isEmpty else { return false }
        return reminders.groceryItems.contains { !$0.isCompleted && PantryName.matchKey($0.displayTitle) == key }
    }

    private func addRestockSuggestion(_ suggestion: PantryRestockSuggestion) {
        guard canAddToGroceries else { return }
        Task {
            do {
                let result = try await reminders.addGroceries([GroceryAddition(title: suggestion.name, notes: "")])
                infoMessage = result.message
            } catch {
                reminders.report(error)
            }
        }
    }

    private func openListIfNeeded() async {
        await reminders.prepare()
        guard reminders.access == .granted else { return }
        guard reminders.resolvedPantry == nil else { return }
        do {
            let result = try reminders.provisionList(named: settings.pantryListName)
            settings.setPantryList(id: result.id, name: result.name)
            infoMessage = result.info
            await reminders.refresh()
        } catch {
            reminders.report(error)
        }
    }
}

private struct PantryGroup: Identifiable {
    var aisle: GroceryAisle
    var items: [ReminderItem]
    var id: String { aisle.id }
}

private struct PantrySectionHeader: View {
    var aisle: GroceryAisle
    var count: Int

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: aisle.symbolName)
                .font(.caption.weight(.bold))
                .foregroundStyle(HubColor.sectionPantry)
                .frame(width: 22, height: 22)
                .background(HubColor.sectionPantry.opacity(0.16), in: Circle())
                .accessibilityHidden(true)
            Text(aisle.title)
            Text("\(count)")
                .foregroundStyle(.secondary)
        }
        .font(.subheadline.weight(.semibold))
        .textCase(nil)
    }
}

private struct PantryRow: View {
    var item: ReminderItem
    var canEdit: Bool
    var useUp: () -> Void
    var setCategory: (GroceryAisle?) -> Void
    var markLow: () -> Void
    var setUseBy: (Date?) -> Void
    var pickCustomDate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(item.displayTitle)
                .font(.body.weight(.semibold))
            if let quantity = PantryTag.quantityLabel(in: item.notes) {
                Text(quantity)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                if PantryTag.isLow(in: item.notes) {
                    PantryLowBadge()
                }
                if let dueDate = item.dueDate {
                    UseByChip(date: dueDate)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button(action: markLow) {
                Label("Running low", systemImage: "cart.badge.plus")
            }
            .tint(HubColor.ochre)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive, action: useUp) {
                Label("Used up", systemImage: "trash")
            }
        }
        .contextMenu {
            Button("Running low", systemImage: "cart.badge.plus", action: markLow)
            Divider()
            Button("Category: Automatic") { setCategory(nil) }
            ForEach(GroceryAisle.allCases) { aisle in
                Button(aisle.title) { setCategory(aisle) }
            }
            Divider()
            Menu("Use by") {
                Button("In 3 days") { setUseBy(daysFromNow(3)) }
                Button("In 1 week") { setUseBy(daysFromNow(7)) }
                Button("In 2 weeks") { setUseBy(daysFromNow(14)) }
                Button("Custom date…", action: pickCustomDate)
                if item.dueDate != nil {
                    Button("Clear use-by date", role: .destructive) { setUseBy(nil) }
                }
            }
        }
        .disabled(!canEdit)
    }

    private func daysFromNow(_ days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date()
    }
}

private struct UseByDateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    var onSave: (Date) -> Void
    var onClear: (() -> Void)?

    init(initialDate: Date, onSave: @escaping (Date) -> Void, onClear: (() -> Void)?) {
        _date = State(initialValue: initialDate)
        self.onSave = onSave
        self.onClear = onClear
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Use by", selection: $date, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                if let onClear {
                    Button("Clear use-by date", role: .destructive) {
                        onClear()
                        dismiss()
                    }
                }
            }
            .navigationTitle("Use By Date")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(date)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview("Pantry") {
    NavigationStack {
        PantryView(subtitle: "Pantry looking good")
    }
    .hubPreview()
}
