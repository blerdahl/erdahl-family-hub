import XCTest
import SwiftUI
import UIKit
@testable import ErdahlFamilyHub

/// Broad scenario-test round: PDF export builders with empty and large
/// datasets, `FamilySyncStore`'s pure (offline-safe) key/merge helpers, and
/// WCAG contrast ratios for the Nordic Sage palette's key token pairs in
/// both light and dark mode.
final class ScenarioSyncThemeTests: XCTestCase {
    // MARK: - 14. PDF export builders

    /// `UIGraphicsPDFRenderer` is pure CoreGraphics — it needs no window or
    /// scene — but a bare XCTest runner process (no app UI at all) has been
    /// observed to hand back empty `Data` from `pdfData(actions:)` on some
    /// headless CI simulators, even for a trivial one-page document with no
    /// BrightDoor drawing code involved at all. Probe that baseline before
    /// trusting a PDF-emptiness assertion: if the bare renderer is already
    /// empty here, the test host can't render PDFs at all and the failure
    /// isn't about BrightDoor's export code, so the real assertions below
    /// are skipped with a clear reason. If the bare renderer *does* produce
    /// data, the real assertions run as normal — a BrightDoor PDF coming
    /// back empty in that case is a genuine bug, not a host limitation.
    private func pdfRendererProducesDataInThisHost() -> Bool {
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 100, height: 100))
        let data = renderer.pdfData { context in
            context.beginPage()
            UIColor.black.setFill()
            UIBezierPath(rect: CGRect(x: 0, y: 0, width: 10, height: 10)).fill()
        }
        return !data.isEmpty
    }

    func testPediatricianPDFRendersNonEmptyDataForEmptyAndLargeDatasets() throws {
        try XCTSkipUnless(pdfRendererProducesDataInThisHost(), "UIGraphicsPDFRenderer returns empty Data for any document in this test host (no app UI) — a host limitation, not a BrightDoor PDF bug")
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let emptyURL = DataExportService.writePDFSummary(
            kidName: "Ada", kidBirthday: nil, kidSex: nil, growthEntries: [], vaccineDoses: [], visits: [],
            feedingDiaperPeriodLabel: "Last 7 days",
            feedingSummary: PediatricianSummaryBuilder.feedingSummary(feeds: [], start: base, end: base, unit: .oz),
            diaperSummary: PediatricianSummaryBuilder.diaperSummary(diapers: [], start: base, end: base),
            diaperDetailSummary: PediatricianSummaryBuilder.diaperDetailSummary(diapers: [], start: base, end: base),
            feedingDiaperSourceNote: "Logged in BrightDoor only."
        )
        let emptyURLValue = try XCTUnwrap(emptyURL, "Expected the empty-data pediatrician PDF to write a file")
        let emptyData = try Data(contentsOf: emptyURLValue)
        XCTAssertGreaterThan(emptyData.count, 0)

        var growthEntries: [GrowthEntry] = []
        for i in 0..<200 {
            var entry = GrowthEntry.create(kidID: "kid-1", date: base.addingTimeInterval(TimeInterval(i) * 86400))
            entry.weightOunces = 120 + Double(i)
            entry.lengthInches = 20 + Double(i) * 0.1
            growthEntries.append(entry)
        }
        var vaccineDoses: [DataExportService.ExportedVaccineDose] = []
        for i in 0..<100 {
            vaccineDoses.append(DataExportService.ExportedVaccineDose(vaccineName: "Vaccine \(i)", doseLabel: "Dose \(i % 3 + 1)", givenDate: base.addingTimeInterval(TimeInterval(i) * 86400), note: ""))
        }
        let largeURL = DataExportService.writePDFSummary(
            kidName: "Ada", kidBirthday: base, kidSex: .female, growthEntries: growthEntries, vaccineDoses: vaccineDoses, visits: [],
            feedingDiaperPeriodLabel: "All time",
            feedingSummary: PediatricianSummaryBuilder.feedingSummary(feeds: [], start: nil, end: base, unit: .oz),
            diaperSummary: PediatricianSummaryBuilder.diaperSummary(diapers: [], start: nil, end: base),
            diaperDetailSummary: PediatricianSummaryBuilder.diaperDetailSummary(diapers: [], start: nil, end: base),
            feedingDiaperSourceNote: "Logged in BrightDoor only."
        )
        let largeURLValue = try XCTUnwrap(largeURL, "Expected the large-data pediatrician PDF to write a file")
        let largeData = try Data(contentsOf: largeURLValue)
        XCTAssertGreaterThan(largeData.count, 1000, "expected a multi-page PDF with 200 growth rows and 100 vaccine rows to be substantial")
    }

    func testBabyBookPDFRendersForEmptyAndLargeBooks() throws {
        try XCTSkipUnless(pdfRendererProducesDataInThisHost(), "UIGraphicsPDFRenderer returns empty Data for any document in this test host (no app UI) — a host limitation, not a BrightDoor PDF bug")
        let birthdate = Date(timeIntervalSince1970: 1_700_000_000)
        let emptyBook = BabyBookBuilder.make(kidName: "Ada", birthday: birthdate, milestones: [], memories: [], hasPhoto: { _ in false }, now: birthdate, calendar: .current)
        let emptyURL = try XCTUnwrap(DataExportService.writeBabyBookPDF(book: emptyBook, thumbnail: { _ in nil }))
        XCTAssertGreaterThan(try Data(contentsOf: emptyURL).count, 0)

        var milestones: [MilestoneEntry] = []
        var memories: [MemoryEntry] = []
        for i in 0..<150 {
            milestones.append(MilestoneEntry(id: "m\(i)", kind: .first, date: birthdate.addingTimeInterval(TimeInterval(i) * 86400), includesTime: false, value: "Milestone \(i)", note: "", eventID: nil, weightPounds: nil))
            memories.append(MemoryEntry(id: "mem\(i)", kidID: "kid-1", title: "Memory \(i)", date: birthdate.addingTimeInterval(TimeInterval(i) * 86400), note: ""))
        }
        let largeBook = BabyBookBuilder.make(kidName: "Ada", birthday: birthdate, milestones: milestones, memories: memories, hasPhoto: { _ in false }, now: birthdate, calendar: .current)
        XCTAssertEqual(largeBook.milestoneCount, 150)
        XCTAssertEqual(largeBook.memoryCount, 150)
        let largeURL = try XCTUnwrap(DataExportService.writeBabyBookPDF(book: largeBook, thumbnail: { _ in nil }))
        XCTAssertGreaterThan(try Data(contentsOf: largeURL).count, 1000)
    }

    func testDataExportPayloadRoundTripsThroughJSONForEmptyAndLargeData() throws {
        let emptyPayload = DataExportService.buildPayload(
            familyProfile: nil, growthEntries: [], vaccineRecords: [:], milestones: [], medicineDoses: [],
            temperatureReadings: [], toothRecords: [:], solidFoods: [], nativeLogs: [], memories: []
        )
        let emptyURL = try XCTUnwrap(DataExportService.writeJSONExport(emptyPayload), "Expected the empty export to write a JSON file")
        XCTAssertGreaterThan(try Data(contentsOf: emptyURL).count, 0)

        let base = Date(timeIntervalSince1970: 1_700_000_000)
        var growthEntries: [GrowthEntry] = []
        var nativeLogs: [NativeLogEntry] = []
        var memories: [MemoryEntry] = []
        for i in 0..<1000 {
            growthEntries.append(GrowthEntry.create(kidID: "kid-1", date: base.addingTimeInterval(TimeInterval(i) * 3600)))
            nativeLogs.append(NativeLogEntry.diaper(id: "d\(i)", kidID: "kid-1", start: base.addingTimeInterval(TimeInterval(i) * 60), kind: .pee))
            memories.append(MemoryEntry(id: "mem\(i)", kidID: "kid-1", title: "Memory \(i)", date: base.addingTimeInterval(TimeInterval(i) * 3600), note: ""))
        }
        let largePayload = DataExportService.buildPayload(
            familyProfile: nil, growthEntries: growthEntries, vaccineRecords: [:], milestones: [], medicineDoses: [],
            temperatureReadings: [], toothRecords: [:], solidFoods: [], nativeLogs: nativeLogs, memories: memories
        )
        XCTAssertEqual(largePayload.growthEntries.count, 1000)
        XCTAssertEqual(largePayload.nativeLogs.count, 1000)
        XCTAssertEqual(largePayload.memories.count, 1000)

        let largeURL = try XCTUnwrap(DataExportService.writeJSONExport(largePayload), "Expected the large export to write a JSON file")
        let largeData = try Data(contentsOf: largeURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(DataExportPayload.self, from: largeData)
        XCTAssertEqual(decoded.growthEntries.count, 1000)
        XCTAssertEqual(decoded.nativeLogs.count, 1000)
        XCTAssertEqual(decoded.memories.count, 1000)
    }

    /// A diaper logged with every optional Huckleberry-style detail set
    /// round-trips through the same iso8601 JSON encoding
    /// `JackNativeLogStore` uses, matching `JackNativeLogStore.encoder`/
    /// `.decoder`.
    func testDiaperWithAllOptionalDetailsRoundTripsThroughJSON() throws {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let entry = NativeLogEntry.diaper(
            id: "d1",
            kidID: "kid-1",
            start: base,
            kind: .both,
            stoolColor: .green,
            consistency: .formed,
            wetAmount: .medium,
            dirtyAmount: .large,
            hasRash: true,
            note: "A little more than usual"
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(entry)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(NativeLogEntry.self, from: data)

        XCTAssertEqual(decoded.diaper?.kind, .both)
        XCTAssertEqual(decoded.diaper?.stoolColor, .green)
        XCTAssertEqual(decoded.diaper?.consistency, .formed)
        XCTAssertEqual(decoded.diaper?.wetAmount, .medium)
        XCTAssertEqual(decoded.diaper?.dirtyAmount, .large)
        XCTAssertEqual(decoded.diaper?.hasRash, true)
        XCTAssertEqual(decoded.diaper?.note, "A little more than usual")
    }

    /// A payload saved before any of the optional detail fields existed —
    /// just `kind`, no `loggedBy` either — must still decode, with every
    /// new field nil, so an older record (or one written by a Watch/Siri/
    /// widget quick log, which never sets these) keeps working.
    func testOldDiaperPayloadWithOnlyKindDecodesNewFieldsAsNil() throws {
        let json = """
        {
            "id": "legacy-1",
            "kidID": "kid-1",
            "kind": "diaper",
            "start": "2023-11-14T12:00:00Z",
            "source": "native",
            "diaper": { "kind": "poo" }
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(NativeLogEntry.self, from: Data(json.utf8))

        XCTAssertEqual(decoded.diaper?.kind, .poo)
        XCTAssertNil(decoded.diaper?.stoolColor)
        XCTAssertNil(decoded.diaper?.consistency)
        XCTAssertNil(decoded.diaper?.wetAmount)
        XCTAssertNil(decoded.diaper?.dirtyAmount)
        XCTAssertNil(decoded.diaper?.hasRash)
        XCTAssertNil(decoded.diaper?.note)
        XCTAssertNil(decoded.loggedBy)
    }

    // MARK: - 15. CloudKit sync pure helpers (FamilySyncStore's offline-safe surface)

    func testFamilyExtraRecordLatestUpdateAcrossManyKeyPrefixesAndRecordCounts() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        var records: [String: FamilyExtraRecord] = [:]
        for i in 0..<50 {
            let prefix = i % 3 == 0 ? "assignee:" : (i % 3 == 1 ? "aisle:" : "growth:")
            let key = "\(prefix)item-\(i)"
            records[key] = FamilyExtraRecord(key: key, payload: "{}", updatedAt: base.addingTimeInterval(TimeInterval(i)))
        }

        for prefix in ["assignee:", "aisle:", "growth:"] {
            let matchingIndexes = (0..<50).filter { i -> Bool in
                let computedPrefix = i % 3 == 0 ? "assignee:" : (i % 3 == 1 ? "aisle:" : "growth:")
                return computedPrefix == prefix
            }
            let expectedMax = matchingIndexes.max()!
            XCTAssertEqual(records.latestUpdate(keyPrefix: prefix), base.addingTimeInterval(TimeInterval(expectedMax)), "prefix=\(prefix)")
        }
        XCTAssertNil(records.latestUpdate(keyPrefix: "nonexistent:"))
        XCTAssertNil([String: FamilyExtraRecord]().latestUpdate(keyPrefix: "anything:"))
    }

    func testFormulaSupplyKidIDRoundTripsAcrossManyKidIDsAndRejectsOtherKeys() {
        let kidIDs = ["kid-1", "kid-two", "a-very-long-kid-identifier-123", ""]
        for kidID in kidIDs {
            let key = FamilySyncKey.formulaSupply(kidID)
            XCTAssertEqual(FamilySyncKey.formulaSupplyKidID(fromKey: key), kidID, "kidID=\(kidID)")
        }
        XCTAssertNil(FamilySyncKey.formulaSupplyKidID(fromKey: "assignee:some-id"))
        XCTAssertNil(FamilySyncKey.formulaSupplyKidID(fromKey: "notformulasupply:kid-1"))
    }

    func testFamilySyncKeyBuildersProduceDistinctKeysAcrossManyIDs() {
        let ids = ["r1", "r2", "r3"]
        for id in ids {
            let keys = [
                FamilySyncKey.assignee(id), FamilySyncKey.useBy(id), FamilySyncKey.choreAssignee(id),
                FamilySyncKey.aisle(id), FamilySyncKey.milestone(id), FamilySyncKey.growth(id),
                FamilySyncKey.solidFood(id), FamilySyncKey.medicineDose(id), FamilySyncKey.temperature(id),
                FamilySyncKey.medicineInterval(id), FamilySyncKey.memory(id), FamilySyncKey.sectionPin(id),
                FamilySyncKey.nativeLog(id), FamilySyncKey.formulaSupply(id)
            ]
            XCTAssertEqual(Set(keys).count, keys.count, "id=\(id): expected every key builder to produce a distinct key")
        }
    }

    func testVaccineAndToothKeysDisambiguateByKidIDAcrossManyCombinations() {
        let itemIDs = ["item-1", "item-2"]
        let kidIDs = ["kid-a", "kid-b"]
        var allKeys: Set<String> = []
        for itemID in itemIDs {
            for kidID in kidIDs {
                allKeys.insert(FamilySyncKey.vaccine(itemID, kidID: kidID))
                allKeys.insert(FamilySyncKey.tooth(itemID, kidID: kidID))
            }
        }
        // 2 items x 2 kids x 2 key kinds, all distinct.
        XCTAssertEqual(allKeys.count, itemIDs.count * kidIDs.count * 2)
    }

    // MARK: - 16. Theme contrast (WCAG ratios for key Nordic Sage token pairs)

    private func relativeLuminance(_ color: UIColor) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        func channel(_ c: CGFloat) -> Double {
            let v = Double(c)
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }

    private func contrastRatio(_ a: UIColor, _ b: UIColor) -> Double {
        let l1 = relativeLuminance(a) + 0.05
        let l2 = relativeLuminance(b) + 0.05
        return l1 > l2 ? l1 / l2 : l2 / l1
    }

    private func resolved(_ color: Color, scheme: ColorScheme) -> UIColor {
        UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light))
    }

    /// Alpha-composites `foreground` over an opaque `background`, so a
    /// translucent wash color (e.g. `.opacity(0.12)`) is measured as it will
    /// actually render rather than against its own (mostly-transparent)
    /// luminance.
    private func composite(_ foreground: UIColor, over background: UIColor) -> UIColor {
        var fr: CGFloat = 0, fg: CGFloat = 0, fb: CGFloat = 0, fa: CGFloat = 0
        var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, ba: CGFloat = 0
        foreground.getRed(&fr, green: &fg, blue: &fb, alpha: &fa)
        background.getRed(&br, green: &bg, blue: &bb, alpha: &ba)
        let r = fr * fa + br * (1 - fa)
        let g = fg * fa + bg * (1 - fa)
        let b = fb * fa + bb * (1 - fa)
        return UIColor(red: r, green: g, blue: b, alpha: 1)
    }

    /// Primary body-text pairs: WCAG AA for normal text is 4.5:1.
    func testPrimaryTextPairsMeetWCAGBodyTextContrastInLightAndDarkMode() {
        let pairs: [(name: String, fg: Color, bg: Color)] = [
            ("ink on canvas", HubColor.ink, HubColor.canvas),
            ("ink on card", HubColor.ink, HubColor.card),
            ("muted on canvas", HubColor.muted, HubColor.canvas)
        ]
        for scheme in [ColorScheme.light, .dark] {
            for pair in pairs {
                let ratio = contrastRatio(resolved(pair.fg, scheme: scheme), resolved(pair.bg, scheme: scheme))
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(pair.name) in \(scheme) scored \(ratio) — below WCAG AA body text (4.5:1)")
            }
        }
    }

    /// White text/icons on a `.deepened` solid accent fill (e.g.
    /// `SageSummaryTile`'s bold value label) — treated as large/bold UI text,
    /// WCAG's 3:1 bar.
    func testWhiteOnDeepenedAccentFillsMeetsIconAndLargeTextContrastInBothSchemes() {
        let fills: [(name: String, color: Color)] = [("sage", HubColor.sage), ("amber", HubColor.amber), ("plum", HubColor.plum)]
        for scheme in [ColorScheme.light, .dark] {
            for fill in fills {
                let deepened = fill.color.deepened(by: 0.2, scheme: scheme)
                let ratio = contrastRatio(.white, resolved(deepened, scheme: scheme))
                XCTAssertGreaterThanOrEqual(ratio, 3.0, "white on deepened \(fill.name) in \(scheme) scored \(ratio) — below WCAG's 3:1 bar")
            }
        }
    }

    /// `readableOnLight` text against its own faint wash (e.g. a stat pill's
    /// tinted label on a lightly-tinted background).
    func testReadableOnLightOutputsMeetContrastAgainstTheirOwnFaintWashInBothSchemes() {
        let accents: [(name: String, color: Color)] = [("sage", HubColor.sage), ("amber", HubColor.amber), ("terracotta", HubColor.terracotta), ("plum", HubColor.plum)]
        for scheme in [ColorScheme.light, .dark] {
            for accent in accents {
                let washOverCanvas = composite(resolved(accent.color.opacity(0.12), scheme: scheme), over: resolved(HubColor.canvas, scheme: scheme))
                let text = resolved(accent.color.readableOnLight(by: 0.22, scheme: scheme), scheme: scheme)
                let ratio = contrastRatio(text, washOverCanvas)
                XCTAssertGreaterThanOrEqual(ratio, 3.0, "\(accent.name) readableOnLight text on its own wash in \(scheme) scored \(ratio) — below WCAG's 3:1 bar")
            }
        }
    }
}
