import CloudKit
import SwiftUI

/// A second, direct path to inviting a partner: a dedicated screen reachable
/// from its own top-level Settings row, independent of
/// `FamilyProfileEditView`'s "Partner Access" section. It's pushed, never
/// sheeted, so there's exactly one layer of presentation between this screen
/// and the `UICloudSharingController` it hands off to — if some combination
/// of sheets/forms ever keeps a tap from reaching `invitePartner()` on the
/// Family screen again, this one still works.
struct InvitePartnerView: View {
    @Environment(FamilyCloud.self) private var familyCloud

    /// Flips to true the instant the button is tapped, before `Task` even
    /// starts running, so the spinner always shows immediately rather than
    /// waiting on `familyCloud.isSettingUp` to catch up.
    @State private var isInviting = false
    @State private var shareSetupError: String?
    @State private var fallbackShareURL: URL?

    var body: some View {
        Form {
            Section {
                if EFHCloudKit.isAvailable || isDemoInvite {
                    Button {
                        isInviting = true
                        Task { await invitePartner() }
                    } label: {
                        if isInviting || familyCloud.isSettingUp {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Setting Up…")
                            }
                        } else {
                            Label("Invite Partner", systemImage: "person.badge.plus")
                        }
                    }
                    .disabled(isInviting || familyCloud.isSettingUp)
                    .accessibilityIdentifier("invite-partner-button")

                    if let fallbackShareURL {
                        ShareLink(item: fallbackShareURL) {
                            Label("Share Invite Link", systemImage: "square.and.arrow.up")
                        }
                    }
                } else {
                    Text("Turn on iCloud for this phone to invite a partner.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Partner Access")
            } footer: {
                Text("Invites your partner to this family through their own Apple ID. Nobody shares a login.")
            }
        }
        .hubCanvas()
        .navigationTitle("Invite Partner")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Couldn’t invite a partner", isPresented: shareErrorPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(shareSetupError ?? "")
        }
    }

    private var shareErrorPresented: Binding<Bool> {
        Binding(
            get: { shareSetupError != nil },
            set: { if !$0 { shareSetupError = nil } }
        )
    }

    private var isDemoInvite: Bool {
        #if DEBUG
        DemoSeed.isActive
        #else
        false
        #endif
    }

    private func invitePartner() async {
        defer { isInviting = false }
        #if DEBUG
        if DemoSeed.isActive {
            fallbackShareURL = URL(string: "https://brightdoor.app/join-demo")
            return
        }
        #endif
        switch await familyCloud.createOrFetchShare() {
        case .success(let share):
            guard let container = familyCloud.sharingContainer else {
                shareSetupError = FamilyCloud.ShareError.entitlementDisabled.alertMessage
                return
            }
            CloudSharingPresenter.present(share: share, container: container) { error in
                shareSetupError = FamilyCloud.ShareError.message(for: error)
                // The share itself was already created/fetched successfully;
                // only presenting the system sheet failed, so a direct link
                // to the same share still lets a partner join.
                fallbackShareURL = share.url
            }
        case .failure(let error):
            shareSetupError = error.alertMessage
        }
    }
}

#Preview("Invite Partner") {
    NavigationStack {
        InvitePartnerView()
    }
    .hubPreview()
}
