import SwiftUI

/// New-list / rename-list sheet — a name field plus a small fixed set of SF
/// Symbols (`HouseholdCustomListIcon`). Handles three targets: creating a
/// brand new custom list, renaming an existing one, or renaming/re-iconing
/// one of the two built-in lists (House/Tasks) — which, per product direction,
/// are now just customizable starter lists rather than fixed names. The
/// caller supplies `currentName`/`currentIcon` up front since `@Environment`
/// isn't available yet inside `init`.
struct CustomListEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ReminderStore.self) private var reminders

    enum Target {
        case new
        case custom(HouseholdListDefinition)
        case builtIn(ReminderBucket)
    }

    var target: Target

    @State private var name: String
    @State private var icon: String
    @State private var errorMessage: String?
    @State private var isSaving = false
    @FocusState private var nameFocused: Bool

    init(target: Target, currentName: String = "", currentIcon: String = HouseholdCustomListIcon.defaultSymbolName) {
        self.target = target
        _name = State(initialValue: currentName)
        _icon = State(initialValue: currentIcon)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("List name", text: $name)
                        .focused($nameFocused)
                        .submitLabel(.done)
                        .accessibilityIdentifier("customlist.editor.name")
                } header: {
                    SageSectionHeader("Name")
                }
                Section {
                    iconGrid
                } header: {
                    SageSectionHeader("Icon")
                }
            }
            .hubCanvas()
            .navigationTitle(navigationTitleText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                        .accessibilityIdentifier("customlist.editor.save")
                }
            }
            .alert("Can’t save this list", isPresented: errorPresented) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .onAppear { nameFocused = true }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private var navigationTitleText: String {
        switch target {
        case .new: return "New List"
        case .custom, .builtIn: return "Rename List"
        }
    }

    private var iconGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
            ForEach(HouseholdCustomListIcon.allCases, id: \.rawValue) { option in
                iconButton(option)
            }
        }
        .padding(.vertical, 6)
    }

    private func iconButton(_ option: HouseholdCustomListIcon) -> some View {
        let isSelected = icon == option.rawValue
        return Button {
            icon = option.rawValue
        } label: {
            Image(systemName: option.rawValue)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(isSelected ? Color.white : HubColor.sage)
                .frame(width: 44, height: 44)
                .background(isSelected ? HubColor.sage : HubColor.sage.opacity(0.14), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.rawValue)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var errorPresented: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private func save() {
        isSaving = true
        Task {
            do {
                switch target {
                case .new:
                    try await reminders.createCustomList(name: name, icon: icon)
                case .custom(let definition):
                    try await reminders.renameCustomList(id: definition.id, to: name, icon: icon)
                case .builtIn(let bucket):
                    try await reminders.renameBuiltInList(bucket, name: name, icon: icon)
                }
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isSaving = false
            }
        }
    }
}
