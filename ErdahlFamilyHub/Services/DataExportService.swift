import Foundation
import UIKit

/// Everything "Export my data" in Settings bundles into one JSON file —
/// every `FamilySyncStore`-backed record this family has, laid out as
/// plain Codable structs rather than the raw key/value payloads so the
/// file is human-readable on its own.
struct DataExportPayload: Codable {
    var exportedAt: Date
    var family: FamilyProfile?
    var growthEntries: [GrowthEntry]
    var vaccineDoses: [DataExportService.ExportedVaccineDose]
    var milestones: [DataExportService.ExportedMilestone]
    var medicineDoses: [MedicineDoseRecord]
    var temperatureReadings: [TemperatureReading]
    var teeth: [DataExportService.ExportedTooth]
    var solidFoods: [SolidFoodEntry]
    var nativeLogs: [NativeLogEntry]
    var memories: [MemoryEntry]
}

/// Builds `DataExportPayload` from each store's already-loaded data and
/// renders it either as a JSON file or, for the subset a pediatrician
/// actually asks about, a short PDF summary. Both writers hand back a
/// temporary file URL for `ShareLink`; nothing here talks to the network.
enum DataExportService {
    struct ExportedVaccineDose: Codable {
        var vaccineName: String
        var doseLabel: String
        var givenDate: Date
        var note: String
    }

    struct ExportedMilestone: Codable {
        var kind: String
        var date: Date
        var value: String
        var note: String
    }

    struct ExportedTooth: Codable {
        var name: String
        var eruptedDate: Date
    }

    static func buildPayload(
        familyProfile: FamilyProfile?,
        growthEntries: [GrowthEntry],
        vaccineRecords: [String: VaccineDoseRecord],
        milestones: [MilestoneEntry],
        medicineDoses: [MedicineDoseRecord],
        temperatureReadings: [TemperatureReading],
        toothRecords: [String: ToothEruptionRecord],
        solidFoods: [SolidFoodEntry],
        nativeLogs: [NativeLogEntry],
        memories: [MemoryEntry]
    ) -> DataExportPayload {
        DataExportPayload(
            exportedAt: Date(),
            family: familyProfile,
            growthEntries: growthEntries.sorted { $0.date < $1.date },
            vaccineDoses: exportedVaccineDoses(from: vaccineRecords),
            milestones: milestones.map {
                ExportedMilestone(kind: $0.kind.title, date: $0.date, value: $0.value, note: $0.note)
            },
            medicineDoses: medicineDoses,
            temperatureReadings: temperatureReadings,
            teeth: exportedTeeth(from: toothRecords),
            solidFoods: solidFoods,
            nativeLogs: nativeLogs,
            memories: memories
        )
    }

    static func exportedVaccineDoses(from records: [String: VaccineDoseRecord]) -> [ExportedVaccineDose] {
        records.values
            .compactMap { record -> ExportedVaccineDose? in
                guard let item = JackVaccineSchedule.items.first(where: { $0.id == record.itemID }) else { return nil }
                return ExportedVaccineDose(vaccineName: item.vaccineName, doseLabel: item.doseLabel, givenDate: record.givenDate, note: record.note)
            }
            .sorted { $0.givenDate < $1.givenDate }
    }

    static func exportedTeeth(from records: [String: ToothEruptionRecord]) -> [ExportedTooth] {
        records.values
            .compactMap { record -> ExportedTooth? in
                guard let tooth = JackToothChart.all.first(where: { $0.id == record.toothID }) else { return nil }
                return ExportedTooth(name: tooth.name, eruptedDate: record.eruptedDate)
            }
            .sorted { $0.eruptedDate < $1.eruptedDate }
    }

    /// Writes the full export as pretty-printed JSON to a temporary file,
    /// overwriting any previous export of the same name.
    static func writeJSONExport(_ payload: DataExportPayload) -> URL? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(payload) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("BrightDoor-Export.json")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    /// A clinical, doctor-ready PDF with what a pediatrician's visit needs:
    /// growth measurements, vaccines given, logged doctor visits (full
    /// history, same as before), plus a feeding/diaper summary scoped to
    /// `feedingDiaperPeriodLabel` — see `PediatricianReportPeriod`. Laid out
    /// with `BrandPDFCanvas` so every page carries the BrightDoor mark and
    /// Nordic Sage palette and a "Page X of Y" footer.
    static func writePDFSummary(
        kidName: String,
        kidBirthday: Date?,
        kidSex: ChildSex?,
        growthEntries: [GrowthEntry],
        vaccineDoses: [ExportedVaccineDose],
        visits: [MilestoneEntry],
        feedingDiaperPeriodLabel: String,
        feedingSummary: PediatricianFeedingSummary,
        diaperSummary: PediatricianDiaperSummary,
        diaperDetailSummary: PediatricianDiaperDetailSummary,
        feedingDiaperSourceNote: String
    ) -> URL? {
        let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792)
        let margin: CGFloat = 50
        let fileName = "BrightDoor-\(kidName)-Summary.pdf".replacingOccurrences(of: " ", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)

        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium
        let generatedText = "Generated \(dateFormatter.string(from: Date()))"

        let data = BrandPDFCanvas.renderTwoPass(
            pageRect: pageRect,
            margin: margin,
            documentTitle: "Pediatrician Summary",
            childName: kidName,
            generatedText: generatedText,
            accent: BrandPDF.sage
        ) { page, context in
            page.text("\(kidName)’s Health Summary", font: BrandPDF.Font.pageTitle, spacing: 4, context: context)

            var subtitleParts: [String] = []
            if let kidBirthday {
                subtitleParts.append("Date of birth \(dateFormatter.string(from: kidBirthday))")
                if let ageLabel = MilestoneNote.ageLabel(from: kidBirthday, to: Date(), calendar: .current) {
                    subtitleParts.append("Age \(ageLabel)")
                }
            }
            subtitleParts.append("Report range: \(feedingDiaperPeriodLabel)")
            page.text(subtitleParts.joined(separator: "  ·  "), font: BrandPDF.Font.pageSubtitle, color: BrandPDF.slateMuted, spacing: 2, context: context)
            page.text(
                "\(generatedText) by BrightDoor. General record only — not a substitute for clinical records or medical advice.",
                font: BrandPDF.Font.caption,
                color: BrandPDF.slateFaint,
                spacing: 16,
                context: context
            )

            let sortedGrowth = growthEntries.sorted { $0.date < $1.date }
            page.statTiles([
                BrandPDFStat(value: "\(feedingSummary.totalFeeds)", label: "Feeds logged", accent: BrandPDF.sage),
                BrandPDFStat(value: feedingSummary.bottleTotalText ?? "—", label: "Bottle total", accent: BrandPDF.amber),
                BrandPDFStat(value: feedingSummary.nursingTotalDurationText ?? "—", label: "Nursing total", accent: BrandPDF.terracotta),
                BrandPDFStat(value: "\(diaperSummary.total)", label: "Diapers logged", accent: BrandPDF.mauve),
                BrandPDFStat(value: "\(sortedGrowth.count)", label: "Growth checks", accent: BrandPDF.sage),
                BrandPDFStat(value: "\(vaccineDoses.count)", label: "Vaccine doses", accent: BrandPDF.amber)
            ], context: context)

            page.sectionHeader("Growth", accent: BrandPDF.sage, context: context)
            page.table(
                headers: ["Date", "Weight", "Length", "Head", "WHO percentile"],
                rows: sortedGrowth.map { entry in
                    [
                        dateFormatter.string(from: entry.date),
                        entry.weightOunces.map { GrowthUnits.weightText(ounces: $0) } ?? "—",
                        entry.lengthInches.map { GrowthUnits.lengthText(inches: $0) } ?? "—",
                        entry.headCircumferenceInches.map { GrowthUnits.headCircumferenceText(inches: $0) } ?? "—",
                        growthPercentileText(entry, kidBirthday: kidBirthday, kidSex: kidSex)
                    ]
                },
                colFractions: [0.16, 0.22, 0.2, 0.17, 0.25],
                accent: BrandPDF.sage,
                emptyText: "No growth measurements logged.",
                context: context
            )
            if kidSex == nil, !sortedGrowth.isEmpty {
                page.text(
                    "Set \(kidName)’s sex in the family profile to see WHO growth percentiles here.",
                    font: BrandPDF.Font.caption,
                    color: BrandPDF.slateMuted,
                    spacing: 8,
                    context: context
                )
            }

            page.sectionHeader("Vaccines given", accent: BrandPDF.amber, context: context)
            page.table(
                headers: ["Date", "Vaccine", "Dose", "Note"],
                rows: vaccineDoses.map { dose in
                    [dateFormatter.string(from: dose.givenDate), dose.vaccineName, dose.doseLabel, dose.note.isEmpty ? "—" : dose.note]
                },
                colFractions: [0.18, 0.28, 0.16, 0.38],
                accent: BrandPDF.amber,
                emptyText: "No vaccine doses logged.",
                context: context
            )

            page.sectionHeader("Doctor visits", accent: BrandPDF.terracotta, context: context)
            let sortedVisits = visits.sorted { $0.date < $1.date }
            page.table(
                headers: ["Date", "Visit", "Note"],
                rows: sortedVisits.map { visit in
                    [dateFormatter.string(from: visit.date), visit.value.isEmpty ? "Visit" : visit.value, visit.note.isEmpty ? "—" : visit.note]
                },
                colFractions: [0.2, 0.32, 0.48],
                accent: BrandPDF.terracotta,
                emptyText: "No doctor visits logged.",
                context: context
            )

            page.sectionHeader("Feeding and diapers (\(feedingDiaperPeriodLabel))", accent: BrandPDF.mauve, context: context)
            page.keyValueRows(feedingDiaperRows(feedingSummary: feedingSummary, diaperSummary: diaperSummary), context: context)
            if !feedingSummary.isEmpty {
                page.barChart(
                    title: "Feeds by type",
                    bars: [
                        BrandPDFBar(label: "Bottle", value: Double(feedingSummary.bottleFeeds), accent: BrandPDF.amber),
                        BrandPDFBar(label: "Nursing", value: Double(feedingSummary.breastFeeds), accent: BrandPDF.sage),
                        BrandPDFBar(label: "Solids", value: Double(feedingSummary.solidFeeds), accent: BrandPDF.terracotta)
                    ],
                    context: context
                )
            }
            if !diaperSummary.isEmpty {
                page.barChart(
                    title: "Diapers by type",
                    bars: [
                        BrandPDFBar(label: "Wet", value: Double(diaperSummary.wetOnly), accent: BrandPDF.sage),
                        BrandPDFBar(label: "Dirty", value: Double(diaperSummary.dirtyOnly), accent: BrandPDF.terracotta),
                        BrandPDFBar(label: "Both", value: Double(diaperSummary.both), accent: BrandPDF.mauve),
                        BrandPDFBar(label: "Dry", value: Double(diaperSummary.dry), accent: BrandPDF.amber)
                    ],
                    context: context
                )
            }
            page.text(feedingDiaperSourceNote, font: BrandPDF.Font.caption, color: BrandPDF.slateFaint, spacing: 2, context: context)
            page.text(
                "Counts reflect only what was logged — a feed or diaper that wasn't logged isn't counted as zero.",
                font: BrandPDF.Font.caption,
                color: BrandPDF.slateFaint,
                spacing: 2,
                context: context
            )

            if !diaperDetailSummary.isEmpty {
                page.sectionHeader("Stool details", accent: BrandPDF.mauve, context: context)
                page.keyValueRows(diaperDetailRows(diaperDetailSummary), context: context)
                page.table(
                    headers: ["Date", "Kind", "Details", "Note"],
                    rows: diaperDetailSummary.entries.map { entry in
                        [entry.dateText, entry.kindTitle, entry.detailsText, entry.note ?? "—"]
                    },
                    colFractions: [0.22, 0.16, 0.32, 0.3],
                    accent: BrandPDF.mauve,
                    emptyText: "No diaper details logged.",
                    context: context
                )
            }
        }

        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    /// Same pediatrician PDF `SettingsKidsTrackingView`'s "Pediatrician
    /// PDF" row builds, as one call — so the Kids tab's overflow menu and
    /// the Growth & health screen can offer the same export without a
    /// report-range picker first (fixed to `period`). Takes plain values
    /// rather than the stores themselves (same shape as `writePDFSummary`
    /// below), so this stays a simple, non-isolated function the caller's
    /// own view code (already reading those stores on the main actor) can
    /// call directly.
    static func quickPediatricianPDF(
        kidID: String,
        period: PediatricianReportPeriod,
        kidName: String,
        kidBirthday: Date?,
        kidSex: ChildSex?,
        calendar: Calendar,
        now: Date,
        feeds: [JackFeedEvent],
        diapers: [JackDiaperEvent],
        growthEntries: [GrowthEntry],
        vaccineDoses: [ExportedVaccineDose],
        milestoneItems: [ReminderItem],
        firstKidID: String?
    ) -> URL? {
        let visits = MilestoneNote.entries(
            from: milestoneItems,
            forKidID: kidID,
            firstKidID: firstKidID
        ).filter { $0.kind == .doctor }
        let (start, end) = period.interval(endingAt: now, calendar: calendar)
        let unit = PediatricianSummaryBuilder.displayUnit(feeds: feeds, locale: calendar.locale ?? .current)
        let sourceNote = "Feeding and diaper source: logged in BrightDoor only."
        return writePDFSummary(
            kidName: kidName,
            kidBirthday: kidBirthday,
            kidSex: kidSex,
            growthEntries: growthEntries.sorted { $0.date < $1.date },
            vaccineDoses: vaccineDoses,
            visits: visits,
            feedingDiaperPeriodLabel: period.title,
            feedingSummary: PediatricianSummaryBuilder.feedingSummary(feeds: feeds, start: start, end: end, unit: unit),
            diaperSummary: PediatricianSummaryBuilder.diaperSummary(diapers: diapers, start: start, end: end),
            diaperDetailSummary: PediatricianSummaryBuilder.diaperDetailSummary(diapers: diapers, start: start, end: end),
            feedingDiaperSourceNote: sourceNote
        )
    }

    /// "W 62nd · L 45th · H 70th" for whichever measurements `entry` has, or
    /// "—" if it has none, `kidBirthday`/`kidSex` is unknown, or the entry
    /// falls outside the WHO table's 0–24 month range.
    private static func growthPercentileText(_ entry: GrowthEntry, kidBirthday: Date?, kidSex: ChildSex?) -> String {
        guard let kidBirthday, let kidSex else { return "—" }
        var parts: [String] = []
        if let label = entry.percentileLabel(metric: .weight, sex: kidSex, birthdate: kidBirthday) {
            parts.append("W \(label.replacingOccurrences(of: " percentile", with: ""))")
        }
        if let label = entry.percentileLabel(metric: .length, sex: kidSex, birthdate: kidBirthday) {
            parts.append("L \(label.replacingOccurrences(of: " percentile", with: ""))")
        }
        if let label = entry.percentileLabel(metric: .headCircumference, sex: kidSex, birthdate: kidBirthday) {
            parts.append("H \(label.replacingOccurrences(of: " percentile", with: ""))")
        }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }

    /// Same counts and caveats `drawFeedingSummary`/`drawDiaperSummary` used
    /// to render as paragraphs, reshaped into label/value pairs for
    /// `BrandPDFCanvas.keyValueRows`.
    private static func feedingDiaperRows(
        feedingSummary: PediatricianFeedingSummary,
        diaperSummary: PediatricianDiaperSummary
    ) -> [(label: String, value: String)] {
        var rows: [(label: String, value: String)] = []

        if feedingSummary.isEmpty {
            rows.append(("Feeds logged", "None logged in this period."))
        } else {
            rows.append((
                "Feeds logged",
                "\(feedingSummary.totalFeeds) feed\(feedingSummary.totalFeeds == 1 ? "" : "s") — \(feedingSummary.bottleFeeds) bottle, \(feedingSummary.breastFeeds) nursing, \(feedingSummary.solidFeeds) solids."
            ))
            if let bottleTotalText = feedingSummary.bottleTotalText {
                var line = "\(bottleTotalText) across \(feedingSummary.bottleFeedsWithAmount) feed\(feedingSummary.bottleFeedsWithAmount == 1 ? "" : "s") with a logged amount."
                if feedingSummary.bottleFeedsMissingAmount > 0 {
                    line += " \(feedingSummary.bottleFeedsMissingAmount) more bottle feed\(feedingSummary.bottleFeedsMissingAmount == 1 ? "" : "s") had no amount logged and isn't included in the total."
                }
                rows.append(("Bottle total", line))
            } else if feedingSummary.bottleFeeds > 0 {
                rows.append(("Bottle total", "Bottle feeds were logged without an amount, so no total is shown."))
            }
            if let nursingTotalDurationText = feedingSummary.nursingTotalDurationText {
                var line = "\(nursingTotalDurationText) across \(feedingSummary.breastFeedsWithDuration) feed\(feedingSummary.breastFeedsWithDuration == 1 ? "" : "s") with a logged duration."
                if feedingSummary.breastFeedsMissingDuration > 0 {
                    line += " \(feedingSummary.breastFeedsMissingDuration) more nursing feed\(feedingSummary.breastFeedsMissingDuration == 1 ? "" : "s") had no duration logged and isn't included in the total."
                }
                rows.append(("Nursing total", line))
            } else if feedingSummary.breastFeeds > 0 {
                rows.append(("Nursing total", "Nursing feeds were logged without a duration, so no total is shown."))
            }
        }

        if diaperSummary.isEmpty {
            rows.append(("Diapers logged", "None logged in this period."))
        } else {
            rows.append((
                "Diapers logged",
                "\(diaperSummary.total) diaper\(diaperSummary.total == 1 ? "" : "s") — \(diaperSummary.wetOnly) wet, \(diaperSummary.dirtyOnly) dirty, \(diaperSummary.both) both, \(diaperSummary.dry) dry."
            ))
        }
        return rows
    }

    /// The colors/consistencies/rash counts above `diaperDetailSummary.entries`
    /// in the PDF's "Stool details" section, reshaped for `keyValueRows`.
    private static func diaperDetailRows(_ summary: PediatricianDiaperDetailSummary) -> [(label: String, value: String)] {
        var rows: [(label: String, value: String)] = []
        if !summary.colorsLogged.isEmpty {
            rows.append(("Colors logged", summary.colorsLogged.joined(separator: ", ")))
        }
        if !summary.consistenciesLogged.isEmpty {
            rows.append(("Consistencies logged", summary.consistenciesLogged.joined(separator: ", ")))
        }
        if summary.rashNotedCount > 0 {
            rows.append(("Rash noted", "\(summary.rashNotedCount) entr\(summary.rashNotedCount == 1 ? "y" : "ies")"))
        }
        if summary.includesPediatricianColorMention {
            rows.append(("Note", DiaperStoolColor.pediatricianMentionText))
        }
        return rows
    }

    /// A shareable keepsake PDF of a kid's milestones and memories, with any
    /// photos already logged for them. BrightDoor Premium — this reuses existing
    /// milestone/memory/photo data and the same `BrandPDFCanvas` plumbing as
    /// the pediatrician summary; it does not collect anything new. A cream
    /// cover (logo, name, birth date, hill motif) is followed by a
    /// "Milestones" chapter and a "Memories" chapter — the same two groups
    /// `BabyBookEntry.source` already distinguishes — each chronological.
    static func writeBabyBookPDF(
        book: BabyBook,
        thumbnail: (String) -> UIImage?
    ) -> URL? {
        let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792)
        let margin: CGFloat = 50
        let fileName = "BrightDoor-\(book.kidName)-BabyBook.pdf".replacingOccurrences(of: " ", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)

        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium
        let generatedText = "Generated \(dateFormatter.string(from: book.generatedAt))"

        let data = BrandPDFCanvas.renderTwoPass(
            pageRect: pageRect,
            margin: margin,
            documentTitle: "Baby Book",
            childName: book.kidName,
            generatedText: generatedText,
            accent: BrandPDF.mauve,
            firstPageChrome: false
        ) { page, context in
            let metaText = book.isEmpty ? nil : "\(book.milestoneCount) milestone\(book.milestoneCount == 1 ? "" : "s")  ·  \(book.memoryCount) memor\(book.memoryCount == 1 ? "y" : "ies")"
            page.babyBookCover(
                kidName: book.kidName,
                bornText: book.birthday.map { "Born \(dateFormatter.string(from: $0))" },
                metaText: metaText,
                generatedText: "Made \(dateFormatter.string(from: book.generatedAt)) with BrightDoor"
            )

            guard !book.isEmpty else { return }

            let milestones = book.entries.filter { $0.source == .milestone }
            if !milestones.isEmpty {
                page.beginPage(context: context)
                page.sectionHeader("Milestones", accent: BrandPDF.amber, context: context)
                for entry in milestones {
                    page.entryCard(
                        dateLabel: entry.dateLabel,
                        ageLabel: entry.ageLabel,
                        title: "\(entry.title): \(entry.value)",
                        note: entry.note,
                        photo: entry.photoKey.flatMap(thumbnail),
                        accent: BrandPDF.amber,
                        context: context
                    )
                }
            }

            let memories = book.entries.filter { $0.source == .memory }
            if !memories.isEmpty {
                page.beginPage(context: context)
                page.sectionHeader("Memories", accent: BrandPDF.mauve, context: context)
                for entry in memories {
                    page.entryCard(
                        dateLabel: entry.dateLabel,
                        ageLabel: entry.ageLabel,
                        title: entry.title,
                        note: entry.note,
                        photo: entry.photoKey.flatMap(thumbnail),
                        accent: BrandPDF.mauve,
                        context: context
                    )
                }
            }
        }

        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}
