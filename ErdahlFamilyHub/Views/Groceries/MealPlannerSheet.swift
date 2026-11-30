import SwiftUI

/// One day's planner row, carrying its index so `MealPlannerSheet` can write
/// the edited day back into the right slot — mirrors `PantryView`'s own
/// `customDateTarget: ReminderItem?` + `.sheet(item:)` pattern.
private struct DayEditTarget: Identifiable {
    var id: TimeInterval { day.date.timeIntervalSinceReferenceDate }
    var index: Int
    var day: MealPlanDay
}

/// The weekly dinner planner — a day-by-day list opened from
/// `MealPlanWeekCard`. Picking a meal idea or adding missing ingredients
/// (`.smartSuggestions`) is Premium; typing a custom dinner for any day is
/// always free.
struct MealPlannerSheet: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(MealPlanStore.self) private var mealPlanStore
    @Environment(\.dismiss) private var dismiss

    @State private var week: MealPlanWeek
    @State private var editingDay: DayEditTarget?
    @State private var mealIdeas: [MealIdea] = []
    @State private var mealIdeaSource: MealIdeaSource = .builtIn
    @State private var mealIdeasLoading = false
    @State private var showingAddMissing = false
    @State private var showPaywall = false
    @State private var infoMessage: String?

    init(week: MealPlanWeek) {
        _week = State(initialValue: week)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(week.days.indices, id: \.self) { index in
                        dayRow(index)
                    }
                } footer: {
                    Text("Tap a day to plan dinner.")
                }
                if plannedCount > 0 {
                    Section {
                        Button {
                            // Adding missing ingredients is a Premium smart
                            // suggestion; typing dinners stays free.
                            if entitlements.isUnlocked(.smartSuggestions) {
                                showingAddMissing = true
                            } else {
                                showPaywall = true
                            }
                        } label: {
                            Label("Add missing ingredients to Groceries", systemImage: "cart.badge.plus")
                        }
                        .disabled(!canAddToGroceries)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .hubCanvas()
            .navigationTitle("This Week's Dinners")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .infoAlert($infoMessage)
            .task(id: mealIdeaKey) { await loadMealIdeas() }
            .sheet(item: $editingDay) { target in
                MealPlanDayEditorSheet(
                    day: target.day,
                    mealIdeas: mealIdeas,
                    mealIdeaSource: mealIdeaSource,
                    mealIdeasLoading: mealIdeasLoading,
                    canUseSmartSuggestions: entitlements.isUnlocked(.smartSuggestions),
                    onUpgrade: { showPaywall = true },
                    onSave: { day in
                        week.days[target.index] = day
                        Task { await mealPlanStore.save(week) }
                    }
                )
            }
            .sheet(isPresented: $showingAddMissing) {
                AddMissingIngredientsSheet(week: week) { message in
                    infoMessage = message
                }
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView()
            }
        }
    }

    private func dayRow(_ index: Int) -> some View {
        let day = week.days[index]
        return Button {
            editingDay = DayEditTarget(index: index, day: day)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(dayLabel(day.date))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Text(day.dinner?.title.nilIfBlank ?? "Not planned")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(day.dinner?.title.nilIfBlank == nil ? Color.secondary : Color.primary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HubColor.textTertiary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mealplan-day-\(index)")
    }

    private func dayLabel(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    private var plannedCount: Int {
        week.days.filter { $0.dinner?.title.nilIfBlank != nil }.count
    }

    private var canAddToGroceries: Bool {
        reminders.resolvedGroceries?.allowsModifications == true
    }

    /// Changes only when the active pantry items or their use-by dates
    /// change — mirrors `PantryView.mealIdeaKey` so the planner's own meal
    /// ideas regenerate on the same cadence as Pantry's.
    private var mealIdeaKey: String {
        reminders.pantryItems
            .filter { !$0.isCompleted }
            .map { "\($0.id)|\($0.dueDate?.timeIntervalSinceReferenceDate ?? 0)" }
            .sorted()
            .joined(separator: ",")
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
}

/// Plan (or clear) one day's dinner: a free-typed title and ingredients, or
/// a tap on a suggested meal idea to fill both in at once.
struct MealPlanDayEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var ingredientsText: String
    @State private var sourceName: String?

    private let dayDate: Date
    private let mealIdeas: [MealIdea]
    private let mealIdeaSource: MealIdeaSource
    private let mealIdeasLoading: Bool
    private let canUseSmartSuggestions: Bool
    private let onUpgrade: () -> Void
    private let onSave: (MealPlanDay) -> Void

    init(
        day: MealPlanDay,
        mealIdeas: [MealIdea],
        mealIdeaSource: MealIdeaSource,
        mealIdeasLoading: Bool,
        canUseSmartSuggestions: Bool,
        onUpgrade: @escaping () -> Void,
        onSave: @escaping (MealPlanDay) -> Void
    ) {
        dayDate = day.date
        self.mealIdeas = mealIdeas
        self.mealIdeaSource = mealIdeaSource
        self.mealIdeasLoading = mealIdeasLoading
        self.canUseSmartSuggestions = canUseSmartSuggestions
        self.onUpgrade = onUpgrade
        self.onSave = onSave
        _title = State(initialValue: day.dinner?.title ?? "")
        _ingredientsText = State(initialValue: (day.dinner?.ingredients ?? []).joined(separator: "\n"))
        _sourceName = State(initialValue: day.dinner?.sourceName)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Dinner", text: $title)
                } header: {
                    Text(dayDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                }
                Section {
                    TextEditor(text: $ingredientsText)
                        .frame(minHeight: 100)
                } header: {
                    Text("Ingredients")
                } footer: {
                    Text("One per line. Optional — used for \"Add missing ingredients.\"")
                }
                Section {
                    mealIdeasContent
                } header: {
                    Text("Meal ideas")
                }
                if !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Section {
                        Button("Clear dinner", role: .destructive) {
                            title = ""
                            ingredientsText = ""
                            sourceName = nil
                        }
                    }
                }
            }
            .navigationTitle("Plan Dinner")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                }
            }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder
    private var mealIdeasContent: some View {
        if canUseSmartSuggestions {
            if mealIdeasLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Thinking of meals…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else if mealIdeas.isEmpty {
                Text("Add a few pantry items to see meal ideas.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(mealIdeas) { idea in
                    Button {
                        apply(idea)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(idea.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            if !idea.usedIngredients.isEmpty {
                                Text("Uses \(idea.usedIngredients.joined(separator: ", "))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        } else {
            SagePremiumLockedRow(title: "Meal ideas from what's on hand") {
                onUpgrade()
            }
        }
    }

    private func apply(_ idea: MealIdea) {
        title = idea.name
        ingredientsText = (idea.usedIngredients + idea.missingIngredients).joined(separator: "\n")
        sourceName = idea.name
    }

    private func save() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let ingredients = ingredientsText
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let dinner: PlannedDinner? = trimmedTitle.isEmpty
            ? nil
            : PlannedDinner(title: trimmedTitle, ingredients: ingredients, sourceName: sourceName)
        onSave(MealPlanDay(date: dayDate, dinner: dinner))
        dismiss()
    }
}

private struct MealPlanIngredientDraft: Identifiable, Equatable {
    var id = UUID()
    var text: String
    var include: Bool
    var inPantry: Bool
    var alreadyOnList: Bool
}

/// Confirm screen for adding every missing ingredient across the week's
/// planned dinners to Groceries — reuses `MealPlanGroceries.groceryPlan`
/// (itself `GroceryIntake.plan`, the same matching `RecipeImportSheet` uses)
/// so pantry/list coverage is computed identically everywhere in the app.
struct AddMissingIngredientsSheet: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(\.dismiss) private var dismiss

    var week: MealPlanWeek
    var onFinished: (String) -> Void

    @State private var lines: [MealPlanIngredientDraft] = []
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            List {
                if lines.isEmpty {
                    Section {
                        Text("No ingredients listed for this week's dinners yet.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        ForEach($lines) { $line in
                            ingredientRow($line)
                        }
                    } header: {
                        Text("From this week's dinners")
                    } footer: {
                        Text("Ingredients already in your pantry or on the list are unchecked by default.")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .hubCanvas()
            .navigationTitle("Add Missing Ingredients")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(addTitle) {
                    Task { await addSelected() }
                }
                .buttonStyle(.borderedProminent)
                .padding()
                .disabled(selectedCount == 0 || isWorking)
            }
            .onAppear(perform: load)
        }
    }

    private func ingredientRow(_ line: Binding<MealPlanIngredientDraft>) -> some View {
        HStack(spacing: 12) {
            Button {
                line.wrappedValue.include.toggle()
            } label: {
                Image(systemName: line.wrappedValue.include ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(line.wrappedValue.include ? HubColor.sectionGroceries : Color.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Add \(line.wrappedValue.text)")
            .accessibilityAddTraits(line.wrappedValue.include ? .isSelected : [])
            VStack(alignment: .leading, spacing: 2) {
                Text(line.wrappedValue.text)
                if line.wrappedValue.inPantry {
                    InPantryBadge()
                } else if line.wrappedValue.alreadyOnList {
                    Text("On list")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var selectedCount: Int { lines.filter(\.include).count }

    private var addTitle: String {
        if isWorking { return "Adding…" }
        if selectedCount == 1 { return "Add 1 item" }
        return "Add \(selectedCount) items"
    }

    private func load() {
        let open = reminders.groceryItems.filter { !$0.isCompleted }.map(\.title)
        let pantry = reminders.pantryItems.filter { !$0.isCompleted }.map(\.title)
        let plan = MealPlanGroceries.groceryPlan(for: week, openGroceryTitles: open, pantryNames: pantry)
        lines = plan.map { line in
            MealPlanIngredientDraft(
                text: line.title,
                include: !line.inPantry && !line.alreadyOnList,
                inPantry: line.inPantry,
                alreadyOnList: line.alreadyOnList
            )
        }
    }

    private func addSelected() async {
        let additions = lines.filter(\.include).map { GroceryAddition(title: $0.text, notes: "") }
        guard !additions.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await reminders.addGroceries(additions)
            onFinished(result.message)
            dismiss()
        } catch {
            reminders.report(error)
        }
    }
}
