import SwiftUI

/// Anchor bounds reported by `.coachAnchor(_:)`, collected across the whole
/// app (via `RootTabView`'s `.overlayPreferenceValue`) so `CoachMarksOverlay`
/// can spotlight a real on-screen element by id. Only the currently laid-out
/// tab (and whatever toolbar items it manages to propagate) ever contributes
/// an entry here — a step whose id never shows up (a toolbar item that
/// didn't propagate, or a tab not yet switched to) just falls back to a
/// centered callout with no cutout in `CoachMarksOverlay`.
struct CoachAnchorKey: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    /// Marks this view as the real-world target for coach-mark step `id`
    /// (see `CoachStep.all`). Multiple views can share an id (e.g. the
    /// floating Ask button exists once per tab); whichever one is actually
    /// laid out this frame wins.
    func coachAnchor(_ id: String) -> some View {
        anchorPreference(key: CoachAnchorKey.self, value: .bounds) { anchor in
            [id: anchor]
        }
    }
}

/// One stop on the tab-by-tab coach marks tour started by
/// `HubNavigation.startCoachMarks()` after `AppTourView`'s "Show me around".
/// `id` doubles as the `.coachAnchor(_:)` key for the real element this step
/// spotlights.
struct CoachStep: Identifiable {
    let id: String
    let tab: HubTab
    let title: String
    let tip: String

    static let all: [CoachStep] = [
        CoachStep(
            id: "home.hero",
            tab: .home,
            title: "Your day at a glance",
            tip: "Weather and the baby's status sit right at the top of Home, with whatever's most urgent today just below."
        ),
        CoachStep(
            id: "groceries.addField",
            tab: .groceries,
            title: "Add a grocery item",
            tip: "Type here and it's added to the list below — swipe any item to check it off. Everything stays in sync with Apple Reminders."
        ),
        CoachStep(
            id: "todos.addField",
            tab: .todos,
            title: "Add a to-do",
            tip: "Same idea here — add a to-do, then swipe one in the list below to mark it done."
        ),
        CoachStep(
            id: "schedule.agenda",
            tab: .schedule,
            title: "See what's ahead",
            tip: "This week's events at a glance. Tap a day to jump to it, or an event to see its details."
        ),
        CoachStep(
            id: "kids.logTiles",
            tab: .kids,
            title: "Log in one tap",
            tip: "Feed, Sleep, and Diaper are right here. Tap to log, then Undo if you didn't mean it."
        ),
        CoachStep(
            id: "kids.export",
            tab: .kids,
            title: "Share and export",
            tip: "Export a pediatrician PDF or a baby book, or share today's summary from this button."
        ),
        CoachStep(
            id: "global.ask",
            tab: .kids,
            title: "Ask BrightDoor",
            tip: "Ask a quick question, or log something by voice, from the Ask button on any tab."
        )
    ]
}

/// Dimmed full-screen overlay with a cutout around the current step's real
/// element (when its anchor was actually reported — see `CoachAnchorKey`),
/// a callout with a title/tip and Back/Next/Skip controls, and step dots.
/// Shown by `RootTabView` whenever `HubNavigation.coachStep` is non-nil.
struct CoachMarksOverlay: View {
    @Environment(HubNavigation.self) private var navigation
    @Environment(HubSettings.self) private var settings
    var anchors: [String: Anchor<CGRect>]

    /// Cutout fades in a beat after a step change (which may have just
    /// switched tabs) so the spotlighted element has time to lay out and
    /// actually report its anchor before the hole appears around it.
    @State private var showCutout = false

    private var stepIndex: Int { navigation.coachStep ?? 0 }
    private var step: CoachStep? {
        CoachStep.all.indices.contains(stepIndex) ? CoachStep.all[stepIndex] : nil
    }
    private var isLast: Bool { stepIndex == CoachStep.all.count - 1 }

    var body: some View {
        Group {
            if let step {
                GeometryReader { proxy in
                    let rect = showCutout ? resolvedRect(for: step.id, in: proxy) : nil
                    ZStack {
                        dimmedBackground(cutout: rect)
                            .onTapGesture { advance() }
                        callout(for: step, cutout: rect, container: proxy)
                    }
                }
                .ignoresSafeArea()
                .accessibilityIdentifier("coach-overlay")
                .transition(.opacity)
                .task(id: stepIndex) {
                    showCutout = false
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeInOut(duration: 0.25)) { showCutout = true }
                }
            }
        }
    }

    private func resolvedRect(for id: String, in proxy: GeometryProxy) -> CGRect? {
        guard let anchor = anchors[id] else { return nil }
        return proxy[anchor]
    }

    @ViewBuilder
    private func dimmedBackground(cutout: CGRect?) -> some View {
        if let cutout {
            Color.black.opacity(0.55)
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .frame(width: cutout.width + 16, height: cutout.height + 16)
                        .position(x: cutout.midX, y: cutout.midY)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
                .animation(.easeInOut(duration: 0.25), value: cutout)
        } else {
            Color.black.opacity(0.55)
        }
    }

    private func callout(for step: CoachStep, cutout: CGRect?, container: GeometryProxy) -> some View {
        let width = min(340, container.size.width - 32)
        return VStack(alignment: .leading, spacing: 14) {
            Text(step.title)
                .font(.title3.weight(.bold))
                .fontDesign(.serif)
                .foregroundStyle(HubColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(step.tip)
                .font(.subheadline)
                .foregroundStyle(HubColor.ink.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            stepDots
            controls
        }
        .padding(18)
        .frame(width: width, alignment: .leading)
        .background(HubColor.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(step.title). \(step.tip)")
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: calloutAlignment(cutout: cutout, container: container))
        .padding(.horizontal, 16)
        .padding(.top, calloutTopPadding(cutout: cutout, container: container))
        .padding(.bottom, calloutBottomPadding(cutout: cutout, container: container))
        .offset(x: horizontalOffset(cutout: cutout, width: width, container: container))
    }

    /// Below the spotlighted element when there's reasonable room below it
    /// (or no element to avoid at all), above it otherwise — so the callout
    /// never overlaps its own cutout.
    private func calloutAlignment(cutout: CGRect?, container: GeometryProxy) -> Alignment {
        guard let cutout else { return .center }
        let roomBelow = container.size.height - cutout.maxY
        return roomBelow > 220 ? .top : .bottom
    }

    private func calloutTopPadding(cutout: CGRect?, container: GeometryProxy) -> CGFloat {
        guard let cutout, calloutAlignment(cutout: cutout, container: container) == .top else { return 0 }
        let minTop = container.safeAreaInsets.top + 16
        return max(cutout.maxY + 20, minTop)
    }

    private func calloutBottomPadding(cutout: CGRect?, container: GeometryProxy) -> CGFloat {
        guard let cutout, calloutAlignment(cutout: cutout, container: container) == .bottom else { return 0 }
        let minBottom = container.safeAreaInsets.bottom + 16
        return max(container.size.height - cutout.minY + 20, minBottom)
    }

    private func horizontalOffset(cutout: CGRect?, width: CGFloat, container: GeometryProxy) -> CGFloat {
        guard let cutout else { return 0 }
        let minCenterX = width / 2 + 16
        let maxCenterX = container.size.width - width / 2 - 16
        guard minCenterX <= maxCenterX else { return 0 }
        let clampedCenterX = min(max(cutout.midX, minCenterX), maxCenterX)
        return clampedCenterX - container.size.width / 2
    }

    private var stepDots: some View {
        HStack(spacing: 8) {
            ForEach(Array(CoachStep.all.enumerated()), id: \.element.id) { index, _ in
                Circle()
                    .fill(index == stepIndex ? HubColor.sage : Color(.tertiarySystemFill))
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityHidden(true)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            if stepIndex > 0 {
                Button("Back", action: goBack)
                    .buttonStyle(.sageSecondary)
                    .accessibilityIdentifier("coach-back")
            }
            Button("Skip", action: finish)
                .buttonStyle(.sageSecondary)
                .accessibilityIdentifier("coach-skip")
            Button(isLast ? "Done" : "Next", action: advance)
                .buttonStyle(.sagePrimary)
                .accessibilityIdentifier(isLast ? "coach-done" : "coach-next")
        }
    }

    private func goBack() {
        let newIndex = stepIndex - 1
        guard CoachStep.all.indices.contains(newIndex) else { return }
        navigation.tab = CoachStep.all[newIndex].tab
        navigation.coachStep = newIndex
    }

    private func advance() {
        let newIndex = stepIndex + 1
        guard CoachStep.all.indices.contains(newIndex) else {
            finish()
            return
        }
        navigation.tab = CoachStep.all[newIndex].tab
        navigation.coachStep = newIndex
    }

    private func finish() {
        settings.setHasSeenTour(true)
        navigation.coachStep = nil
        navigation.tab = .home
    }
}
