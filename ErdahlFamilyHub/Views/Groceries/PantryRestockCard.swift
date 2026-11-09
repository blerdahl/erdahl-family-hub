import SwiftUI

/// "Restock soon" card for the Pantry tab: items that are expired, expiring
/// soon, or marked low, ordered by Apple's on-device model when it's ready
/// and by urgency otherwise — mirrors `MealIdeasCard`'s on-device/fallback split.
struct PantryRestockCard: View {
    var suggestions: [PantryRestockSuggestion]
    var source: PantryRestockSource
    var isLoading: Bool
    var canAddGroceries: Bool
    var alreadyOnGroceryList: (String) -> Bool
    var add: (PantryRestockSuggestion) -> Void

    @State private var addedIDs: Set<PantryRestockSuggestion.ID> = []

    var body: some View {
        if suggestions.isEmpty {
            if isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Checking what's running low…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Long-press or swipe a pantry item to mark it low or set a use-by date.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } else {
            ForEach(suggestions) { suggestion in
                suggestionRow(suggestion)
            }
            Text(sourceCaption)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func suggestionRow(_ suggestion: PantryRestockSuggestion) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(suggestion.name)
                    .font(.subheadline.weight(.semibold))
                Text(suggestion.reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if canAddGroceries {
                let added = addedIDs.contains(suggestion.id) || alreadyOnGroceryList(suggestion.name)
                Button {
                    add(suggestion)
                    addedIDs.insert(suggestion.id)
                } label: {
                    Label(added ? "Added" : "Add", systemImage: added ? "checkmark" : "cart.badge.plus")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(added)
            }
        }
        .padding(.vertical, 2)
    }

    private var sourceCaption: String {
        switch source {
        case .onDeviceModel: "Ordered on-device with Apple Intelligence."
        case .builtIn: "Ordered by what's most urgent."
        }
    }
}
