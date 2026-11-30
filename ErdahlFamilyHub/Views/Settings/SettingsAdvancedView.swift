import SwiftUI
import UserNotifications
import WidgetKit

/// Settings > Advanced: exporting the full data backup and deleting all
/// BrightDoor data from this phone and iCloud. Rarely needed, so it's
/// tucked behind its own row rather than sitting in the main list.
struct SettingsAdvancedView: View {
    @Environment(HubSettings.self) private var settings
    @Environment(FamilyCloud.self) private var familyCloud
    @Environment(FamilyProfileStore.self) private var familyProfileStore
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(MilestonePhotoStore.self) private var milestonePhotos
    @Environment(ReminderStore.self) private var reminders
    @Environment(JackGrowthStore.self) private var jackGrowth
    @Environment(JackVaccineStore.self) private var jackVaccines
    @Environment(JackHealthStore.self) private var jackHealth
    @Environment(JackTeethStore.self) private var jackTeeth
    @Environment(JackSolidsStore.self) private var jackSolids
    @Environment(JackNativeLogStore.self) private var jackNativeLog
    @Environment(WiFiCredentialStore.self) private var wifi
    @Environment(JackMemoryStore.self) private var jackMemories
    @Environment(NursingTimerStore.self) private var nursingTimer
    @EnvironmentObject private var familySync: FamilySyncStore

    @State private var infoMessage: String?
    @State private var showDeleteConfirmation = false
    @State private var isDeletingData = false

    var body: some View {
        Form {
            yourDataSection
        }
        .navigationTitle("Advanced")
        .navigationBarTitleDisplayMode(.inline)
        .hubCanvas()
        .infoAlert($infoMessage)
        .confirmationDialog(
            "Delete all my data?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete Everything", role: .destructive) {
                Task { await deleteAllData() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes every log, measurement, milestone, memory, and photo BrightDoor has stored for your family from this phone and iCloud. If you’re sharing with a partner, their access to this family’s data ends too. This can’t be undone.")
        }
        .disabled(isDeletingData)
    }

    private var yourDataSection: some View {
        Section {
            if let exportJSONURL {
                ShareLink(item: exportJSONURL) {
                    SageLabel("Export my data", systemImage: "square.and.arrow.up", tint: HubColor.muted)
                }
            }
            Button(role: .destructive) {
                showDeleteConfirmation = true
            } label: {
                if isDeletingData {
                    SageLabel("Deleting…", systemImage: "trash", tint: HubColor.terracotta)
                } else {
                    SageLabel("Delete all my data", systemImage: "trash", tint: HubColor.terracotta)
                }
            }
            .accessibilityIdentifier("delete-all-my-data")
        } header: {
            SageSectionHeader("Your Data")
        } footer: {
            Text("Export is a JSON file with every log, measurement, milestone, and memory BrightDoor has stored for your family. Photos aren’t included — save any you want to keep to your photo library first.")
        }
    }

    /// Everything `DataExportService.buildPayload` needs, pulled from
    /// whichever stores already hold it in memory — no extra fetch, since
    /// `FamilySyncStore` keeps all of these current while Settings is open.
    private var exportPayload: DataExportPayload {
        DataExportService.buildPayload(
            familyProfile: familyProfileStore.profile,
            growthEntries: jackGrowth.entries,
            vaccineRecords: jackVaccines.records,
            milestones: MilestoneNote.entries(from: reminders.milestoneItems),
            medicineDoses: jackHealth.doses,
            temperatureReadings: jackHealth.temperatures,
            toothRecords: jackTeeth.records,
            solidFoods: jackSolids.foods,
            nativeLogs: jackNativeLog.entries,
            memories: jackMemories.entries
        )
    }

    private var exportJSONURL: URL? {
        DataExportService.writeJSONExport(exportPayload)
    }

    /// Deletes the CloudKit side (the owner's zone and share, or just this
    /// device's participant state), then every local cache and this
    /// device's UserDefaults, then resets each store's in-memory state so
    /// the rest of Settings reflects the wipe without needing a relaunch.
    private func deleteAllData() async {
        isDeletingData = true
        let wasParticipant = familyCloud.isParticipant
        guard await familyCloud.deleteFamilyData() else {
            // iCloud still has everything, so wiping this phone now would
            // only look like a delete until the next sync restored it.
            isDeletingData = false
            familyCloud.errorMessage = nil
            infoMessage = "Couldn’t reach iCloud, so nothing was deleted. Check your connection and try again."
            return
        }
        familySync.deleteAllLocalData()
        milestonePhotos.deleteAllLocalData()
        wifi.deleteAllLocalData()
        // A running nursing timer names a child; drop it with everything else.
        nursingTimer.cancel()
        familyProfileStore.resetAfterLeavingFamily()
        DeviceSurfacesWipe.run()
        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
        }
        settings.resetAllToDefaults()
        entitlements.debugForceFreeTier = false
        isDeletingData = false
        infoMessage = wasParticipant
            ? "All your BrightDoor data has been deleted from this phone, and this phone has left the family share. Anything you added to the shared family stays with the person who set up sharing."
            : "All your BrightDoor data has been deleted from this phone and iCloud."
    }
}

/// The copies of family data that live outside the synced store: the app
/// group the widgets read (child names, last feed and sleep, the Today
/// summary, queued widget logs), scheduled and delivered notifications
/// (which name kids and partners), and running Live Activities. Without
/// this, "Delete all my data" or leaving a family left a child's name and
/// latest logs on the Lock Screen until the next relaunch rewrote them.
@MainActor
enum DeviceSurfacesWipe {
    static func run() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
        UserDefaults(suiteName: BrightDoorWidgetStore.appGroupID)?
            .removePersistentDomain(forName: BrightDoorWidgetStore.appGroupID)
        LiveActivityManager.shared.endAllActivities()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

#Preview("Settings Advanced") {
    NavigationStack {
        SettingsAdvancedView()
    }
    .hubPreview()
}
