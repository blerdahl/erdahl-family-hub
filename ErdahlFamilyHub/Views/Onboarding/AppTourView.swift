import SwiftUI

/// "Why BrightDoor" — two short, benefit-focused selling cards shown once
/// after onboarding finishes (after the invite step), and replayable from
/// Settings > Show App Tour. Finishing this (via "Show me around") starts
/// the tab-by-tab coach marks (`CoachMarksOverlay`, driven by
/// `HubNavigation.startCoachMarks()`); Skip ends the whole tour here and
/// marks it seen, same as before. Sage-styled: serif only for the big
/// titles, sans elsewhere. Works on the SE, with Dynamic Type, VoiceOver,
/// dark mode, and 3 AM mode (via `HubColor` tokens and `NightModeHost`).
struct AppTourView: View {
    var onSkip: () -> Void
    var onShowMeAround: () -> Void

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
            Button("Skip") { onSkip() }
                .font(.body.weight(.semibold))
                .foregroundStyle(HubColor.sage)
                .frame(minHeight: 44)
                .accessibilityIdentifier("tour-skip")
                .accessibilityHint("Closes the tour and opens Home")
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
                    .font(.largeTitle.weight(.bold))
                    .fontDesign(.serif)
                    .foregroundStyle(HubColor.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Text(card.body)
                    .font(.title3)
                    .foregroundStyle(HubColor.ink.opacity(0.82))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 12) {
                    ForEach(card.bullets, id: \.self) { bullet in
                        bulletRow(bullet)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(card.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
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

    private func bulletRow(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HubColor.sage)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(HubColor.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func symbolBadge(systemName: String, tint: Color) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 36, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 88, height: 88)
            .background(tint.opacity(0.16), in: Circle())
            .accessibilityHidden(true)
    }

    private var footer: some View {
        VStack(spacing: 16) {
            pageDots
            Button(isLast ? "Show me around" : "Continue") {
                if isLast {
                    onShowMeAround()
                } else {
                    withAnimation(.easeInOut(duration: 0.25)) { page += 1 }
                }
            }
            .buttonStyle(.sagePrimary)
            .accessibilityIdentifier(isLast ? "tour-done" : "tour-next")
            .accessibilityHint(isLast ? "Starts a quick walkthrough of each tab" : "Shows the next tour card")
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
        let bullets: [String]

        var accessibilityLabel: String { "\(title). \(body)" }

        static let all: [Card] = [
            Card(
                id: "private",
                symbol: "lock.shield.fill",
                tint: HubColor.sage,
                title: "Your family, kept private",
                body: "BrightDoor keeps your family's life on your iPhone and in your own iCloud — never on BrightDoor servers. It's one calm home for baby tracking, groceries, to-dos, and your schedule, shared only with the family you invite.",
                bullets: [
                    "Stored on your device and in your private iCloud",
                    "Shared only with the partner you invite",
                    "No BrightDoor account, no ads, no tracking",
                    "Ask BrightDoor runs on-device with Apple Intelligence"
                ]
            ),
            Card(
                id: "synced",
                symbol: "icloud.fill",
                tint: HubColor.plum,
                title: "Always in sync, with a little help",
                body: "Everything stays in sync between both parents automatically over iCloud. Lists and events are built right on Apple Reminders and Calendar, so they also work with Siri — and Ask BrightDoor is there for quick questions or logging by voice.",
                bullets: [
                    "Feed, sleep, and diaper logging for the baby",
                    "Groceries and to-dos you both can check off",
                    "“Hey Siri, add diapers to the list” just works"
                ]
            )
        ]
    }
}

#Preview("App Tour") {
    AppTourView(onSkip: {}, onShowMeAround: {})
}
