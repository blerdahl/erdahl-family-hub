import SwiftUI

/// Where each `.coachAnchor(_:)` target currently sits on screen, in global
/// (window) coordinates. Anchor preferences can't be used here: the system
/// `TabView` and each tab's `NavigationStack` are UIKit-hosted, so SwiftUI
/// preferences from inside a tab (or a toolbar item) never reach
/// `RootTabView`. Instead each target measures itself with a background
/// `GeometryReader` and writes its global frame into
/// `HubNavigation.coachFrames` while the coach marks are showing. A step
/// whose id never reports (e.g. a view that isn't on screen) falls back to a
/// centered callout with no cutout in `CoachMarksOverlay`.
extension View {
    /// Marks this view as the real-world target for coach-mark step `id`
    /// (see `CoachStep.all`).
    func coachAnchor(_ id: String) -> some View {
        background(CoachAnchorReporter(id: id))
    }
}

private struct CoachAnchorReporter: View {
    @Environment(HubNavigation.self) private var navigation
    let id: String

    var body: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            Color.clear
                .onAppear { report(frame) }
                .onChange(of: frame) { _, newFrame in report(newFrame) }
                .onChange(of: navigation.coachStep) { _, _ in report(frame) }
        }
        .accessibilityHidden(true)
    }

    private func report(_ frame: CGRect) {
        // Only track while the coach marks are up, so scrolling the rest of
        // the time never churns `HubNavigation`.
        guard navigation.coachStep != nil else { return }
        guard frame.width > 1, frame.height > 1 else { return }
        if navigation.coachFrames[id] != frame {
            navigation.coachFrames[id] = frame
        }
    }
}

/// One stop on the tab-by-tab coach marks tour started by
/// `HubNavigation.startCoachMarks()` after `AppTourView`'s "Show me around".
/// `id` doubles as the `.coachAnchor(_:)` key for the real element this step
/// spotlights.
struct CoachStep: Identifiable, Sendable {
    let id: String
    let tab: HubTab
    let title: String
    let tip: String

    static let all: [CoachStep] = [
        CoachStep(
            id: "home.weather",
            tab: .home,
            title: "Your day at a glance",
            tip: "Today's weather rides the sun-and-horizon header at the top of Home, so you know what the day looks like before you plan it."
        ),
        CoachStep(
            id: "home.hero",
            tab: .home,
            title: "The baby, right now",
            tip: "Last feed, diaper, and sleep at a glance. Tap Feed, Sleep, or Diaper here to log in one tap, without leaving Home."
        ),
        CoachStep(
            id: "groceries.addField",
            tab: .groceries,
            title: "Add a grocery item",
            tip: "Type here and it's added to the list below — swipe any item to check it off. Synced automatically with the family you invite."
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
            id: "kids.diaperLog",
            tab: .kids,
            title: "Add diaper details",
            tip: "Tap Wet, Dirty, or Both to log in one tap. After you log, an Add details button appears for a few seconds — or long-press Wet, Dirty, or Both to add color, consistency, and more right away."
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
/// element (when its frame was actually reported — see `coachAnchor(_:)`),
/// a callout with a title/tip and Back/Next/Skip controls, and step dots.
/// Shown by `RootTabView` whenever `HubNavigation.coachStep` is non-nil.
struct CoachMarksOverlay: View {
    @Environment(HubNavigation.self) private var navigation
    @Environment(HubSettings.self) private var settings
    @Environment(EntitlementStore.self) private var entitlements

    /// Cutout fades in a beat after a step change (which may have just
    /// switched tabs) so the spotlighted element has time to lay out and
    /// actually report its anchor before the hole appears around it.
    @State private var showCutout = false
    /// Drives the spotlight ring's zoom-in after the cutout appears.
    @State private var ringSettled = false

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
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .accessibilityIdentifier("coach-overlay")
                .transition(.opacity)
                .task(id: stepIndex) {
                    showCutout = false
                    ringSettled = false
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeInOut(duration: 0.25)) { showCutout = true }
                    try? await Task.sleep(for: .milliseconds(120))
                    guard !Task.isCancelled else { return }
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { ringSettled = true }
                }
            }
        }
    }

    private func resolvedRect(for id: String, in proxy: GeometryProxy) -> CGRect? {
        guard let global = navigation.coachFrames[id] else { return nil }
        // The overlay ignores the safe area, so its origin is (almost
        // always) the window origin; convert anyway to stay correct.
        let origin = proxy.frame(in: .global).origin
        let local = global.offsetBy(dx: -origin.x, dy: -origin.y)
        // A frame left over from a view that's no longer on screen would
        // put the cutout somewhere meaningless: fall back to centered.
        let bounds = proxy.frame(in: .local)
        guard bounds.intersects(local) else { return nil }
        // A tall element (e.g. a long card) is clipped to the screen so the
        // spotlight frames what's actually visible.
        let visible = local.intersection(bounds.insetBy(dx: 8, dy: 52))
        guard !visible.isNull, visible.width > 1, visible.height > 1 else { return nil }
        return visible
    }

    @ViewBuilder
    private func dimmedBackground(cutout: CGRect?) -> some View {
        if let cutout {
            ZStack {
                Color.black.opacity(0.62)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .frame(width: cutout.width + 8, height: cutout.height + 8)
                            .position(x: cutout.midX, y: cutout.midY)
                            .blendMode(.destinationOut)
                    }
                    .compositingGroup()
                // Sage ring that "zooms" in onto the element each step, so
                // the spotlight reads as focused rather than just a hole.
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(HubColor.sage, lineWidth: 3)
                    .frame(width: cutout.width + 8, height: cutout.height + 8)
                    .scaleEffect(ringSettled ? 1 : 1.18)
                    .opacity(ringSettled ? 1 : 0)
                    .position(x: cutout.midX, y: cutout.midY)
                    .shadow(color: HubColor.sage.opacity(0.6), radius: 10)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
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
        let minTop = max(container.safeAreaInsets.top, 59) + 16
        return max(cutout.maxY + 20, minTop)
    }

    private func calloutBottomPadding(cutout: CGRect?, container: GeometryProxy) -> CGFloat {
        guard let cutout, calloutAlignment(cutout: cutout, container: container) == .bottom else { return 0 }
        let minBottom = max(container.safeAreaInsets.bottom, 34) + 16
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
        let wasFirstRun = !settings.hasSeenTour
        settings.setHasSeenTour(true)
        navigation.coachStep = nil
        navigation.coachFrames = [:]
        navigation.tab = .home
        if wasFirstRun, shouldOfferTrial {
            settings.setHasShownTrialOffer(true)
            navigation.showTrialOffer = true
        }
    }

    /// Only on the very first time the tour finishes, only when Premium
    /// isn't already active, and never a second time. Also skipped under a
    /// UI test's `-FreshInstall`/`-SeedScenario` launch arguments
    /// (`DemoSeed.isActive`, DEBUG-only) so `AppTourUATTests` isn't fighting
    /// an extra sheet after "Show me around".
    private var shouldOfferTrial: Bool {
        var isDemoActive = false
        #if DEBUG
        isDemoActive = DemoSeed.isActive
        #endif
        return TrialOfferPolicy.shouldOffer(
            hasShownTrialOffer: settings.hasShownTrialOffer,
            isPremiumActive: entitlements.isPremiumActive,
            isDemoActive: isDemoActive
        )
    }
}
