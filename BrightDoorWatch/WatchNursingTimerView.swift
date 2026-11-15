import SwiftUI
import WatchKit

/// The running-nursing-session screen: total elapsed time, each side's
/// running total, and the three actions (switch side, stop & save, cancel).
/// Shown by `WatchRootView` whenever `WatchNursingTimerStore.session` is
/// non-nil, regardless of which kid is currently picked — the session
/// belongs to the kid it was started for.
struct WatchNursingTimerView: View {
    @Environment(WatchNursingTimerStore.self) private var timer
    @Environment(WatchConnectivityBridge.self) private var connectivity
    @Environment(\.watchSagePalette) private var sage

    let session: WatchNursingSession
    let kidName: String

    @State private var showsShortSessionPrompt = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            ScrollView {
                VStack(spacing: 16) {
                    Text(kidName)
                        .font(.system(.headline, design: .serif))
                        .foregroundStyle(sage.slate)

                    Text(Self.timeText(context.date.timeIntervalSince(session.startedAt)))
                        .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                        .foregroundStyle(sage.sage)
                        .monospacedDigit()

                    VStack(spacing: 2) {
                        sideTotal("Left", seconds: displaySeconds(for: .breastLeft, now: context.date), isActive: session.currentSide == .breastLeft)
                        sideTotal("Right", seconds: displaySeconds(for: .breastRight, now: context.date), isActive: session.currentSide == .breastRight)
                    }
                    .font(.subheadline)

                    VStack(spacing: 10) {
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            timer.switchSide()
                        } label: {
                            Text(session.currentSide == .breastLeft ? "Switch to right" : "Switch to left")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(sage.sage)

                        Button {
                            WKInterfaceDevice.current().play(.success)
                            if timer.bankedSeconds() < 60 {
                                showsShortSessionPrompt = true
                            } else {
                                stopAndSend()
                            }
                        } label: {
                            Text("Stop & Save")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(sage.mauve)
                        .confirmationDialog("Discard this short session?", isPresented: $showsShortSessionPrompt, titleVisibility: .visible) {
                            Button("Discard", role: .destructive) {
                                timer.cancel()
                            }
                            Button("Save anyway") {
                                stopAndSend()
                            }
                        }

                        Button {
                            WKInterfaceDevice.current().play(.click)
                            timer.cancel()
                        } label: {
                            Text("Cancel")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 8)
            }
        }
        .navigationTitle("Nursing")
    }

    private func stopAndSend() {
        if let request = timer.stopAndSave() {
            connectivity.send(request)
        }
    }

    private func sideTotal(_ label: String, seconds: Double, isActive: Bool) -> some View {
        Text("\(label) \(Self.timeText(seconds))")
            .foregroundStyle(isActive ? sage.slate : .secondary)
            .monospacedDigit()
    }

    private func displaySeconds(for side: BrightDoorWatchFeedKind, now: Date) -> Double {
        let base = side == .breastLeft ? session.leftSeconds : session.rightSeconds
        guard session.currentSide == side else { return base }
        return base + max(0, now.timeIntervalSince(session.segmentStartedAt))
    }

    private static func timeText(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
