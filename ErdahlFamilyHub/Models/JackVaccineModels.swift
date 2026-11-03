import Foundation

/// One line of the CDC's 0–18 month immunization schedule: a vaccine, which
/// dose in its series, and the age it's typically recommended. General
/// guidance only — confirm timing and brand-specific dosing with Jack's
/// pediatrician.
struct VaccineScheduleItem: Identifiable, Equatable, Sendable {
    var id: String
    var vaccineName: String
    var doseLabel: String
    var recommendedAgeMonths: Double
    var ageLabel: String
}

/// A recorded given-date for one `VaccineScheduleItem`, synced through
/// `FamilySyncStore` so either phone can check one off and both see it.
struct VaccineDoseRecord: Codable, Equatable, Sendable {
    var itemID: String
    /// Optional only so a dose recorded before multi-kid support existed
    /// still decodes; `JackVaccineStore` migrates those to the family's
    /// first kid (and re-keys their `FamilySyncStore` record) on load.
    var kidID: String?
    var givenDate: Date
    var note: String
}

enum VaccineDoseStatus: Equatable, Sendable {
    case given(Date)
    case overdue
    case dueNow
    case upcoming
}

struct VaccineChecklistRow: Identifiable, Equatable, Sendable {
    var item: VaccineScheduleItem
    var record: VaccineDoseRecord?
    var status: VaccineDoseStatus

    var id: String { item.id }
}

/// Condensed, general-guidance CDC 0–18 month recommended immunization
/// schedule. Not exhaustive and not a substitute for a pediatrician's
/// assessment — actual timing and dosing depend on the vaccine brand used.
enum JackVaccineSchedule {
    static let items: [VaccineScheduleItem] = [
        VaccineScheduleItem(id: "hepb-1", vaccineName: "Hepatitis B", doseLabel: "Dose 1", recommendedAgeMonths: 0, ageLabel: "Birth"),
        VaccineScheduleItem(id: "hepb-2", vaccineName: "Hepatitis B", doseLabel: "Dose 2", recommendedAgeMonths: 1.5, ageLabel: "1–2 months"),
        VaccineScheduleItem(id: "rv-1", vaccineName: "Rotavirus", doseLabel: "Dose 1", recommendedAgeMonths: 2, ageLabel: "2 months"),
        VaccineScheduleItem(id: "dtap-1", vaccineName: "DTaP", doseLabel: "Dose 1", recommendedAgeMonths: 2, ageLabel: "2 months"),
        VaccineScheduleItem(id: "hib-1", vaccineName: "Hib", doseLabel: "Dose 1", recommendedAgeMonths: 2, ageLabel: "2 months"),
        VaccineScheduleItem(id: "pcv-1", vaccineName: "Pneumococcal (PCV)", doseLabel: "Dose 1", recommendedAgeMonths: 2, ageLabel: "2 months"),
        VaccineScheduleItem(id: "ipv-1", vaccineName: "Polio (IPV)", doseLabel: "Dose 1", recommendedAgeMonths: 2, ageLabel: "2 months"),
        VaccineScheduleItem(id: "rv-2", vaccineName: "Rotavirus", doseLabel: "Dose 2", recommendedAgeMonths: 4, ageLabel: "4 months"),
        VaccineScheduleItem(id: "dtap-2", vaccineName: "DTaP", doseLabel: "Dose 2", recommendedAgeMonths: 4, ageLabel: "4 months"),
        VaccineScheduleItem(id: "hib-2", vaccineName: "Hib", doseLabel: "Dose 2", recommendedAgeMonths: 4, ageLabel: "4 months"),
        VaccineScheduleItem(id: "pcv-2", vaccineName: "Pneumococcal (PCV)", doseLabel: "Dose 2", recommendedAgeMonths: 4, ageLabel: "4 months"),
        VaccineScheduleItem(id: "ipv-2", vaccineName: "Polio (IPV)", doseLabel: "Dose 2", recommendedAgeMonths: 4, ageLabel: "4 months"),
        VaccineScheduleItem(id: "rv-3", vaccineName: "Rotavirus", doseLabel: "Dose 3", recommendedAgeMonths: 6, ageLabel: "6 months"),
        VaccineScheduleItem(id: "dtap-3", vaccineName: "DTaP", doseLabel: "Dose 3", recommendedAgeMonths: 6, ageLabel: "6 months"),
        VaccineScheduleItem(id: "pcv-3", vaccineName: "Pneumococcal (PCV)", doseLabel: "Dose 3", recommendedAgeMonths: 6, ageLabel: "6 months"),
        VaccineScheduleItem(id: "hepb-3", vaccineName: "Hepatitis B", doseLabel: "Dose 3", recommendedAgeMonths: 6, ageLabel: "6–18 months"),
        VaccineScheduleItem(id: "flu-1", vaccineName: "Influenza", doseLabel: "Seasonal", recommendedAgeMonths: 6, ageLabel: "6 months+, yearly"),
        VaccineScheduleItem(id: "ipv-3", vaccineName: "Polio (IPV)", doseLabel: "Dose 3", recommendedAgeMonths: 9, ageLabel: "6–18 months"),
        VaccineScheduleItem(id: "hib-3", vaccineName: "Hib", doseLabel: "Dose 3", recommendedAgeMonths: 12, ageLabel: "12–15 months"),
        VaccineScheduleItem(id: "pcv-4", vaccineName: "Pneumococcal (PCV)", doseLabel: "Dose 4", recommendedAgeMonths: 12, ageLabel: "12–15 months"),
        VaccineScheduleItem(id: "mmr-1", vaccineName: "MMR", doseLabel: "Dose 1", recommendedAgeMonths: 12, ageLabel: "12–15 months"),
        VaccineScheduleItem(id: "varicella-1", vaccineName: "Varicella", doseLabel: "Dose 1", recommendedAgeMonths: 12, ageLabel: "12–15 months"),
        VaccineScheduleItem(id: "hepa-1", vaccineName: "Hepatitis A", doseLabel: "Dose 1", recommendedAgeMonths: 12, ageLabel: "12–23 months"),
        VaccineScheduleItem(id: "dtap-4", vaccineName: "DTaP", doseLabel: "Dose 4", recommendedAgeMonths: 15, ageLabel: "15–18 months"),
        VaccineScheduleItem(id: "hepa-2", vaccineName: "Hepatitis A", doseLabel: "Dose 2", recommendedAgeMonths: 18, ageLabel: "18–23 months")
    ]

    /// A small buffer past the recommended age before a dose counts as
    /// overdue, so the checklist doesn't flag one red the day it opens up.
    static let overdueGraceMonths: Double = 0.5

    /// Builds the checklist, ordered by recommended age. Every item without
    /// a given date is `.overdue` once `ageInMonths` has cleared its
    /// recommended age (plus grace); the single earliest non-overdue,
    /// non-given item is `.dueNow`, so there's always at most one "next up".
    static func rows(records: [String: VaccineDoseRecord], ageInMonths: Double) -> [VaccineChecklistRow] {
        let sorted = items.sorted { $0.recommendedAgeMonths < $1.recommendedAgeMonths }
        var dueNowAssigned = false
        return sorted.map { item in
            if let record = records[item.id] {
                return VaccineChecklistRow(item: item, record: record, status: .given(record.givenDate))
            }
            if ageInMonths >= item.recommendedAgeMonths + overdueGraceMonths {
                return VaccineChecklistRow(item: item, record: nil, status: .overdue)
            }
            if !dueNowAssigned {
                dueNowAssigned = true
                return VaccineChecklistRow(item: item, record: nil, status: .dueNow)
            }
            return VaccineChecklistRow(item: item, record: nil, status: .upcoming)
        }
    }
}
