import Foundation

/// A caregiver's declared on-duty window — "Night shift: Alex, 9 PM – 6 AM"
/// — synced through `FamilySyncStore`'s `onDuty` record (`OnDutyShiftStore`)
/// so both phones see who's covering right now. `personID` matches
/// `HouseholdPerson.rawValue` / `FamilyAdultProfile.id`. A past shift is
/// never deleted (`FamilySyncStore` has no delete) — it just stops being
/// active once `end` is behind `isActive(at:)`'s `date`.
struct OnDutyShift: Codable, Equatable, Sendable {
    var personID: String
    var start: Date
    var end: Date

    func isActive(at date: Date) -> Bool {
        date >= start && date < end
    }
}

extension OnDutyShift {
    /// "Tonight, 9 PM – 6 AM": tonight's 9 PM through tomorrow's 6 AM,
    /// regardless of what time it is right now — picking this at 7 AM still
    /// means tonight's window, not one that's already elapsed.
    static func tonightPreset(personID: String, now: Date = Date(), calendar: Calendar = .current) -> OnDutyShift {
        let start = calendar.date(bySettingHour: 21, minute: 0, second: 0, of: now) ?? now
        let endBase = calendar.date(bySettingHour: 6, minute: 0, second: 0, of: now) ?? now
        let end = calendar.date(byAdding: .day, value: 1, to: endBase) ?? endBase
        return OnDutyShift(personID: personID, start: start, end: end)
    }

    /// "Next N hours", starting right now.
    static func nextHoursPreset(personID: String, hours: Int, now: Date = Date()) -> OnDutyShift {
        OnDutyShift(personID: personID, start: now, end: now.addingTimeInterval(TimeInterval(hours) * 3600))
    }
}
