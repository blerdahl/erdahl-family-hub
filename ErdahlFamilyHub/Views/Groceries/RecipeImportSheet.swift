import PhotosUI
import SwiftUI
import UIKit

struct RecipeIngredientDraft: Identifiable, Equatable {
    var id = UUID()
    var text: String
    var include = true
}

struct RecipeImportDraft: Equatable {
    var name: String
    var ingredients: [RecipeIngredientDraft]
}

private enum RecipeSource: String, CaseIterable, Identifiable {
    case link = "Link"
    case text = "Text"
    case photo = "Photo"

    var id: String { rawValue }
}

/// Adds grocery reminders from a recipe page, pasted text, or a photo.
/// Logging the items still goes through the shared Groceries list.
/// Holds the review draft outside `RecipeImportSheet` so a rebuild of the
/// sheet's content (returning from the photo picker or camera) can't wipe
/// ingredients that are already on the Review ingredients screen.
@Observable
final class RecipeImportSession {
    var draft: RecipeImportDraft?
    /// Bumped for every photo/link/text read so an older read that finishes
    /// late can't replace a newer review.
    var readGeneration = 0

    func beginRead() -> Int {
        readGeneration += 1
        return readGeneration
    }
}

/// A later recognition pass must not replace a review that already has
/// ingredients with an empty one.
enum RecipeReviewDraft {
    static func shouldReplace(currentIngredientCount: Int, incomingIngredientCount: Int) -> Bool {
        !(incomingIngredientCount == 0 && currentIngredientCount > 0)
    }
}

struct RecipeImportSheet: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(\.dismiss) private var dismiss

    @Bindable var session: RecipeImportSession
    var initialShared: PendingSharedRecipe? = nil
    var onFinished: (String) -> Void

    @State private var source: RecipeSource = .link
    @State private var urlText = ""
    @State private var pasted = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var showingCamera = false
    @State private var isWorking = false
    @State private var errorText: String?
    @State private var saveError: String?
    @State private var didApplyInitialShared = false

    var body: some View {
        NavigationStack {
            // Keep the source form (and its PhotosPicker) in the hierarchy
            // while reviewing. Swapping it out right when the review appears
            // can dismiss the whole sheet after a photo.
            ZStack {
                sourceForm
                    .opacity(session.draft == nil ? 1 : 0)
                    .allowsHitTesting(session.draft == nil)
                    .accessibilityHidden(session.draft != nil)
                if let draft = session.draft {
                    review(draft)
                }
            }
            .hubCanvas()
            .navigationTitle(session.draft == nil ? "Add from recipe" : "Review ingredients")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.draft == nil ? "Cancel" : "Back") {
                        if session.draft == nil {
                            dismiss()
                        } else {
                            session.draft = nil
                        }
                    }
                }
            }
        }
        .interactiveDismissDisabled(isWorking)
        .task {
            guard !didApplyInitialShared, let initialShared else { return }
            didApplyInitialShared = true
            switch initialShared.kind {
            case .url:
                source = .link
                urlText = initialShared.value
                await loadURL()
            case .text:
                source = .text
                pasted = initialShared.value
                readPasted()
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraPicker(isPresented: $showingCamera) { image in
                guard let data = image.jpegData(compressionQuality: 0.85) else {
                    errorText = RecipeImportError.photoUnreadable.localizedDescription
                    return
                }
                Task { await recognize(data) }
            }
            .ignoresSafeArea()
        }
    }


    private var debugForceCameraControls: Bool {
        #if DEBUG
        UITestHooks.forceCameraControls
        #else
        false
        #endif
    }
    private var sourceForm: some View {
        Form {
            Picker("Source", selection: $source) {
                ForEach(RecipeSource.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)

            switch source {
            case .link:
                Section {
                    TextField("https://…", text: $urlText)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit { Task { await loadURL() } }
                    Button(isWorking ? "Looking…" : "Find ingredients") {
                        Task { await loadURL() }
                    }
                    .disabled(isWorking || urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } footer: {
                    Text("Works with recipe sites, Pinterest pins, and TikTok videos with ingredients in the caption.")
                }
            case .text:
                Section {
                    TextEditor(text: $pasted)
                        .frame(minHeight: 180)
                    Button(isWorking ? "Looking…" : "Find ingredients") {
                        readPasted()
                    }
                    .disabled(isWorking || pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } footer: {
                    Text("Paste the ingredient lines.")
                }
            case .photo:
                Section {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) || debugForceCameraControls {
                        Button("Take Photo", systemImage: "camera") {
                            Task {
                                if await BarcodeScanGate.requestCamera() {
                                    showingCamera = true
                                } else {
                                    errorText = "Camera access is off. Turn it on in Settings, or choose a photo instead."
                                }
                            }
                        }
                        .disabled(isWorking)
                        .accessibilityIdentifier("recipe-take-photo")
                    }
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label("Choose Photo", systemImage: "photo")
                    }
                    .disabled(isWorking)
                    .onChange(of: photoItem) { _, item in
                        guard let item else { return }
                        // Cleared so picking the same photo again still reads it.
                        photoItem = nil
                        Task { await loadPhoto(item) }
                    }
                    if isWorking {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Reading the photo…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    Text("Read on this phone.")
                }
            }

            if let errorText {
                Section {
                    Text(errorText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func review(_ draft: RecipeImportDraft) -> some View {
        List {
            Section {
                TextField("Recipe name", text: nameBinding)
            } footer: {
                Text("Saved as For: in the notes.")
            }

            Section {
                ForEach(session.draft.ingredients) { ingredient in
                    HStack(alignment: .center, spacing: 12) {
                        Button {
                            toggle(ingredient.id)
                        } label: {
                            Image(systemName: ingredient.include ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(ingredient.include ? HubColor.sectionGroceries : Color.secondary)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(ingredient.include ? "Don’t add \(ingredient.text)" : "Add \(ingredient.text)")

                        TextField("Ingredient", text: textBinding(ingredient.id), axis: .vertical)
                            .lineLimit(1...3)
                        if reminders.pantryContains(title: ingredient.text) {
                            InPantryBadge()
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Ingredients")
                    Spacer()
                    Button(allIncluded ? "Uncheck all" : "Check all") {
                        setAll(!allIncluded)
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }

            if readyCount == 0 && !session.draft.ingredients.isEmpty {
                Section {
                    Text("Nothing is checked. Items already in your pantry or on the list start unchecked. Tap a circle to add one anyway.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if let saveError {
                Section {
                    Text(saveError)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            recipeActions
        }
    }

    private var recipeActions: some View {
        VStack(spacing: 8) {
            Button(addTitle) {
                Task { await addSelected() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(readyCount == 0 || isWorking)
            HStack(spacing: 12) {
                Button("Cooked it") {
                    Task { await consume(onlyIncluded: false) }
                }
                .buttonStyle(.bordered)
                Button("Used ingredients") {
                    Task { await consume(onlyIncluded: true) }
                }
                .buttonStyle(.bordered)
                .disabled(readyCount == 0)
            }
            .disabled(isWorking)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
    }

    private var nameBinding: Binding<String> {
        Binding(
            get: { session.draft?.name ?? "" },
            set: { session.draft?.name = $0 }
        )
    }

    private func textBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: { session.draft?.ingredients.first { $0.id == id }?.text ?? "" },
            set: { newValue in
                guard let index = session.draft?.ingredients.firstIndex(where: { $0.id == id }) else { return }
                session.draft?.ingredients[index].text = newValue
            }
        )
    }

    private var allIncluded: Bool {
        guard let draft = session.draft, !draft.ingredients.isEmpty else { return false }
        return draft.ingredients.allSatisfy(\.include)
    }

    private var readyCount: Int {
        session.draft?.ingredients.filter {
            $0.include && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }.count ?? 0
    }

    private var addTitle: String {
        if isWorking { return "Adding…" }
        if readyCount == 1 { return "Add 1 item" }
        return "Add \(readyCount) items"
    }

    private func toggle(_ id: UUID) {
        guard let index = session.draft?.ingredients.firstIndex(where: { $0.id == id }) else { return }
        session.draft?.ingredients[index].include.toggle()
    }

    private func setAll(_ included: Bool) {
        guard var current = session.draft else { return }
        for index in current.ingredients.indices {
            current.ingredients[index].include = included
        }
        session.draft = current
    }

    private func loadURL() async {
        let generation = session.beginRead()
        errorText = nil
        isWorking = true
        defer { isWorking = false }
        do {
            guard let url = RecipePageClient.normalizeURL(urlText) else {
                throw RecipeImportError.invalidLink
            }
            let recipe = try await RecipePageClient.importRecipe(from: url)
            guard generation == session.readGeneration else { return }
            show(name: recipe.name, ingredients: recipe.ingredients)
        } catch {
            guard generation == session.readGeneration else { return }
            errorText = message(for: error)
        }
    }

    private func readPasted() {
        let generation = session.beginRead()
        errorText = nil
        let parsed = IngredientLineParser.parsePasted(pasted)
        guard !parsed.ingredients.isEmpty else {
            errorText = RecipeImportError.noIngredients.localizedDescription
            return
        }
        guard generation == session.readGeneration else { return }
        show(name: parsed.name, ingredients: parsed.ingredients)
    }

    private func loadPhoto(_ item: PhotosPickerItem) async {
        let generation = session.beginRead()
        errorText = nil
        isWorking = true
        defer { isWorking = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw RecipeImportError.photoUnreadable
            }
            let text = try await recognizedText(in: data)
            let parsed = IngredientLineParser.parsePasted(text)
            guard !parsed.ingredients.isEmpty else { throw RecipeImportError.noIngredients }
            guard generation == session.readGeneration else { return }
            show(name: parsed.name, ingredients: parsed.ingredients)
        } catch {
            guard generation == session.readGeneration else { return }
            errorText = message(for: error, fallback: .photoUnreadable)
        }
    }

    private func recognize(_ data: Data) async {
        let generation = session.beginRead()
        errorText = nil
        isWorking = true
        defer { isWorking = false }
        do {
            let text = try await recognizedText(in: data)
            let parsed = IngredientLineParser.parsePasted(text)
            guard !parsed.ingredients.isEmpty else { throw RecipeImportError.noIngredients }
            guard generation == session.readGeneration else { return }
            show(name: parsed.name, ingredients: parsed.ingredients)
        } catch {
            guard generation == session.readGeneration else { return }
            errorText = message(for: error, fallback: .photoUnreadable)
        }
    }

    private func recognizedText(in data: Data) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            try RecipeTextRecognizer.text(in: data)
        }.value
    }

    private func show(name: String, ingredients: [String]) {
        let open = reminders.groceryItems.filter { !$0.isCompleted }.map(\.title)
        let pantry = reminders.pantryItems.filter { !$0.isCompleted }.map(\.title)
        let additions = ingredients.map { GroceryAddition(title: $0, notes: "") }
        let plan = GroceryIntake.plan(additions: additions, openGroceryTitles: open, pantryNames: pantry)
        let incoming = RecipeImportDraft(
            name: name,
            ingredients: plan.map { line in
                RecipeIngredientDraft(text: line.title, include: !line.inPantry && !line.alreadyOnList)
            }
        )
        guard RecipeReviewDraft.shouldReplace(
            currentIngredientCount: session.draft?.ingredients.count ?? 0,
            incomingIngredientCount: incoming.ingredients.count
        ) else { return }
        session.draft = incoming
    }

    private func addSelected() async {
        guard let draft = session.draft else { return }
        let note = recipeNote(session.draft.name)
        let additions = session.draft.ingredients.compactMap { ingredient -> GroceryAddition? in
            guard ingredient.include else { return nil }
            let title = ingredient.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            return GroceryAddition(title: title, notes: note ?? "")
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await reminders.addGroceries(additions)
            onFinished(result.message)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func consume(onlyIncluded: Bool) async {
        guard let draft = session.draft else { return }
        let usages = session.draft.ingredients.compactMap { ingredient -> PantryUsage? in
            if onlyIncluded && ingredient.include == false {
                return nil
            }
            let parsed = PantryName.parse(ingredient.text)
            guard !parsed.name.isEmpty else { return nil }
            return PantryUsage(name: parsed.name, quantity: parsed.quantity, unit: parsed.unit)
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await reminders.applyPantryUsage(usages)
            onFinished(result.message)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func recipeNote(_ name: String) -> String? {
        let collapsed = name
            .replacingOccurrences(of: "\n", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        return "For: \(collapsed)"
    }

    private func message(for error: Error, fallback: RecipeImportError = .pageUnreadable) -> String {
        if let error = error as? RecipeImportError {
            return error.localizedDescription
        }
        return fallback.localizedDescription
    }
}
