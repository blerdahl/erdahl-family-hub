import SwiftUI
import WatchKit

/// Big-button quick logging for one kid, plus the compact glance (last
/// feed, last diaper, awake/asleep, predicted next feed) the phone already
/// computed. Shows a kid picker only when the snapshot carries more than
/// one kid.
struct WatchQuickLogView: View {
    @Environment(WatchConnectivityBridge.self) private var connectivity
    @Environment(WatchNursingTimerStore.self) private var nursingTimer
    @Environment(\.watchSagePalette) private var sage
    @Binding var selectedKidID: String

    private var kids: [BrightDoorWatchKidStatus] { connectivity.snapshot.kids }

    private var kid: BrightDoorWatchKidStatus? {
        kids.first { $0.id == selectedKidID } ?? kids.first
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if kids.count > 1 {
                    kidPicker
                }
                if let kid {
                    glance(for: kid)
                    feedButtons(for: kid)
                    diaperButtons(for: kid)
                    sleepButton(for: kid)
                        .id("watch-sleep-button")
                }
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 8)
        }
        .onAppear {
            #if DEBUG
            if WatchDemoSeed.scrollsToEnd {
                // Lets a screenshot run see the part below the fold.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    proxy.scrollTo("watch-sleep-button", anchor: .bottom)
                }
            }
            #endif
        }
        }
        .navigationTitle(kid?.name ?? "BrightDoor")
        .alert("Not logged", isPresented: rejectionPresented) {
            Button("OK", role: .cancel) { connectivity.rejectionMessage = nil }
        } message: {
            Text(connectivity.rejectionMessage ?? "")
        }
        .onChange(of: connectivity.rejectionMessage) { _, message in
            if message != nil {
                WKInterfaceDevice.current().play(.failure)
            }
        }
    }

    private var rejectionPresented: Binding<Bool> {
        Binding(
            get: { connectivity.rejectionMessage != nil },
            set: { if !$0 { connectivity.rejectionMessage = nil } }
        )
    }

    private var kidPicker: some View {
        Picker("Kid", selection: $selectedKidID) {
            ForEach(kids) { kid in
                Text(kid.name).tag(kid.id)
            }
        }
        .pickerStyle(.navigationLink)
    }

    private func glance(for kid: BrightDoorWatchKidStatus) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(kid.name)
                .font(.system(.title3, design: .serif))
                .foregroundStyle(sage.slate)
            Text(kid.awakeOrAsleepText)
                .font(.caption)
                .foregroundStyle(kid.isAsleep ? sage.mauve : sage.sage)
            if let lastFeedText = kid.lastFeedText {
                Text("Feed: \(lastFeedText)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if let lastDiaperText = kid.lastDiaperText {
                Text("Diaper: \(lastDiaperText)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if let nextFeedText = kid.nextFeedText {
                Text(nextFeedText)
                    .font(.caption2)
                    .foregroundStyle(sage.amber)
            }
            if let nextNapText = kid.nextNapText {
                Text(nextNapText)
                    .font(.caption2)
                    .foregroundStyle(sage.amber)
            }
        }
    }

    private func feedButtons(for kid: BrightDoorWatchKidStatus) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Feed").font(.caption2).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                quickButton("Bottle") { log(.feed(kidID: kid.id, kind: .bottle)) }
                quickButton("Left") { startNursing(for: kid, side: .breastLeft) }
                quickButton("Right") { startNursing(for: kid, side: .breastRight) }
            }
        }
    }

    private func diaperButtons(for kid: BrightDoorWatchKidStatus) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Diaper").font(.caption2).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                quickButton("Wet", tint: sage.amber) { log(.diaper(kidID: kid.id, kind: .wet)) }
                quickButton("Dirty", tint: sage.amber) { log(.diaper(kidID: kid.id, kind: .dirty)) }
                quickButton("Both", tint: sage.amber) { log(.diaper(kidID: kid.id, kind: .both)) }
            }
        }
    }

    private func sleepButton(for kid: BrightDoorWatchKidStatus) -> some View {
        Button {
            log(kid.isAsleep ? .sleepStop(kidID: kid.id) : .sleepStart(kidID: kid.id))
        } label: {
            Text(kid.isAsleep ? "End sleep" : "Start sleep")
                .frame(maxWidth: .infinity)
        }
        .tint(sage.mauve)
        .buttonStyle(.borderedProminent)
    }

    private func quickButton(_ title: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        // Three buttons share one row; on a 40-42 mm watch "Bottle" and
        // "Dirty" were wider than their button and got cut to "Bot…", so the
        // label shrinks to fit instead of truncating.
        Button(action: action) {
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
            .buttonStyle(.bordered)
            .tint(tint ?? sage.sage)
            .frame(maxWidth: .infinity)
    }

    private func log(_ request: BrightDoorWatchLogRequest) {
        WKInterfaceDevice.current().play(.click)
        connectivity.send(request)
    }

    private func startNursing(for kid: BrightDoorWatchKidStatus, side: BrightDoorWatchFeedKind) {
        WKInterfaceDevice.current().play(.click)
        nursingTimer.start(kidID: kid.id, side: side)
    }
}
