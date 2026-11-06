import SwiftUI

/// The small row of pills under an assistant reply that just did something —
/// logged a feed, added a reminder, scheduled an event — rather than just
/// answered a question. "Undo" reverts through whichever store wrote the
/// change (`AskToolHost`'s mutating methods set `AskActionResult.undo`);
/// "Open <tab>" switches `HubNavigation`'s tab and dismisses Ask, the same
/// way `AskQuickActionsView`'s card buttons do. Shown only when the reply
/// has no answer card of its own (a card already carries its own "Open
/// <tab>" button), so a grocery/to-do/feed/sleep/diaper reply — which gets a
/// card — doesn't show two.
struct AskActionResultRow: View {
    @Environment(HubNavigation.self) private var navigation

    var result: AskActionResult
    var isUndone: Bool
    var showOpenTab: Bool
    var dismissAsk: () -> Void
    var onUndo: () -> Void

    var body: some View {
        if isUndone {
            Label("Undone", systemImage: "arrow.uturn.backward.circle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        } else {
            HStack(spacing: 8) {
                if result.undo != nil {
                    Button(action: onUndo) {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(AskPillButtonStyle(tint: HubColor.terracotta))
                }
                if showOpenTab, let tab = result.openTab {
                    Button {
                        navigation.tab = tab
                        dismissAsk()
                    } label: {
                        Label(openTitle(for: tab), systemImage: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(AskPillButtonStyle(tint: HubColor.sage))
                }
            }
        }
    }

    private func openTitle(for tab: HubTab) -> String {
        switch tab {
        case .home: return "Open Home"
        case .kids: return "Open Kids Tab"
        case .groceries: return "Open Groceries"
        case .todos: return "Open To-Dos"
        case .schedule: return "Open Schedule"
        }
    }
}
