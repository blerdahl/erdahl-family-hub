import SwiftUI

/// Requests the Family edit sheet (`FamilyProfileEditView`) so a kid's
/// birthday can be set. `FamilyProfileEditView` is only ever presented once,
/// from `JackView.showingFamilyEdit` (and from Settings) — pushed Kids
/// sections like `GrowthSection` can't present their own copy of it, so they
/// ask through this environment action instead. `JackView` is the only
/// place that sets a real action; everywhere else this is a harmless no-op.
private struct OpenFamilyEditKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    var openFamilyEdit: () -> Void {
        get { self[OpenFamilyEditKey.self] }
        set { self[OpenFamilyEditKey.self] = newValue }
    }
}

/// Shown in place of any age-based number — Growth, Vaccines, Health,
/// Solids, Milestones, Memories, Monthly recap, Looking ahead, and the
/// pediatrician/baby-book PDFs — until a kid's birthday is on file, so none
/// of them ever run off a guessed date.
struct MissingBirthdayPrompt: View {
    @Environment(\.openFamilyEdit) private var openFamilyEdit

    /// The kid's name, or `nil`/blank to fall back to "your child's".
    var kidName: String?

    private var possessive: String {
        let trimmed = kidName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "your child’s" : "\(trimmed)’s"
    }

    var body: some View {
        Button {
            openFamilyEdit()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "calendar.badge.plus")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(HubColor.amber)
                    .frame(width: 34, height: 34)
                    .background(HubColor.amber.opacity(0.18), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add \(possessive) birthday")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    Text("Needed to show age-based info here")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HubColor.textTertiary)
            }
        }
        .buttonStyle(.plain)
    }
}
