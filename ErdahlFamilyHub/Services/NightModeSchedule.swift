import Foundation

/// Settings > Appearance & Home's Night mode control. Auto follows the
/// configured hour window; On and Off are a manual override that stays put
/// until changed again — the same shape as `AppearanceMode`.
enum NightModeSetting: String, CaseIterable, Identifiable, Sendable {
    case auto
    case on
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Auto"
        case .on: return "Always On"
        case .off: return "Always Off"
        }
    }
}

/// Whether the night-feed dimming overlay (`NightModeHost`) should be
/// showing right now. `.auto` follows an hour-of-day window that can wrap
/// past midnight, like 10 PM to 7 AM.
enum NightModeSchedule {
    static func isActive(
        setting: NightModeSetting,
        now: Date = Date(),
        startHour: Int,
        endHour: Int,
        calendar: Calendar = .current
    ) -> Bool {
        switch setting {
        case .on:
            return true
        case .off:
            return false
        case .auto:
            return isWithinWindow(hour: calendar.component(.hour, from: now), startHour: startHour, endHour: endHour)
        }
    }

    /// Hour-of-day window check, inclusive of `startHour`, exclusive of
    /// `endHour`. `startHour > endHour` wraps overnight (22, 7 means 10 PM
    /// through just before 7 AM). Equal start and end means never — a
    /// zero-length window isn't useful as "always," which `.on` already covers.
    static func isWithinWindow(hour: Int, startHour: Int, endHour: Int) -> Bool {
        guard startHour != endHour else { return false }
        if startHour < endHour {
            return hour >= startHour && hour < endHour
        }
        return hour >= startHour || hour < endHour
    }
}
