import Foundation

/// One line of the CDC's 0–23 month immunization schedule: a vaccine, which
/// dose in its series, and the age range it's typically recommended. General
/// guidance only — confirm timing and brand-specific dosing with Jack's
/// pediatrician.
struct VaccineScheduleItem: Identifiable, Equatable, Sendable {
    var id: String
    var vaccineName: String
    var doseLabel: String
    /// The age this dose opens up — the checklist shows "Due" from this age
    /// on, never earlier.
    var earliestAgeMonths: Double
    /// The age after which an ungiven dose reads "Overdue". `nil` for a dose
    /// with no fixed cutoff in this schedule — a brand-dependent dose that
    /// may not be needed at all, or a yearly seasonal one — which stays
    /// "Due" indefinitely instead of ever turning red.
    var latestAgeMonths: Double?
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

/// Condensed, general-guidance CDC 0–23 month recommended immunization
/// schedule (CDC Child and Adolescent Immunization Schedule, July 2, 2025
/// version). Not exhaustive and not a substitute for a pediatrician's
/// assessment — actual timing and dosing depend on the vaccine brand used.
enum JackVaccineSchedule {
    static let items: [VaccineScheduleItem] = [
        VaccineScheduleItem(id: "hepb-1", vaccineName: "Hepatitis B", doseLabel: "Dose 1", earliestAgeMonths: 0, latestAgeMonths: 0.5, ageLabel: "Birth"),
        VaccineScheduleItem(id: "hepb-2", vaccineName: "Hepatitis B", doseLabel: "Dose 2", earliestAgeMonths: 1, latestAgeMonths: 2, ageLabel: "1–2 months"),
        VaccineScheduleItem(id: "rv-1", vaccineName: "Rotavirus", doseLabel: "Dose 1", earliestAgeMonths: 2, latestAgeMonths: 2.5, ageLabel: "2 months"),
        VaccineScheduleItem(id: "dtap-1", vaccineName: "DTaP", doseLabel: "Dose 1", earliestAgeMonths: 2, latestAgeMonths: 2.5, ageLabel: "2 months"),
        VaccineScheduleItem(id: "hib-1", vaccineName: "Hib", doseLabel: "Dose 1", earliestAgeMonths: 2, latestAgeMonths: 2.5, ageLabel: "2 months"),
        VaccineScheduleItem(id: "pcv-1", vaccineName: "Pneumococcal (PCV)", doseLabel: "Dose 1", earliestAgeMonths: 2, latestAgeMonths: 2.5, ageLabel: "2 months"),
        VaccineScheduleItem(id: "ipv-1", vaccineName: "Polio (IPV)", doseLabel: "Dose 1", earliestAgeMonths: 2, latestAgeMonths: 2.5, ageLabel: "2 months"),
        VaccineScheduleItem(id: "rsv-nirsevimab", vaccineName: "RSV antibody (nirsevimab)", doseLabel: "One dose", earliestAgeMonths: 0, latestAgeMonths: 8, ageLabel: "Birth–8 months, before/during RSV season"),
        VaccineScheduleItem(id: "rv-2", vaccineName: "Rotavirus", doseLabel: "Dose 2", earliestAgeMonths: 4, latestAgeMonths: 4.5, ageLabel: "4 months"),
        VaccineScheduleItem(id: "dtap-2", vaccineName: "DTaP", doseLabel: "Dose 2", earliestAgeMonths: 4, latestAgeMonths: 4.5, ageLabel: "4 months"),
        VaccineScheduleItem(id: "hib-2", vaccineName: "Hib", doseLabel: "Dose 2", earliestAgeMonths: 4, latestAgeMonths: 4.5, ageLabel: "4 months"),
        VaccineScheduleItem(id: "pcv-2", vaccineName: "Pneumococcal (PCV)", doseLabel: "Dose 2", earliestAgeMonths: 4, latestAgeMonths: 4.5, ageLabel: "4 months"),
        VaccineScheduleItem(id: "ipv-2", vaccineName: "Polio (IPV)", doseLabel: "Dose 2", earliestAgeMonths: 4, latestAgeMonths: 4.5, ageLabel: "4 months"),
        VaccineScheduleItem(id: "rv-3", vaccineName: "Rotavirus", doseLabel: "Dose 3 (depends on brand)", earliestAgeMonths: 6, latestAgeMonths: nil, ageLabel: "6 months, if a 3-dose brand"),
        VaccineScheduleItem(id: "dtap-3", vaccineName: "DTaP", doseLabel: "Dose 3", earliestAgeMonths: 6, latestAgeMonths: 6.5, ageLabel: "6 months"),
        VaccineScheduleItem(id: "hib-3-brand", vaccineName: "Hib", doseLabel: "Dose 3 (depends on brand)", earliestAgeMonths: 6, latestAgeMonths: nil, ageLabel: "6 months, if a 3-dose brand"),
        VaccineScheduleItem(id: "pcv-3", vaccineName: "Pneumococcal (PCV)", doseLabel: "Dose 3", earliestAgeMonths: 6, latestAgeMonths: 6.5, ageLabel: "6 months"),
        VaccineScheduleItem(id: "hepb-3", vaccineName: "Hepatitis B", doseLabel: "Dose 3", earliestAgeMonths: 6, latestAgeMonths: 18, ageLabel: "6–18 months"),
        VaccineScheduleItem(id: "flu-1", vaccineName: "Influenza", doseLabel: "1 or 2 doses the first season", earliestAgeMonths: 6, latestAgeMonths: nil, ageLabel: "6 months+, yearly"),
        VaccineScheduleItem(id: "ipv-3", vaccineName: "Polio (IPV)", doseLabel: "Dose 3", earliestAgeMonths: 6, latestAgeMonths: 18, ageLabel: "6–18 months"),
        VaccineScheduleItem(id: "hib-3", vaccineName: "Hib", doseLabel: "Booster (3rd or 4th dose)", earliestAgeMonths: 12, latestAgeMonths: 15, ageLabel: "12–15 months"),
        VaccineScheduleItem(id: "pcv-4", vaccineName: "Pneumococcal (PCV)", doseLabel: "Dose 4", earliestAgeMonths: 12, latestAgeMonths: 15, ageLabel: "12–15 months"),
        VaccineScheduleItem(id: "mmr-1", vaccineName: "MMR", doseLabel: "Dose 1", earliestAgeMonths: 12, latestAgeMonths: 15, ageLabel: "12–15 months"),
        VaccineScheduleItem(id: "varicella-1", vaccineName: "Varicella", doseLabel: "Dose 1", earliestAgeMonths: 12, latestAgeMonths: 15, ageLabel: "12–15 months"),
        VaccineScheduleItem(id: "hepa-1", vaccineName: "Hepatitis A", doseLabel: "Dose 1", earliestAgeMonths: 12, latestAgeMonths: 23, ageLabel: "12–23 months"),
        VaccineScheduleItem(id: "dtap-4", vaccineName: "DTaP", doseLabel: "Dose 4", earliestAgeMonths: 15, latestAgeMonths: 18, ageLabel: "15–18 months"),
        VaccineScheduleItem(id: "hepa-2", vaccineName: "Hepatitis A", doseLabel: "Dose 2", earliestAgeMonths: 18, latestAgeMonths: 23, ageLabel: "18–23 months")
    ]

    /// Builds the checklist, ordered by the age each dose opens up. Every
    /// item without a given date is `.upcoming` before its window opens,
    /// `.dueNow` for the whole window (including a brand-dependent or yearly
    /// dose with no fixed end), and `.overdue` only once it's past the end
    /// of a window that has one. More than one dose can be due at once.
    static func rows(records: [String: VaccineDoseRecord], ageInMonths: Double) -> [VaccineChecklistRow] {
        let sorted = items.sorted { $0.earliestAgeMonths < $1.earliestAgeMonths }
        return sorted.map { item in
            if let record = records[item.id] {
                return VaccineChecklistRow(item: item, record: record, status: .given(record.givenDate))
            }
            if ageInMonths < item.earliestAgeMonths {
                return VaccineChecklistRow(item: item, record: nil, status: .upcoming)
            }
            if let latest = item.latestAgeMonths, ageInMonths > latest {
                return VaccineChecklistRow(item: item, record: nil, status: .overdue)
            }
            return VaccineChecklistRow(item: item, record: nil, status: .dueNow)
        }
    }
}
