import SwiftUI

/// "Suggested" card at the top of the Groceries list: pantry items marked
/// running low, and anything bought regularly that looks about due again,
/// from `GrocerySuggestionEngine`. `HouseholdListStore` stays the source of
/// truth — tapping a suggestion just adds a normal grocery item.
struct GrocerySuggestionsCard: View {
    var suggestions: [GrocerySuggestion]
    var canAdd: Bool
    var add: (GrocerySuggestion) -> Void

    @State private var addedIDs: Set<GrocerySuggestion.ID> = []

    var body: some View {
        ForEach(suggestions) { suggestion in
            suggestionRow(suggestion)
        }
        Text("From your pantry and what you tend to rebuy. On-device only — nothing is added until you tap it.")
            .font(.caption2)
            .foregroundStyle(.secondary)
    }

    private func suggestionRow(_ suggestion: GrocerySuggestion) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(suggestion.displayName)
                    .font(.subheadline.weight(.semibold))
                Text(suggestion.reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if canAdd {
                let added = addedIDs.contains(suggestion.id)
                Button {
                    add(suggestion)
                    addedIDs.insert(suggestion.id)
                } label: {
                    Label(added ? "Added" : "Add", systemImage: added ? "checkmark" : "plus.circle.fill")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(added)
            }
        }
        .padding(.vertical, 2)
    }
}
