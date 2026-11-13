import SwiftUI

/// A short, swipeable how-to shown once after onboarding finishes (after
/// the invite step), and replayable from Settings > Show App Tour.
/// Sage-styled: serif titles, a sage / amber / mauve meaning legend, and
/// an SF Symbol illustration on each card. Works on the SE, with Dynamic
/// Type, VoiceOver, dark mode, and 3 AM mode (via `HubColor` tokens and
/// `NightModeHost`).
struct AppTourView: View {
    var onFinished: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var page = 0

    private var isLast: Bool { page == Card.all.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            header
            TabView(selection: $page) {
                ForEach(Array(Card.all.enumerated()), id: \.element.id) { index, card in
                    cardPage(card)
                        .tag(index)
                        .accessibilityIdentifier("tour-card-\(index)")
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            footer
        }
        .background(HubBackground())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("app-tour")
        .accessibilityAddTraits(.isModal)
    }

    private var header: some View {
        HStack {
            if isLast {
                Spacer().frame(height: 44)
            } else {
                Button("Skip") { onFinished() }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(HubColor.sage)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("tour-skip")
                    .accessibilityHint("Closes the tour and opens Home")
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private func cardPage(_ card: Card) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                symbolBadge(systemName: card.symbol, tint: card.tint)
                    .accessibilityHidden(true)

                Text(card.title)
                    .font(.title.weight(.bold))
                    .fontDesign(.serif)
                    .foregroundStyle(HubColor.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Text(card.body)
                    .font(.body)
                    .foregroundStyle(HubColor.ink.opacity(0.82))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                if card.showsLegend {
                    colorLegend
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(card.accessibilityLabel)
        .accessibilityHint(isLast ? "Last page of the tour" : "Swipe left for the next page")
    }

    private func symbolBadge(systemName: String, tint: Color) -> some View {
        Image(systemName: systemName)
            .font(.system(size: dynamicTypeSize.isAccessibilitySize ? 40 : 36, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 88, height: 88)
            .background(tint.opacity(0.16), in: Circle())
            .accessibilityHidden(true)
    }

    private var colorLegend: some View {
        VStack(alignment: .leading, spacing: 10) {
            legendRow(color: HubColor.sage, title: "Sage", meaning: "On track")
            legendRow(color: HubColor.amber, title: "Amber", meaning: "Needs attention")
            legendRow(color: HubColor.plum, title: "Mauve", meaning: "Care")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HubColor.sage.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Color meaning. Sage means on track. Amber means needs attention. Mauve means care.")
    }

    private func legendRow(color: Color, title: String, meaning: String) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(color)
                .frame(width: 14, height: 14)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HubColor.ink)
            Text("· \(meaning)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }

    private var footer: some View {
        VStack(spacing: 16) {
            pageDots
            Button(isLast ? "Done" : "Continue") {
                if isLast {
                    onFinished()
                } else {
                    withAnimation(.easeInOut(duration: 0.25)) { page += 1 }
                }
            }
            .buttonStyle(.sagePrimary)
            .accessibilityIdentifier(isLast ? "tour-done" : "tour-next")
            .accessibilityHint(isLast ? "Closes the tour and opens Home" : "Shows the next tour card")
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
        .padding(.top, 8)
    }

    private var pageDots: some View {
        HStack(spacing: 8) {
            ForEach(0..<Card.all.count, id: \.self) { index in
                Circle()
                    .fill(index == page ? HubColor.sage : Color(.tertiarySystemFill))
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Page \(page + 1) of \(Card.all.count)")
        .accessibilityIdentifier("tour-page-dots")
        .accessibilityAddTraits(.updatesFrequently)
        .frame(minHeight: 24)
    }

    private struct Card: Identifiable {
        let id: String
        let symbol: String
        let tint: Color
        let title: String
        let body: String
        var showsLegend: Bool = false

        var accessibilityLabel: String { "\(title). \(body)" }

        static let all: [Card] = [
            Card(
                id: "logging",
                symbol: "hand.tap.fill",
                tint: HubColor.sage,
                title: "Log in one tap",
                body: "Feed, Diaper, and Sleep are right on Home and Kids. Tap to log, then Undo if you didn't mean it."
            ),
            Card(
                id: "kids",
                symbol: "person.2.fill",
                tint: HubColor.plum,
                title: "Switch kids anytime",
                body: "The name chips switch who you're looking at. On Kids, the ⋯ menu opens Growth, Milestones, Memories, and a pediatrician PDF."
            ),
            Card(
                id: "lists",
                symbol: "checkmark.circle.fill",
                tint: HubColor.amber,
                title: "Swipe to complete",
                body: "Swipe an item on Groceries or To-Dos to check it off. Both lists stay in sync with Apple Reminders."
            ),
            Card(
                id: "ask",
                symbol: "sparkles",
                tint: HubColor.sage,
                title: "Ask, Siri, and widgets",
                body: "Ask BrightDoor anything, or say “Hey Siri, how's the baby doing.” Widgets and 3 AM Mode are there when you need them in the night."
            ),
            Card(
                id: "colors",
                symbol: "heart.fill",
                tint: HubColor.plum,
                title: "Colors, and your partner",
                body: "Sage, amber, and mauve tell you what's on track, what needs a look, and what's care. Invite your partner in Settings so you're both in the loop.",
                showsLegend: true
            )
        ]
    }
}

#Preview("App Tour") {
    AppTourView(onFinished: {})
}
