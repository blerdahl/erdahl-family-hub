import SwiftUI

/// Buttons under a rich Ask answer: logging actions for feed/sleep/diaper
/// topics reuse the same full logging sheets the Kids tab uses (so entries
/// land in the same native log, scoped to whichever kid is selected), and
/// every topic gets an "Open <tab>" action that switches `HubNavigation`'s
/// tab and dismisses the Ask sheet, the same way Home's cards do.
struct AskQuickActionsView: View {
    @Environment(HubNavigation.self) private var navigation

    var card: AskAnswerCard
    var dismissAsk: () -> Void

    @State private var showingFeedSheet = false
    @State private var showingDiaperSheet = false
    @State private var showingSleepSheet = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(actions.indices, id: \.self) { index in
                    let action = actions[index]
                    Button(action: action.perform) {
                        Label(action.title, systemImage: action.systemImage)
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(AskPillButtonStyle(tint: tint))
                }
            }
        }
        .scrollClipDisabled()
        .sheet(isPresented: $showingFeedSheet) { FeedLogEditorSheet() }
        .sheet(isPresented: $showingDiaperSheet) { DiaperLogEditorSheet(startDetailsExpanded: true) }
        .sheet(isPresented: $showingSleepSheet) { SleepLogEditorSheet() }
    }

    private struct QuickAction {
        var title: String
        var systemImage: String
        var perform: () -> Void
    }

    private var tint: Color {
        switch card {
        case .feed, .sleep, .diaper: return HubColor.sectionKids
        case .groceries: return HubColor.sectionGroceries
        case .todos: return HubColor.sectionTodos
        case .schedule: return HubColor.sectionSchedule
        }
    }

    private var actions: [QuickAction] {
        switch card {
        case .feed, .sleep, .diaper:
            return [
                QuickAction(title: "Log a Feed", systemImage: "fork.knife") { showingFeedSheet = true },
                QuickAction(title: "Log a Diaper", systemImage: "drop.fill") { showingDiaperSheet = true },
                QuickAction(title: "Log Sleep", systemImage: "moon.zzz.fill") { showingSleepSheet = true },
                QuickAction(title: "Open Kids Tab", systemImage: "arrow.up.right") {
                    navigation.tab = .kids
                    dismissAsk()
                }
            ]
        case .groceries:
            return [
                QuickAction(title: "Open Groceries", systemImage: "arrow.up.right") {
                    navigation.tab = .groceries
                    dismissAsk()
                }
            ]
        case .todos:
            return [
                QuickAction(title: "Open To-Dos", systemImage: "arrow.up.right") {
                    navigation.tab = .todos
                    dismissAsk()
                }
            ]
        case .schedule:
            return [
                QuickAction(title: "Open Schedule", systemImage: "arrow.up.right") {
                    navigation.tab = .schedule
                    dismissAsk()
                }
            ]
        }
    }
}

struct AskPillButtonStyle: ButtonStyle {
    var tint: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .overlay {
                Capsule().strokeBorder(tint, lineWidth: 1)
            }
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
