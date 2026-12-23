import Foundation

/// Date-only due dates (to-dos, chores, custom-list items, pantry use-by)
/// mean a calendar day, not an instant. Older builds stored them as whatever
/// instant the picker or Reminders import produced, read in the writer's time
/// zone, so after flying to another zone — or on a partner's phone in another
/// zone — the item could land on the day before or after.
///
/// Storage format for new writes (still the same `dueDate` field, so older
/// builds and CloudKit keep working):
/// - `dueDate` = 12:00:00 UTC on the intended day, and
/// - `dueDay` = "yyyy-MM-dd" of the intended day.
/// Noon UTC falls on the same calendar day from UTC-11 through UTC+11, so an
/// older build that ignores `dueDay` still shows the right day almost
/// everywhere; `dueDay` makes it exact in every zone.
///
/// Reading:
/// 1. `dueDay`, when present, wins.
/// 2. Otherwise an instant at exactly 12:00:00 UTC is a new-format value
///    whose `dueDay` an older build dropped on re-save; its UTC day is used.
/// 3. Otherwise it is a legacy value, read as its calendar day in the zone
///    this install first saw (`legacyTimeZone`), i.e. the zone it was written
///    in for a family that hasn't moved.
/// In memory, a date-only due date is always 12:00 local time on its day, so
/// every existing same-day / start-of-day comparison keeps working.
enum DateOnlyDue {
    static let legacyTimeZoneKey = "dateOnlyDue.legacyTimeZone"

    static func gregorian(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// The phone's current zone. Tests may override it to simulate travel,
    /// because Linux Foundation ignores `NSTimeZone.default` changes.
    nonisolated(unsafe) static var timeZoneOverrideForTesting: TimeZone?
    static var deviceTimeZone: TimeZone { timeZoneOverrideForTesting ?? .current }

    static var utc: Calendar { gregorian(in: TimeZone(secondsFromGMT: 0)!) }

    /// The zone legacy (pre-fix) date-only values were written in: the zone
    /// recorded on this install's first read after the update.
    static func legacyTimeZone(defaults: UserDefaults = .standard, current: TimeZone = deviceTimeZone) -> TimeZone {
        if let id = defaults.string(forKey: legacyTimeZoneKey), let zone = TimeZone(identifier: id) {
            return zone
        }
        defaults.set(current.identifier, forKey: legacyTimeZoneKey)
        return current
    }

    static func dayString(year: Int, month: Int, day: Int) -> String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    static func parseDay(_ string: String) -> (year: Int, month: Int, day: Int)? {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), (1...31).contains(day) else { return nil }
        return (year, month, day)
    }

    static func isNoonUTC(_ date: Date) -> Bool {
        let parts = utc.dateComponents([.hour, .minute, .second], from: date)
        return parts.hour == 12 && parts.minute == 0 && parts.second == 0
    }

    static func noonUTC(year: Int, month: Int, day: Int) -> Date? {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
    }

    static func localNoon(year: Int, month: Int, day: Int, timeZone: TimeZone) -> Date? {
        gregorian(in: timeZone).date(from: DateComponents(year: year, month: month, day: day, hour: 12))
    }

    /// The calendar day an in-memory date-only value stands for, in `timeZone`.
    static func day(ofInMemory date: Date, timeZone: TimeZone) -> (year: Int, month: Int, day: Int) {
        let parts = gregorian(in: timeZone).dateComponents([.year, .month, .day], from: date)
        return (parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1)
    }

    /// In-memory (local noon) value for a stored date-only due date.
    static func inMemory(
        stored: Date,
        dueDay: String?,
        current: TimeZone = deviceTimeZone,
        legacy: TimeZone? = nil
    ) -> Date {
        let intended: (year: Int, month: Int, day: Int)
        if let dueDay, let parsed = parseDay(dueDay) {
            intended = parsed
        } else if isNoonUTC(stored) {
            intended = day(ofInMemory: stored, timeZone: TimeZone(secondsFromGMT: 0)!)
        } else {
            intended = day(ofInMemory: stored, timeZone: legacy ?? legacyTimeZone(current: current))
        }
        return localNoon(year: intended.year, month: intended.month, day: intended.day, timeZone: current) ?? stored
    }

    /// Stored (noon UTC) value and `dueDay` string for an in-memory date-only due date.
    static func stored(inMemory date: Date, current: TimeZone = deviceTimeZone) -> (date: Date, dueDay: String) {
        let d = day(ofInMemory: date, timeZone: current)
        return (noonUTC(year: d.year, month: d.month, day: d.day) ?? date, dayString(year: d.year, month: d.month, day: d.day))
    }

    /// Local noon on the calendar day named by Reminders date components
    /// (year/month/day, no time), regardless of any time zone they carry.
    static func inMemory(year: Int, month: Int, day: Int, current: TimeZone = deviceTimeZone) -> Date? {
        localNoon(year: year, month: month, day: day, timeZone: current)
    }
}
