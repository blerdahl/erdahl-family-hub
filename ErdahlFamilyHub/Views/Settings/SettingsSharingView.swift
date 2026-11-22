import SwiftUI

/// Settings > Sharing: inviting a partner, how lists stay in sync, the
/// household Wi-Fi password shared with family and guests, and leaving the
/// family share.
struct SettingsSharingView: View {
    @Environment(FamilyCloud.self) private var familyCloud
    @Environment(FamilyProfileStore.self) private var familyProfileStore
    @Environment(MilestonePhotoStore.self) private var milestonePhotos
    @Environment(HubSettings.self) private var settings
    @EnvironmentObject private var familySync: FamilySyncStore

    @State private var showWiFiView = false
    @State private var showLeaveConfirmation = false
    @State private var isLeaving = false
    @State private var leaveErrorMessage: String?

    var body: some View {
        Form {
            invitePartnerSection
            syncSection
            wifiSection
            leaveFamilySection
        }
        .navigationTitle("Sharing")
        .navigationBarTitleDisplayMode(.inline)
        .hubCanvas()
        .sheet(isPresented: $showWiFiView) {
            WiFiView()
        }
        .confirmationDialog(
            leaveConfirmationTitle,
            isPresented: $showLeaveConfirmation,
            titleVisibility: .visible
        ) {
            Button(leaveActionTitle, role: .destructive) {
                Task { await leaveFamily() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(leaveConfirmationMessage)
        }
        .alert("Couldn’t leave family", isPresented: leaveErrorPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(leaveErrorMessage ?? "")
        }
        .disabled(isLeaving)
    }

    private var invitePartnerSection: some View {
        Section {
            NavigationLink {
                InvitePartnerView()
            } label: {
                SageLabel("Invite Partner", systemImage: "person.badge.plus", tint: HubColor.dustyBlue)
            }
        } footer: {
            Text("A direct way to invite a partner if the one on the Family screen doesn't respond.")
        }
    }

    private var syncSection: some View {
        Section {
            HStack {
                Text("How lists stay shared")
                Spacer()
                InfoButton(
                    title: "How lists stay shared",
                    message: "Groceries, pantry, to-dos, chores, and milestones are reminders. Pantry quantity, unit, and category are notes lines. Events are calendar items. Assignment is an Assigned: line in the notes. An aisle override is an Aisle: line. Who uses this phone, appearance, and Wi-Fi stay on this phone. Diapers and feeds are logged in BrightDoor and synced like everything else."
                )
            }
        } header: {
            SageSectionHeader("Sync")
        }
    }

    private var wifiSection: some View {
        Section {
            Button {
                showWiFiView = true
            } label: {
                SageLabel("Open Wi-Fi", systemImage: "wifi", tint: HubColor.dustyBlue)
            }
            Text("Passwords stay on this phone.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } header: {
            SageSectionHeader("Wi-Fi")
        }
    }

    private var leaveFamilySection: some View {
        Section {
            Button(role: .destructive) {
                showLeaveConfirmation = true
            } label: {
                if isLeaving {
                    SageLabel("Leaving…", systemImage: "rectangle.portrait.and.arrow.right", tint: HubColor.terracotta)
                } else {
                    SageLabel("Leave Family", systemImage: "rectangle.portrait.and.arrow.right", tint: HubColor.terracotta)
                }
            }
        } footer: {
            Text(
                familyCloud.isParticipant
                    ? "Stop seeing this family's data on this phone and go back to setup."
                    : "Stop sharing this family with everyone invited, and go back to setup on this phone."
            )
        }
    }

    private var leaveActionTitle: String {
        familyCloud.isParticipant ? "Leave Family" : "Stop Sharing & Leave"
    }

    private var leaveConfirmationTitle: String {
        familyCloud.isParticipant ? "Leave this family?" : "Stop sharing with everyone?"
    }

    private var leaveConfirmationMessage: String {
        if familyCloud.isParticipant {
            return "You'll stop seeing this family's reminders, calendar, and data on this phone and will need a new invite to rejoin. The family's data isn't deleted — it stays with whoever set it up."
        } else {
            return "This phone set up this family's sharing, so leaving stops sharing it with everyone you've invited — they'll lose access right away. This phone goes back to setup. Your family's data stays in your iCloud account (to erase it, use “Delete all my data” in Settings > Advanced). Stopping sharing can't be undone."
        }
    }

    private var leaveErrorPresented: Binding<Bool> {
        Binding(
            get: { leaveErrorMessage != nil },
            set: { if !$0 { leaveErrorMessage = nil } }
        )
    }

    /// Revokes sharing in CloudKit (the owner's zone and its records stay
    /// put — see `FamilyCloud.leaveFamily()`), then clears this phone's own
    /// cached copy of the family's data and sends it back to onboarding,
    /// the same as a fresh install.
    private func leaveFamily() async {
        isLeaving = true
        defer { isLeaving = false }
        switch await familyCloud.leaveFamily() {
        case .success:
            familySync.deleteAllLocalData()
            milestonePhotos.deleteAllLocalData()
            DeviceSurfacesWipe.run()
            settings.setHouseholdPerson(nil)
            familyProfileStore.resetAfterLeavingFamily()
        case .failure(let error):
            leaveErrorMessage = error.alertMessage
        }
    }
}

#Preview("Settings Sharing") {
    NavigationStack {
        SettingsSharingView()
    }
    .hubPreview()
}
