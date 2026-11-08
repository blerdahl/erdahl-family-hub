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

    /// A one-page-ish PDF with what a pediatrician's visit needs: growth
    /// measurements, vaccines given, logged doctor visits (full history,
    /// same as before), plus a feeding/diaper summary scoped to
    /// `feedingDiaperPeriodLabel` — see `PediatricianReportPeriod`.
    static func writePDFSummary(
        kidName: String,
        kidBirthday: Date?,
        growthEntries: [GrowthEntry],
        vaccineDoses: [ExportedVaccineDose],
        visits: [MilestoneEntry],
        feedingDiaperPeriodLabel: String,
        feedingSummary: PediatricianFeedingSummary,
        diaperSummary: PediatricianDiaperSummary,
        feedingDiaperSourceNote: String
    ) -> URL? {
        let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792)
        let margin: CGFloat = 36
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let fileName = "BrightDoor-\(kidName)-Summary.pdf".replacingOccurrences(of: " ", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)

        let titleFont = UIFont.boldSystemFont(ofSize: 20)
        let headerFont = UIFont.boldSystemFont(ofSize: 14)
        let bodyFont = UIFont.systemFont(ofSize: 11)
        let secondaryFont = UIFont.systemFont(ofSize: 10)
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium

        do {
            try renderer.writePDF(to: url) { context in
                let page = PDFPageWriter(context: context, pageRect: pageRect, margin: margin)

                page.draw("\(kidName)’s Health Summary", font: titleFont, spacing: 6)
                if let kidBirthday {
                    page.draw("Date of birth: \(dateFormatter.string(from: kidBirthday))", font: secondaryFont, color: .darkGray, spacing: 2)
                }
                page.draw(
                    "Generated \(dateFormatter.string(from: Date())) by BrightDoor. General record only — not a substitute for clinical records or medical advice.",
                    font: secondaryFont,
                    color: .darkGray,
                    spacing: 16
                )

                page.draw("Growth", font: headerFont, spacing: 8)
                let sortedGrowth = growthEntries.sorted { $0.date < $1.date }
                if sortedGrowth.isEmpty {
                    page.draw("No growth measurements logged.", font: bodyFont, spacing: 12)
                } else {
                    for entry in sortedGrowth {
                        var parts: [String] = []
                        if let weight = entry.weightOunces { parts.append(GrowthUnits.weightText(ounces: weight)) }
                        if let length = entry.lengthInches { parts.append("Length " + GrowthUnits.lengthText(inches: length)) }
                        if let head = entry.headCircumferenceInches { parts.append("Head " + GrowthUnits.headCircumferenceText(inches: head)) }
                        let detail = parts.isEmpty ? "—" : parts.joined(separator: " · ")
                        page.draw("\(dateFormatter.string(from: entry.date)) — \(detail)", font: bodyFont, spacing: 3)
                    }
                    page.addSpacing(10)
                }

                page.draw("Vaccines given", font: headerFont, spacing: 8)
                if vaccineDoses.isEmpty {
                    page.draw("No vaccine doses logged.", font: bodyFont, spacing: 12)
                } else {
                    for dose in vaccineDoses {
                        let noteSuffix = dose.note.isEmpty ? "" : " — \(dose.note)"
                        page.draw("\(dateFormatter.string(from: dose.givenDate)) — \(dose.vaccineName), \(dose.doseLabel)\(noteSuffix)", font: bodyFont, spacing: 3)
                    }
                    page.addSpacing(10)
                }

                page.draw("Doctor visits", font: headerFont, spacing: 8)
                let sortedVisits = visits.sorted { $0.date < $1.date }
                if sortedVisits.isEmpty {
                    page.draw("No doctor visits logged.", font: bodyFont, spacing: 12)
                } else {
                    for visit in sortedVisits {
                        let noteSuffix = visit.note.isEmpty ? "" : " — \(visit.note)"
                        let title = visit.value.isEmpty ? "Visit" : visit.value
                        page.draw("\(dateFormatter.string(from: visit.date)) — \(title)\(noteSuffix)", font: bodyFont, spacing: 3)
                    }
                }
                page.addSpacing(10)

                page.draw("Feeding and diapers (\(feedingDiaperPeriodLabel))", font: headerFont, spacing: 8)
                drawFeedingSummary(feedingSummary, into: page, font: bodyFont)
                page.addSpacing(6)
                drawDiaperSummary(diaperSummary, into: page, font: bodyFont)
                page.addSpacing(8)
                page.draw(feedingDiaperSourceNote, font: secondaryFont, color: .darkGray, spacing: 2)
                page.draw("Counts reflect only what was logged — a feed or diaper that wasn't logged isn't counted as zero.", font: secondaryFont, color: .darkGray, spacing: 2)
            }
            return url
        } catch {
            return nil
        }
    }

    private static func drawFeedingSummary(_ summary: PediatricianFeedingSummary, into page: PDFPageWriter, font: UIFont) {
        guard !summary.isEmpty else {
            page.draw("Feedings: none logged in this period.", font: font, spacing: 3)
            return
        }
        page.draw(
            "\(summary.totalFeeds) feed\(summary.totalFeeds == 1 ? "" : "s") logged — \(summary.bottleFeeds) bottle, \(summary.breastFeeds) nursing, \(summary.solidFeeds) solids.",
            font: font,
            spacing: 3
        )
        if let bottleTotalText = summary.bottleTotalText {
            var line = "Bottle total: \(bottleTotalText) across \(summary.bottleFeedsWithAmount) feed\(summary.bottleFeedsWithAmount == 1 ? "" : "s") with a logged amount."
            if summary.bottleFeedsMissingAmount > 0 {
                line += " \(summary.bottleFeedsMissingAmount) more bottle feed\(summary.bottleFeedsMissingAmount == 1 ? "" : "s") had no amount logged and isn't included in the total."
            }
            page.draw(line, font: font, spacing: 3)
        } else if summary.bottleFeeds > 0 {
            page.draw("Bottle feeds were logged without an amount, so no total is shown.", font: font, spacing: 3)
        }
        if let nursingTotalDurationText = summary.nursingTotalDurationText {
            var line = "Nursing total: \(nursingTotalDurationText) across \(summary.breastFeedsWithDuration) feed\(summary.breastFeedsWithDuration == 1 ? "" : "s") with a logged duration."
            if summary.breastFeedsMissingDuration > 0 {
                line += " \(summary.breastFeedsMissingDuration) more nursing feed\(summary.breastFeedsMissingDuration == 1 ? "" : "s") had no duration logged and isn't included in the total."
            }
            page.draw(line, font: font, spacing: 3)
        } else if summary.breastFeeds > 0 {
            page.draw("Nursing feeds were logged without a duration, so no total is shown.", font: font, spacing: 3)
        }
    }

    private static func drawDiaperSummary(_ summary: PediatricianDiaperSummary, into page: PDFPageWriter, font: UIFont) {
        guard !summary.isEmpty else {
            page.draw("Diapers: none logged in this period.", font: font, spacing: 3)
            return
        }
        page.draw(
            "\(summary.total) diaper\(summary.total == 1 ? "" : "s") logged — \(summary.wetOnly) wet, \(summary.dirtyOnly) dirty, \(summary.both) both, \(summary.dry) dry.",
            font: font,
            spacing: 3
        )
    }

    /// A shareable keepsake PDF of a kid's milestones and memories, oldest
    /// first, with any photos already logged for them. Free — this reuses
    /// existing milestone/memory/photo data and the same PDF plumbing as
    /// the pediatrician summary; it does not collect anything new.
    static func writeBabyBookPDF(
        book: BabyBook,
        thumbnail: (String) -> UIImage?
    ) -> URL? {
        let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792)
        let margin: CGFloat = 36
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let fileName = "BrightDoor-\(book.kidName)-BabyBook.pdf".replacingOccurrences(of: " ", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)

        let titleFont = UIFont.boldSystemFont(ofSize: 22)
        let headerFont = UIFont.boldSystemFont(ofSize: 13)
        let bodyFont = UIFont.systemFont(ofSize: 11)
        let noteFont = UIFont.italicSystemFont(ofSize: 10)
        let secondaryFont = UIFont.systemFont(ofSize: 10)
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium
        let maxPhotoSide: CGFloat = 220

        do {
            try renderer.writePDF(to: url) { context in
                let page = PDFPageWriter(context: context, pageRect: pageRect, margin: margin)

                page.draw("\(book.kidName)’s Baby Book", font: titleFont, spacing: 6)
                if let birthday = book.birthday {
                    page.draw("Born \(dateFormatter.string(from: birthday))", font: secondaryFont, color: .darkGray, spacing: 2)
                }
                page.draw(
                    "\(book.milestoneCount) milestone\(book.milestoneCount == 1 ? "" : "s") · \(book.memoryCount) memor\(book.memoryCount == 1 ? "y" : "ies") · made \(dateFormatter.string(from: book.generatedAt)) with BrightDoor.",
                    font: secondaryFont,
                    color: .darkGray,
                    spacing: 16
                )

                if book.isEmpty {
                    page.draw(
                        "Nothing logged yet. Log a milestone from \(book.kidName)’s page, or a first/memory, to add it here.",
                        font: bodyFont,
                        spacing: 4
                    )
                    return
                }

                for entry in book.entries {
                    var header = entry.dateLabel
                    if let ageLabel = entry.ageLabel {
                        header += " · \(ageLabel)"
                    }
                    page.draw(header, font: secondaryFont, color: .darkGray, spacing: 2)
                    let titleLine = entry.source == .milestone ? "\(entry.title): \(entry.value)" : entry.title
                    page.draw(titleLine, font: headerFont, spacing: entry.note.isEmpty ? 4 : 2)
                    if !entry.note.isEmpty {
                        page.draw(entry.note, font: noteFont, color: .darkGray, spacing: 6)
                    }
                    if let photoKey = entry.photoKey, let image = thumbnail(photoKey) {
                        page.draw(image, maxSide: maxPhotoSide, spacing: 6)
                    }
                    page.addSpacing(6)
                }
            }
            return url
        } catch {
            return nil
        }
    }
}

/// Minimal top-down text/image layout shared by `writePDFSummary` and
/// `writeBabyBookPDF`: draws one block at a time, advancing `y`, and starts
/// a new page whenever a block would run past the bottom margin.
private final class PDFPageWriter {
    private let context: UIGraphicsPDFRendererContext
    private let pageRect: CGRect
    private let margin: CGFloat
    private let contentWidth: CGFloat
    private var y: CGFloat

    init(context: UIGraphicsPDFRendererContext, pageRect: CGRect, margin: CGFloat) {
        self.context = context
        self.pageRect = pageRect
        self.margin = margin
        self.contentWidth = pageRect.width - margin * 2
        self.y = margin
        context.beginPage()
    }

    func addSpacing(_ amount: CGFloat) {
        y += amount
    }

    private func newPageIfNeeded(_ neededHeight: CGFloat) {
        if y + neededHeight > pageRect.height - margin {
            context.beginPage()
            y = margin
        }
    }

    func draw(_ text: String, font: UIFont, color: UIColor = .black, spacing: CGFloat = 4) {
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let bounds = (text as NSString).boundingRect(
            with: CGSize(width: contentWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin],
            attributes: attributes,
            context: nil
        )
        newPageIfNeeded(bounds.height + spacing)
        (text as NSString).draw(
            in: CGRect(x: margin, y: y, width: contentWidth, height: bounds.height),
            withAttributes: attributes
        )
        y += bounds.height + spacing
    }

    /// Draws `image` scaled to at most `maxSide` on its longest edge,
    /// preserving aspect ratio, starting a new page first if the full image
    /// wouldn't fit on this one.
    func draw(_ image: UIImage, maxSide: CGFloat, spacing: CGFloat = 8) {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return }
        let scale = min(maxSide / longest, 1)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        newPageIfNeeded(size.height + spacing)
        image.draw(in: CGRect(x: margin, y: y, width: size.width, height: size.height))
        y += size.height + spacing
    }
}
