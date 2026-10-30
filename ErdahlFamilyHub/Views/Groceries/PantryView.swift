import SwiftUI

struct InPantryBadge: View {
    var body: some View {
        Text("In pantry")
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.accentColor.opacity(0.16), in: Capsule())
            .foregroundStyle(Color.accentColor)
    }
}

struct PantryView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(HubSettings.self) private var settings

    @State private var newItem = ""
    @State private var search = ""
    @State private var showingIntake = false
    @State private var infoMessage: String?
    @FocusState private var addFocused: Bool

    var body: some View {
        content
            .navigationTitle("Pantry")
            .navigationBarTitleDisplayMode(.large)
            .infoAlert($infoMessage)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingIntake = true
                    } label: {
                        Image(systemName: "barcode.viewfinder")
                    }
                    .accessibilityLabel("Scan or photograph")
                    .disabled(!canEdit)
                }
            }
            .sheet(isPresented: $showingIntake) {
                PantryIntakeSheet()
            }
            .task { await openListIfNeeded() }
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
            .background(HubColor.canvas)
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
            if reminders.resolvedPantry?.allowsModifications == false {
                Section {
                    Text("Read-only.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            if groups.isEmpty {
                Section {
                    HubEmptyState(
                        systemImage: "archivebox",
                        message: search.isEmpty ? "Nothing stocked." : "No matches.",
                        actionTitle: search.isEmpty && canEdit ? "Add an item" : nil
                    ) {
                        addFocused = true
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } else {
                ForEach(groups) { group in
                    Section {
                        ForEach(group.items) { item in
                            PantryRow(item: item, canEdit: canEdit) {
                                useUp(item)
                            } setCategory: { category in
                                setCategory(category, item: item)
                            }
                        }
                    } header: {
                        PantrySectionHeader(aisle: group.aisle, count: group.items.count)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .hubCanvas()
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

    private var canEdit: Bool {
        reminders.resolvedPantry?.allowsModifications != false && reminders.access == .granted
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
                .foregroundStyle(Color.accentColor)
                .frame(width: 22, height: 22)
                .background(Color.accentColor.opacity(0.16), in: Circle())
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

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(item.displayTitle)
                .font(.body.weight(.semibold))
            if let quantity = PantryTag.quantityLabel(in: item.notes) {
                Text(quantity)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive, action: useUp) {
                Label("Used up", systemImage: "trash")
            }
        }
        .contextMenu {
            Button("Category: Automatic") { setCategory(nil) }
            ForEach(GroceryAisle.allCases) { aisle in
                Button(aisle.title) { setCategory(aisle) }
            }
        }
        .disabled(!canEdit)
    }
}

#Preview("Pantry") {
    NavigationStack {
        PantryView()
    }
    .hubPreview()
}
