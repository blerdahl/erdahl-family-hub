import SwiftUI

/// Quiet "This week's dinners" row for the Groceries tab — a status line
/// plus a chevron, opening `MealPlannerSheet`. Deliberately low-key (per the
/// "one hero per tab" rule): this tab's hero is already its own header and
/// summary chips, so this reads as one more row, not a second focal point.
struct MealPlanWeekCard: View {
    var week: MealPlanWeek
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "fork.knife")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(HubColor.sage)
                    .frame(width: 34, height: 34)
                    .background(HubColor.sage.opacity(0.16), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("This week's dinners")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(statusLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HubColor.textTertiary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("groceries.mealPlan")
    }

    private var plannedCount: Int {
        week.days.filter { $0.dinner?.title.nilIfBlank != nil }.count
    }

    private var statusLine: String {
        guard plannedCount > 0 else { return "Not planned yet" }
        if let todayTitle {
            return "Today: \(todayTitle)"
        }
        return "\(plannedCount) of \(week.days.count) planned"
    }

    private var todayTitle: String? {
        let calendar = Calendar.current
        guard let today = week.days.first(where: { calendar.isDateInToday($0.date) }) else { return nil }
        return today.dinner?.title.nilIfBlank
    }
}
