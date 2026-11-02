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

    /// A one-page-ish PDF with just what a pediatrician's visit needs:
    /// growth measurements, vaccines given, and logged doctor visits.
    static func writePDFSummary(
        kidName: String,
        kidBirthday: Date?,
        growthEntries: [GrowthEntry],
        vaccineDoses: [ExportedVaccineDose],
        visits: [MilestoneEntry]
    ) -> URL? {
        let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792)
        let margin: CGFloat = 36
        let contentWidth = pageRect.width - margin * 2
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
                var y: CGFloat = margin

                func newPageIfNeeded(_ neededHeight: CGFloat) {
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

                context.beginPage()
                draw("\(kidName)’s Health Summary", font: titleFont, spacing: 6)
                if let kidBirthday {
                    draw("Date of birth: \(dateFormatter.string(from: kidBirthday))", font: secondaryFont, color: .darkGray, spacing: 2)
                }
                draw(
                    "Generated \(dateFormatter.string(from: Date())) by BrightDoor. General record only — not a substitute for clinical records.",
                    font: secondaryFont,
                    color: .darkGray,
                    spacing: 16
                )

                draw("Growth", font: headerFont, spacing: 8)
                let sortedGrowth = growthEntries.sorted { $0.date < $1.date }
                if sortedGrowth.isEmpty {
                    draw("No growth measurements logged.", font: bodyFont, spacing: 12)
                } else {
                    for entry in sortedGrowth {
                        var parts: [String] = []
                        if let weight = entry.weightOunces { parts.append(GrowthUnits.weightText(ounces: weight)) }
                        if let length = entry.lengthInches { parts.append("Length " + GrowthUnits.lengthText(inches: length)) }
                        if let head = entry.headCircumferenceInches { parts.append("Head " + GrowthUnits.headCircumferenceText(inches: head)) }
                        let detail = parts.isEmpty ? "—" : parts.joined(separator: " · ")
                        draw("\(dateFormatter.string(from: entry.date)) — \(detail)", font: bodyFont, spacing: 3)
                    }
                    y += 10
                }

                draw("Vaccines given", font: headerFont, spacing: 8)
                if vaccineDoses.isEmpty {
                    draw("No vaccine doses logged.", font: bodyFont, spacing: 12)
                } else {
                    for dose in vaccineDoses {
                        let noteSuffix = dose.note.isEmpty ? "" : " — \(dose.note)"
                        draw("\(dateFormatter.string(from: dose.givenDate)) — \(dose.vaccineName), \(dose.doseLabel)\(noteSuffix)", font: bodyFont, spacing: 3)
                    }
                    y += 10
                }

                draw("Doctor visits", font: headerFont, spacing: 8)
                let sortedVisits = visits.sorted { $0.date < $1.date }
                if sortedVisits.isEmpty {
                    draw("No doctor visits logged.", font: bodyFont, spacing: 12)
                } else {
                    for visit in sortedVisits {
                        let noteSuffix = visit.note.isEmpty ? "" : " — \(visit.note)"
                        let title = visit.value.isEmpty ? "Visit" : visit.value
                        draw("\(dateFormatter.string(from: visit.date)) — \(title)\(noteSuffix)", font: bodyFont, spacing: 3)
                    }
                }
            }
            return url
        } catch {
            return nil
        }
    }
}
