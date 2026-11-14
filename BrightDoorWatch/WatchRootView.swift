import SwiftUI

/// Routes to the Premium upsell, an empty state, or the quick-log screen —
/// the watch never shows logging controls unless the phone's snapshot says
/// Premium is active.
struct WatchRootView: View {
    @Environment(WatchConnectivityBridge.self) private var connectivity
    @Environment(WatchNursingTimerStore.self) private var nursingTimer
    @AppStorage("watch.selectedKidID") private var storedKidID = ""

    var body: some View {
        NavigationStack {
            content
        }
        .watchSageTheme()
    }

    @ViewBuilder
    private var content: some View {
        // A persisted session has to win over the empty (not-Premium)
        // snapshot that is on screen until the phone's applicationContext
        // arrives, otherwise a relaunch would hide the timer behind the
        // upsell and the wearer could not Stop & Save or Cancel.
        if let session = nursingTimer.session {
            WatchNursingTimerView(session: session, kidName: name(forKidID: session.kidID))
        } else if !connectivity.snapshot.isPremium {
            WatchPremiumUpsellView()
        } else if connectivity.snapshot.kids.isEmpty {
            WatchEmptyKidsView()
        } else {
            WatchQuickLogView(selectedKidID: Binding(
                get: { resolvedKidID },
                set: { storedKidID = $0 }
            ))
        }
    }

    /// The nursing session resumes for the kid it was started for even if
    /// the wearer has since picked a different kid, so the name has to
    /// come from the session's own `kidID`, not `resolvedKidID`.
    private func name(forKidID kidID: String) -> String {
        connectivity.snapshot.kids.first { $0.id == kidID }?.name ?? "Child"
    }

    /// The stored choice when it still matches a kid in the latest
    /// snapshot; otherwise the phone's own selected kid, or just the first
    /// one — "let the wearer pick" only matters once there's more than one.
    private var resolvedKidID: String {
        let kids = connectivity.snapshot.kids
        if !storedKidID.isEmpty, kids.contains(where: { $0.id == storedKidID }) {
            return storedKidID
        }
        return connectivity.snapshot.selectedKidID ?? kids.first?.id ?? ""
    }
}

private struct WatchPremiumUpsellView: View {
    @Environment(\.watchSagePalette) private var sage

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Image(systemName: "applewatch")
                    .font(.title)
                    .foregroundStyle(sage.amber)
                Text("BrightDoor Premium")
                    .font(.system(.headline, design: .serif))
                    .foregroundStyle(sage.slate)
                Text("Apple Watch is a BrightDoor Premium feature. Upgrade on your iPhone.")
                    .font(.footnote)
                    .foregroundStyle(sage.slate)
                    .multilineTextAlignment(.center)
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
    }
}

private struct WatchEmptyKidsView: View {
    @Environment(\.watchSagePalette) private var sage

    var body: some View {
        VStack(spacing: 8) {
            Text("No kids yet")
                .font(.system(.headline, design: .serif))
                .foregroundStyle(sage.slate)
            Text("Add a kid in BrightDoor on your iPhone.")
                .font(.footnote)
                .foregroundStyle(sage.slate)
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}
