import SwiftUI

/// Settings > Kids & Tracking: the Huckleberry account and import toggle,
/// and exporting a pediatrician-ready PDF for the selected kid.
struct SettingsKidsTrackingView: View {
    @Environment(HubSettings.self) private var settings
    @Environment(JackStore.self) private var jack
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(FamilyProfileStore.self) private var familyProfileStore
    @Environment(ReminderStore.self) private var reminders
    @Environment(JackGrowthStore.self) private var jackGrowth
    @Environment(JackVaccineStore.self) private var jackVaccines
    @Environment(JackMemoryStore.self) private var jackMemories
    @Environment(MilestonePhotoStore.self) private var photos

    @State private var showPaywall = false
    @State private var reportPeriod: PediatricianReportPeriod = .last30Days
    @State private var pdfTarget: PDFViewerTarget?

    var body: some View {
        Form {
            integrationsSection
            if settings.huckleberryImportEnabled {
                HuckleberryAccountSection()
            }
            formulaSection
            pediatricianSection
            babyBookSection
        }
        .navigationTitle("Kids & Tracking")
        .navigationBarTitleDisplayMode(.inline)
        .hubCanvas()
        .sheet(isPresented: $showPaywall) {
            PaywallView()
        }
        .fullScreenCover(item: $pdfTarget) { target in
            PDFViewerSheet(target: target)
        }
    }

    private var integrationsSection: some View {
        Section {
            Toggle("Import from Huckleberry", isOn: huckleberryImportBinding)
        } header: {
            SageSectionHeader("Integrations")
        } footer: {
            Text("When on, feeds, sleep, and diapers logged in Huckleberry are merged into \(familyProfileStore.kidName)’s log here, alongside what BrightDoor logs natively. Off shows only what's logged in BrightDoor.")
        }
    }

    private var formulaSection: some View {
        Section {
            Stepper(
                "Low-stock threshold: \(settings.formulaLowStockThresholdDays) day\(settings.formulaLowStockThresholdDays == 1 ? "" : "s")",
                value: thresholdBinding,
                in: 1...14
            )
            TextField("Brand name (optional)", text: brandNameBinding)
        } header: {
            SageSectionHeader("Formula Supply")
        } footer: {
            Text("When formula on hand drops below this many days, BrightDoor adds “Formula” (or your brand name) to the Groceries list once.")
        }
    }

    private var thresholdBinding: Binding<Int> {
        Binding(
            get: { settings.formulaLowStockThresholdDays },
            set: { settings.setFormulaLowStockThresholdDays($0) }
        )
    }

    private var brandNameBinding: Binding<String> {
        Binding(
            get: { settings.formulaBrandName },
            set: { settings.setFormulaBrandName($0) }
        )
    }

    private var pediatricianSection: some View {
        Section {
            if entitlements.isUnlocked(.pediatricianPDF) {
                Picker("Feeding & diaper range", selection: $reportPeriod) {
                    ForEach(PediatricianReportPeriod.allCases) { period in
                        Text(period.title).tag(period)
                    }
                }
                if let pediatricianPDFURL {
                    Button {
                        pdfTarget = PDFViewerTarget(url: pediatricianPDFURL, title: "Pediatrician PDF")
                    } label: {
                        SageLabel("Pediatrician PDF", systemImage: "doc.richtext", tint: HubColor.clay)
                    }
                }
            } else {
                Button {
                    showPaywall = true
                } label: {
                    SageLabel("Pediatrician PDF", systemImage: "lock.fill", tint: HubColor.amber)
                }
            }
        } header: {
            SageSectionHeader("Pediatrician")
        } footer: {
            Text("A PDF of growth, vaccines, and doctor visits (full history) for \(familyProfileStore.kidName), plus a feeding and diaper summary for the range above, ready to share at the next appointment. Informational only — not medical advice.")
        }
    }

    private var babyBookSection: some View {
        Section {
            if entitlements.isUnlocked(.babyBookPDF) {
                if let babyBookPDFURL {
                    Button {
                        pdfTarget = PDFViewerTarget(url: babyBookPDFURL, title: "Baby Book PDF")
                    } label: {
                        SageLabel("Baby Book PDF", systemImage: "book.closed.fill", tint: HubColor.clay)
                    }
                } else {
                    Text("Log a milestone or a memory for \(familyProfileStore.kidName) to make a baby book.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                Button {
                    showPaywall = true
                } label: {
                    SageLabel("Baby Book PDF", systemImage: "lock.fill", tint: HubColor.amber)
                }
            }
        } header: {
            SageSectionHeader("Baby Book")
        } footer: {
            Text("A keepsake PDF of \(familyProfileStore.kidName)’s milestones and memories, with any photos you’ve added. BrightDoor Premium.")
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
        let (start, end) = reportPeriod.interval(endingAt: jack.clock(), calendar: jack.calendar)
        let unit = PediatricianSummaryBuilder.displayUnit(feeds: kidFeedEvents(kidID), locale: jack.calendar.locale ?? .current)
        return DataExportService.writePDFSummary(
            kidName: familyProfileStore.kidName,
            kidBirthday: familyProfileStore.kidBirthday,
            kidSex: familyProfileStore.selectedKid?.sex,
            growthEntries: jackGrowth.entries(forKidID: kidID).sorted { $0.date < $1.date },
            vaccineDoses: DataExportService.exportedVaccineDoses(from: jackVaccines.records(forKidID: kidID)),
            visits: visits,
            feedingDiaperPeriodLabel: reportPeriod.title,
            feedingSummary: PediatricianSummaryBuilder.feedingSummary(feeds: kidFeedEvents(kidID), start: start, end: end, unit: unit),
            diaperSummary: PediatricianSummaryBuilder.diaperSummary(diapers: kidDiaperEvents(kidID), start: start, end: end),
            feedingDiaperSourceNote: feedingDiaperSourceNote(kidID)
        )
    }

    /// A kid's feeding and diaper events are merged with Huckleberry only
    /// for the one kid Huckleberry actually tracks — see
    /// `FamilyProfileStore.isHuckleberryKid` and `HearthNowCard`'s identical
    /// split, so this PDF never double-counts a Huckleberry entry that was
    /// also copied into the native log, and never mixes in another kid's data.
    private func usesHuckleberryData(forKidID kidID: String) -> Bool {
        jack.isSignedIn && familyProfileStore.isHuckleberryKid(kidID)
    }

    private func kidFeedEvents(_ kidID: String) -> [JackFeedEvent] {
        usesHuckleberryData(forKidID: kidID) ? jack.feedEvents : nativeLog.feedEvents(forKidID: kidID)
    }

    private func kidDiaperEvents(_ kidID: String) -> [JackDiaperEvent] {
        usesHuckleberryData(forKidID: kidID) ? jack.diaperEvents : nativeLog.diaperEvents(forKidID: kidID)
    }

    private func feedingDiaperSourceNote(_ kidID: String) -> String {
        usesHuckleberryData(forKidID: kidID)
            ? "Feeding and diaper source: BrightDoor logged here, merged with \(familyProfileStore.kidName)’s Huckleberry account (an unofficial, read-only connection)."
            : "Feeding and diaper source: logged in BrightDoor only."
    }

    /// Milestones and memories for the selected kid, oldest first, with any
    /// photo already attached — reuses the same data `MilestonesSection` and
    /// `MemoriesSection` show, so there's nothing new to collect.
    private var babyBookPDFURL: URL? {
        guard let kidID = familyProfileStore.selectedKid?.id else { return nil }
        let milestones = MilestoneNote.entries(
            from: reminders.milestoneItems,
            forKidID: kidID,
            firstKidID: familyProfileStore.profile?.kids.first?.id
        )
        let book = BabyBookBuilder.make(
            kidName: familyProfileStore.kidName,
            birthday: familyProfileStore.kidBirthday,
            milestones: milestones,
            memories: jackMemories.entries(forKidID: kidID),
            hasPhoto: photos.hasPhoto,
            now: jack.clock(),
            calendar: jack.calendar
        )
        guard !book.isEmpty else { return nil }
        return DataExportService.writeBabyBookPDF(book: book, thumbnail: photos.thumbnail)
    }
}

#Preview("Settings Kids & Tracking") {
    NavigationStack {
        SettingsKidsTrackingView()
    }
    .hubPreview()
}
