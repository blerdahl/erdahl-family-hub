import SwiftUI

/// "Meal ideas" card for the Pantry tab. Suggestions come from Apple's
/// on-device model when it's ready, otherwise the built-in recipe list —
/// either way nothing leaves the device.
struct MealIdeasCard: View {
    var ideas: [MealIdea]
    var source: MealIdeaSource
    var isLoading: Bool
    var canAddGroceries: Bool
    var addMissing: (MealIdea) -> Void

    @State private var addedIDs: Set<MealIdea.ID> = []

    var body: some View {
        if ideas.isEmpty {
            if isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Thinking of meals…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Add a few pantry items to see meal ideas.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } else {
            ForEach(ideas) { idea in
                ideaRow(idea)
            }
            Text(sourceCaption)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func ideaRow(_ idea: MealIdea) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(idea.name)
                .font(.subheadline.weight(.semibold))
            if !idea.usedIngredients.isEmpty {
                Text("Uses \(idea.usedIngredients.joined(separator: ", "))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !idea.missingIngredients.isEmpty {
                Text("Missing \(idea.missingIngredients.joined(separator: ", "))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if canAddGroceries {
                    Button {
                        addMissing(idea)
                        addedIDs.insert(idea.id)
                    } label: {
                        Label(
                            addedIDs.contains(idea.id) ? "Added" : "Add missing to Groceries",
                            systemImage: addedIDs.contains(idea.id) ? "checkmark" : "cart.badge.plus"
                        )
                        .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(addedIDs.contains(idea.id))
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var sourceCaption: String {
        switch source {
        case .onDeviceModel: "Generated on-device with Apple Intelligence."
        case .builtIn: "From a built-in recipe list, matched to your pantry."
        }
    }
}
