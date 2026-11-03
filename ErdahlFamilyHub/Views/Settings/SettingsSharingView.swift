import SwiftUI

/// Settings > Sharing: inviting a partner, how lists stay in sync, and the
/// household Wi-Fi password shared with family and guests.
struct SettingsSharingView: View {
    @State private var showWiFiView = false

    var body: some View {
        Form {
            invitePartnerSection
            syncSection
            wifiSection
        }
        .navigationTitle("Sharing")
        .navigationBarTitleDisplayMode(.inline)
        .hubCanvas()
        .sheet(isPresented: $showWiFiView) {
            WiFiView()
        }
    }

    private var invitePartnerSection: some View {
        Section {
            NavigationLink {
                InvitePartnerView()
            } label: {
                Label("Invite Partner", systemImage: "person.badge.plus")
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
                    message: "Groceries, pantry, to-dos, chores, and milestones are reminders. Pantry quantity, unit, and category are notes lines. Events are calendar items. Assignment is an Assigned: line in the notes. An aisle override is an Aisle: line. Who uses this phone, appearance, and Wi-Fi stay on this phone. Diapers and feeds are read from Huckleberry."
                )
            }
        } header: {
            Text("Sync")
        }
    }

    private var wifiSection: some View {
        Section {
            Button {
                showWiFiView = true
            } label: {
                Label("Open Wi-Fi", systemImage: "wifi")
            }
            Text("Passwords stay on this phone.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } header: {
            Text("Wi-Fi")
        }
    }
}

#Preview("Settings Sharing") {
    NavigationStack {
        SettingsSharingView()
    }
    .hubPreview()
}
