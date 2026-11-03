import SwiftUI

/// Settings > Kids & Tracking: the Huckleberry account and import toggle,
/// and exporting a pediatrician-ready PDF for the selected kid.
struct SettingsKidsTrackingView: View {
    @Environment(HubSettings.self) private var settings
    @Environment(JackStore.self) private var jack
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(FamilyProfileStore.self) private var familyProfileStore
    @Environment(ReminderStore.self) private var reminders
    @Environment(JackGrowthStore.self) private var jackGrowth
    @Environment(JackVaccineStore.self) private var jackVaccines

    @State private var showPaywall = false

    var body: some View {
        Form {
            integrationsSection
            if settings.huckleberryImportEnabled {
                HuckleberryAccountSection()
            }
            pediatricianSection
        }
        .navigationTitle("Kids & Tracking")
        .navigationBarTitleDisplayMode(.inline)
        .hubCanvas()
        .sheet(isPresented: $showPaywall) {
            PaywallView()
        }
    }

    private var integrationsSection: some View {
        Section {
            Toggle("Import from Huckleberry", isOn: huckleberryImportBinding)
        } header: {
            Text("Integrations")
        } footer: {
            Text("When on, feeds, sleep, and diapers logged in Huckleberry are merged into \(familyProfileStore.kidName)’s log here, alongside what BrightDoor logs natively. Off shows only what's logged in BrightDoor.")
        }
    }

    private var pediatricianSection: some View {
        Section {
            if entitlements.isUnlocked(.pediatricianPDF) {
                if let pediatricianPDFURL {
                    ShareLink(item: pediatricianPDFURL) {
                        Label("Pediatrician PDF", systemImage: "doc.richtext")
                    }
                }
            } else {
                Button {
                    showPaywall = true
                } label: {
                    Label("Pediatrician PDF", systemImage: "lock.fill")
                }
            }
        } header: {
            Text("Pediatrician")
        } footer: {
            Text("A PDF of growth, vaccines, and doctor visits for \(familyProfileStore.kidName), ready to share at the next appointment.")
        }
    }

    private var huckleberryImportBinding: Binding<Bool> {
        Binding(
            get: { settings.huckleberryImportEnabled },
            set: { newValue in
                settings.setHuckleberryImportEnabled(newValue)
                Task { await jack.refreshIfSignedIn() }
            }
        )
    }

    /// Unlike the full JSON export (every record the family has), this is
    /// just the selected kid's — a pediatrician visit summary for one kid
    /// shouldn't include another kid's growth, vaccines, or doctor visits.
    private var pediatricianPDFURL: URL? {
        guard let kidID = familyProfileStore.selectedKid?.id else { return nil }
        let visits = MilestoneNote.entries(
            from: reminders.milestoneItems,
            forKidID: kidID,
            firstKidID: familyProfileStore.profile?.kids.first?.id
        ).filter { $0.kind == .doctor }
        return DataExportService.writePDFSummary(
            kidName: familyProfileStore.kidName,
            kidBirthday: familyProfileStore.kidBirthday,
            growthEntries: jackGrowth.entries(forKidID: kidID).sorted { $0.date < $1.date },
            vaccineDoses: DataExportService.exportedVaccineDoses(from: jackVaccines.records(forKidID: kidID)),
            visits: visits
        )
    }
}

#Preview("Settings Kids & Tracking") {
    NavigationStack {
        SettingsKidsTrackingView()
    }
    .hubPreview()
}
