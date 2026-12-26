import SwiftUI

/// Default Reminders list names, generic so a brand-new family isn't greeted
/// with someone else's names. Installs from before this rename already have
/// Reminders lists titled with the `legacyHouse` / `legacyMilestones`
/// values (those string values are intentionally left unchanged so existing
/// data still matches); `matchNames(for:)` lets every lookup accept either
/// name so an existing list is always reused instead of a duplicate being
/// created under the new generic name.
enum ListDefaults {
    /// Shown as the list's name in the app ("Groceries and household
    /// goods"); installs from before this rename used plain `legacyGroceries`.
    static let groceries = "Groceries and household goods"
    static let pantry = "Pantry"
    static let house = "House To-Dos"
    static let tasks = "Tasks"
    static let milestones = "Milestones"

    /// Pre-rename default names, still in use on existing installs.
    static let legacyHouse = "Erdahl House To Do\u{2019}s"
    static let legacyMilestones = "Jack Milestones"
    static let legacyGroceries = "Groceries"

    /// Compares list names without caring about apostrophe style or capitalization.
    static func normalizeListName(_ name: String) -> String {
        let apostrophes = ["\u{2019}", "\u{2018}", "\u{02BC}", "`"]
        var replaced = name
        for mark in apostrophes {
            replaced = replaced.replacingOccurrences(of: mark, with: "'")
        }
        let collapsed = replaced.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return collapsed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    /// Every name a Reminders list lookup for `name` should match: `name`
    /// itself, plus the legacy default it supersedes when `name` is the
    /// current house or milestones default. Used instead of a bare
    /// `normalizeListName` equality check so existing installs keep
    /// resolving to their current list rather than getting a duplicate.
    static func matchNames(for name: String) -> [String] {
        var names = [name]
        if normalizeListName(name) == normalizeListName(house) {
            names.append(legacyHouse)
        }
        if normalizeListName(name) == normalizeListName(milestones) {
            names.append(legacyMilestones)
        }
        // Either groceries name finds the other, so an existing "Groceries"
        // Reminders list keeps being reused after the rename.
        if normalizeListName(name) == normalizeListName(groceries) {
            names.append(legacyGroceries)
        } else if normalizeListName(name) == normalizeListName(legacyGroceries) {
            names.append(groceries)
        }
        return names
    }
}

enum HubAccess: Equatable {
    case notDetermined
    case granted
    case denied
    case restricted
    case writeOnly
}

enum ReminderBucket: String, Hashable, Codable {
    case groceries
    case house
    case tasks
    case milestones
    case pantry

    /// The synthetic `ReminderItem.listID`/`ReminderListInfo.id` every
    /// built-in bucket is always given, even before any Reminders
    /// permission exists — `"app:<bucket>"`. Parallel to `TodoListID.custom`
    /// for a user-created list's own synthetic id.
    var appListID: String { "app:\(rawValue)" }
}

/// Where a row in the To-Dos tab's `taskRow` ultimately belongs: one of the
/// two built-in buckets, or a user-created list. Replaces the old fixed
/// `TodoFilter` (All/House/Tasks) now that the filter bar and section list
/// also include however many custom lists exist.
enum TodoListSelection: Hashable {
    case all
    case bucket(ReminderBucket)
    case custom(String)
}

/// The synthetic `ReminderItem.listID` for a custom list's items/section —
/// `"custom:<listID>"`, parallel to `ReminderBucket.appListID`.
enum TodoListID {
    static func custom(_ listID: String) -> String { "custom:\(listID)" }
}

enum ScheduleMode: String, CaseIterable, Identifiable {
    case week = "Week"
    case month = "Month"

    var id: String { rawValue }
}

enum FamilySource: String, Codable, CaseIterable, Identifiable {
    case group
    case people

    var id: String { rawValue }

    var title: String {
        switch self {
        case .group: "Contact Group"
        case .people: "Selected People"
        }
    }
}

enum CareRole: String, Codable, CaseIterable, Identifiable {
    case doctor
    case pediatrician

    var id: String { rawValue }

    var title: String {
        switch self {
        case .doctor: "Doctor"
        case .pediatrician: "Pediatrician"
        }
    }

    var pluralTitle: String {
        switch self {
        case .doctor: "Doctors"
        case .pediatrician: "Pediatricians"
        }
    }

    var systemImage: String {
        switch self {
        case .doctor: "stethoscope"
        case .pediatrician: "cross.case.fill"
        }
    }
}

struct ReminderItem: Identifiable, Hashable {
    var id: String
    var title: String
    var notes: String
    var isCompleted: Bool
    var dueDate: Date?
    var dueHasTime: Bool
    /// When `isCompleted` was set. Used to tally who finished what in a given week.
    var completionDate: Date?
    var createdAt: Date
    var listID: String
    var listName: String
    var bucket: ReminderBucket
    /// True when the Reminders app already has an alarm on this item.
    var hasAlarm: Bool
    /// Set when the reminder has a recurrence rule. Chore templates use it.
    var choreFrequency: ChoreFrequency?
    /// Parsed from an `Assigned:` line in the notes against the adults known
    /// at load time, by `ReminderStore`. The title is not used.
    var assignee: HouseholdPerson?
    /// Parsed from a `Kid-ID:` line in the notes — which kid earns stars
    /// when this chore is completed. `nil` for a chore not credited to a kid.
    var kidID: String?
    /// Parsed from a `Stars:` line in the notes, defaulting to 1.
    var starValue: Int = 1
    /// Set when this row is a custom list's item (see
    /// `HouseholdCustomListItem`) rather than a House/Tasks to-do — `bucket`
    /// is `.tasks` as a placeholder in that case, so any check for "is this
    /// a Tasks row" must also check this is `nil` first.
    var customListID: String? = nil

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled" : trimmed
    }

    /// Notes with assignment, aisle, and chore lines removed, for display and editing.
    var notesBody: String {
        ReminderNotes.displayBody(in: notes)
    }

    var isOverdue: Bool {
        isOverdue(at: Date(), calendar: .current)
    }

    /// `isOverdue`, with the clock and calendar injectable for deterministic
    /// testing (midnight rollover, DST, other time zones).
    func isOverdue(at now: Date, calendar: Calendar = .current) -> Bool {
        guard !isCompleted, let dueDate else { return false }
        if dueHasTime {
            return dueDate < now
        }
        return calendar.startOfDay(for: dueDate) < calendar.startOfDay(for: now)
    }

    /// Whether `dueDate` falls on the same calendar day as `now` — time-of-day
    /// is ignored even for a timed due date, matching how the To-Dos tab
    /// groups "due today" separately from "overdue".
    func isDueToday(at now: Date, calendar: Calendar = .current) -> Bool {
        guard let dueDate else { return false }
        return calendar.isDate(dueDate, inSameDayAs: now)
    }

    var dueDescription: String? {
        guard let dueDate else { return nil }
        let calendar = Calendar.current
        if dueHasTime {
            if calendar.isDateInToday(dueDate) {
                return "Today \(dueDate.formatted(date: .omitted, time: .shortened))"
            }
            if calendar.isDateInTomorrow(dueDate) {
                return "Tomorrow \(dueDate.formatted(date: .omitted, time: .shortened))"
            }
            if calendar.isDateInYesterday(dueDate) {
                return "Yesterday \(dueDate.formatted(date: .omitted, time: .shortened))"
            }
            return dueDate.formatted(date: .abbreviated, time: .shortened)
        }
        if calendar.isDateInToday(dueDate) { return "Today" }
        if calendar.isDateInTomorrow(dueDate) { return "Tomorrow" }
        if calendar.isDateInYesterday(dueDate) { return "Yesterday" }
        return dueDate.formatted(date: .abbreviated, time: .omitted)
    }
}

extension Array where Element == ReminderItem {
    /// Newest incomplete items first, then completed items.
    func sortedForShopping() -> [ReminderItem] {
        sorted { lhs, rhs in
            if lhs.isCompleted != rhs.isCompleted {
                return !lhs.isCompleted && rhs.isCompleted
            }
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt > rhs.createdAt
            }
            return lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle) == .orderedAscending
        }
    }

    /// Incomplete first, overdue first, then soonest due date, then title.
    func sortedForTodos() -> [ReminderItem] {
        sorted { lhs, rhs in
            if lhs.isCompleted != rhs.isCompleted {
                return !lhs.isCompleted && rhs.isCompleted
            }
            if lhs.isOverdue != rhs.isOverdue {
                return lhs.isOverdue && !rhs.isOverdue
            }
            switch (lhs.dueDate, rhs.dueDate) {
            case let (left?, right?) where left != right:
                return left < right
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            default:
                break
            }
            let titleOrder = lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle)
            if titleOrder != .orderedSame {
                return titleOrder == .orderedAscending
            }
            return lhs.createdAt < rhs.createdAt
        }
    }
}

struct TodoDraft: Equatable {
    var id: String?
    var title: String
    var notes: String
    var assignee: HouseholdPerson?
    var bucket: ReminderBucket
    var hasDueDate: Bool
    var dueDate: Date
    var dueHasTime: Bool
    /// Non-nil when this draft targets a custom list instead of `bucket` —
    /// see `HouseholdCustomListItem`.
    var customListID: String? = nil

    static func create(bucket: ReminderBucket) -> TodoDraft {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        return TodoDraft(
            id: nil,
            title: "",
            notes: "",
            assignee: nil,
            bucket: bucket == .groceries || bucket == .milestones || bucket == .pantry ? .house : bucket,
            hasDueDate: false,
            dueDate: tomorrow,
            dueHasTime: false
        )
    }

    static func create(customListID: String) -> TodoDraft {
        var draft = TodoDraft.create(bucket: .house)
        draft.customListID = customListID
        return draft
    }
}

extension TodoDraft {
    /// Kept in an extension so the memberwise initializer used by `create` stays available.
    init(item: ReminderItem) {
        self.init(
            id: item.id,
            title: item.title,
            notes: item.notesBody,
            assignee: item.assignee,
            bucket: item.bucket == .groceries || item.bucket == .milestones || item.bucket == .pantry ? .house : item.bucket,
            hasDueDate: item.dueDate != nil,
            dueDate: item.dueDate ?? Date(),
            dueHasTime: item.dueHasTime,
            customListID: item.customListID
        )
    }
}

struct ReminderListInfo: Identifiable {
    let id: String
    var title: String
    var source: String
    var allowsModifications: Bool
    var tint: Color
}

struct CalendarInfo: Identifiable {
    let id: String
    var title: String
    var source: String
    var sourceID: String
    var allowsModifications: Bool
    var tint: Color
    /// EventKit’s Birthdays calendar, as opposed to a calendar the family named themselves.
    var isBirthdayCalendar: Bool

    var sourceTitle: String {
        source.nilIfBlank ?? "Other"
    }

    var selectionSnapshot: ScheduleCalendarSnapshot {
        ScheduleCalendarSnapshot(
            id: id,
            title: title,
            isBirthdayCalendar: isBirthdayCalendar,
            allowsModifications: allowsModifications
        )
    }
}

struct EventCalendarBadge: Identifiable {
    var id: String
    var title: String
    var tint: Color
    var allowsModifications: Bool
}

struct CalendarEventItem: Identifiable {
    /// Unique per occurrence so a repeating event can appear more than once in a week.
    let id: String
    let calendarItemIdentifier: String
    var title: String
    var location: String
    var notes: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var calendarID: String
    var calendarTitle: String
    var tint: Color
    var isRecurring: Bool
    /// Every calendar this row came from. One badge when the event is only on
    /// one calendar. The first badge is the copy that opens in the editor.
    var badges: [EventCalendarBadge] = []

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled" : trimmed
    }

    var timeRangeLabel: String {
        if isAllDay { return "All day" }
        let startText = start.formatted(date: .omitted, time: .shortened)
        let endText = end.formatted(date: .omitted, time: .shortened)
        return "\(startText) – \(endText)"
    }

    /// Calendar names for this row, editable copy first when the same time was on two calendars.
    var calendarLabel: String {
        let titles = badges.map(\.title).filter { !$0.isEmpty }
        if titles.isEmpty { return calendarTitle }
        return titles.joined(separator: " · ")
    }

    /// All-day `end` is the inclusive last day. Timed `end` is the real end date.
    func occurs(on day: Date, calendar: Calendar = .current) -> Bool {
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return false }
        if isAllDay {
            let first = calendar.startOfDay(for: start)
            let last = calendar.startOfDay(for: end)
            return first < dayEnd && last >= dayStart
        }
        return end > dayStart && start < dayEnd
    }
}

struct EventDraft: Hashable {
    /// EventKit calendar-item identifier. Nil for an event that has not been saved.
    var id: String?
    /// Start used to find this occurrence. Stays put while the user edits `start`.
    var occurrenceStart: Date
    var title: String
    var location: String
    var notes: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var calendarID: String
    var isRecurring: Bool
    /// Other calendars that had this same title, start, and end. Saving still changes `calendarID` only.
    var alsoOnCalendarTitles: [String] = []

    static func create(on day: Date, calendarID: String) -> EventDraft {
        let calendar = Calendar.current
        let start: Date
        if calendar.isDateInToday(day) {
            let nextHour = calendar.date(byAdding: .hour, value: 1, to: Date()) ?? Date()
            start = calendar.date(
                bySettingHour: calendar.component(.hour, from: nextHour),
                minute: 0,
                second: 0,
                of: nextHour
            ) ?? nextHour
        } else {
            start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
        }
        let end = calendar.date(byAdding: .hour, value: 1, to: start) ?? start.addingTimeInterval(3600)
        return EventDraft(
            id: nil,
            occurrenceStart: start,
            title: "",
            location: "",
            notes: "",
            start: start,
            end: end,
            isAllDay: false,
            calendarID: calendarID,
            isRecurring: false
        )
    }
}

extension EventDraft {
    /// Kept in an extension so the memberwise initializer used by `create` stays available.
    init(item: CalendarEventItem) {
        self.init(
            id: item.calendarItemIdentifier,
            occurrenceStart: item.start,
            title: item.title,
            location: item.location,
            notes: item.notes,
            start: item.start,
            end: item.end,
            isAllDay: item.isAllDay,
            calendarID: item.calendarID,
            isRecurring: item.isRecurring,
            alsoOnCalendarTitles: item.badges.dropFirst().map(\.title)
        )
    }
}

struct LabeledPhone: Identifiable, Hashable {
    let id: String
    var label: String
    var number: String
}

struct FamilyContact: Identifiable, Hashable {
    let id: String
    var givenName: String
    var familyName: String
    var organization: String
    var phoneNumbers: [LabeledPhone]
    var thumbnail: Data?

    var displayName: String {
        let personal = "\(givenName) \(familyName)".trimmingCharacters(in: .whitespacesAndNewlines)
        if !personal.isEmpty { return personal }
        if !organization.isEmpty { return organization }
        return "No Name"
    }

    var initials: String {
        var characters: [Character] = []
        if let first = givenName.first { characters.append(first) }
        if let first = familyName.first { characters.append(first) }
        if characters.isEmpty, let first = organization.first {
            characters.append(first)
        }
        let text = String(characters).uppercased()
        return text.isEmpty ? "?" : text
    }

    var primaryPhone: LabeledPhone? {
        phoneNumbers.first
    }
}

struct ContactGroupInfo: Identifiable, Hashable {
    let id: String
    var name: String
}

struct WiFiNetwork: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var password: String
    var note: String

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled network" : trimmed
    }

    var shareText: String {
        var lines = ["Wi-Fi: \(displayName)"]
        if !password.isEmpty {
            lines.append("Password: \(password)")
        }
        if let trimmedNote = note.nilIfBlank {
            lines.append(trimmedNote)
        }
        return lines.joined(separator: "\n")
    }
}

enum ListCreateResult {
    case created(id: String, name: String, source: String)
    case alreadyExists(id: String, name: String)
}

enum ListShareCopy {
    static func message(name: String, source: String) -> String {
        if source.localizedCaseInsensitiveContains("icloud") {
            return "“\(name)” is ready. Share it from Reminders so the other phone can see it."
        }
        return "“\(name)” is only in “\(source)” until that account is shared."
    }
}

struct HubError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

enum WeekCalendar {
    static func startOfWeek(containing date: Date, calendar: Calendar = .current) -> Date {
        let components = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        let resolved = calendar.date(from: components) ?? date
        return calendar.startOfDay(for: resolved)
    }

    static func days(containing date: Date, calendar: Calendar = .current) -> [Date] {
        let start = startOfWeek(containing: date, calendar: calendar)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    static func interval(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        let start = startOfWeek(containing: date, calendar: calendar)
        let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start.addingTimeInterval(7 * 24 * 3600)
        return DateInterval(start: start, end: end)
    }
}

/// The Schedule header's previous/next arrows.
enum ScheduleNavigation {
    /// One week or one month from `day`. Month steps go from the first of
    /// the month, so Jan 31 + 1 lands in February instead of skipping to
    /// early March.
    static func shifted(_ day: Date, by direction: Int, month: Bool, calendar: Calendar) -> Date {
        guard month else {
            return calendar.date(byAdding: .weekOfYear, value: direction, to: day) ?? day
        }
        let anchor = MonthCalendar.startOfMonth(containing: day, calendar: calendar)
        guard let target = calendar.date(byAdding: .month, value: direction, to: anchor) else { return day }
        // Keep the same day of the month when it exists (Mar 31 -> Apr 30).
        let wanted = calendar.component(.day, from: day)
        let length = calendar.range(of: .day, in: .month, for: target)?.count ?? 28
        let startOfDay = calendar.date(byAdding: .day, value: min(wanted, length) - 1, to: target) ?? target
        let time = day.timeIntervalSince(calendar.startOfDay(for: day))
        return time == 0 ? startOfDay : (calendar.date(byAdding: .second, value: Int(time), to: startOfDay) ?? startOfDay)
    }
}

enum MonthCalendar {
    static func startOfMonth(containing date: Date, calendar: Calendar = .current) -> Date {
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? calendar.startOfDay(for: date)
    }

    /// Every day shown in the month grid, including the leading and trailing
    /// days from adjacent months needed to fill complete weeks.
    static func gridDays(containing date: Date, calendar: Calendar = .current) -> [Date] {
        let monthStart = startOfMonth(containing: date, calendar: calendar)
        let gridStart = WeekCalendar.startOfWeek(containing: monthStart, calendar: calendar)
        let dayCount = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 28
        let monthEnd = calendar.date(byAdding: .day, value: dayCount - 1, to: monthStart) ?? monthStart
        let lastWeekStart = WeekCalendar.startOfWeek(containing: monthEnd, calendar: calendar)
        let gridEnd = calendar.date(byAdding: .day, value: 7, to: lastWeekStart) ?? lastWeekStart

        var days: [Date] = []
        var current = gridStart
        while current < gridEnd {
            days.append(current)
            guard let next = calendar.date(byAdding: .day, value: 1, to: current) else { break }
            current = next
        }
        return days
    }

    /// Covers every day shown in the grid, so events for leading/trailing days
    /// from adjacent months load along with the visible month.
    static func interval(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        let days = gridDays(containing: date, calendar: calendar)
        guard let first = days.first, let last = days.last,
              let end = calendar.date(byAdding: .day, value: 1, to: last) else {
            return WeekCalendar.interval(containing: date, calendar: calendar)
        }
        return DateInterval(start: first, end: end)
    }
}


/// Compact status copy for the To-Dos header (Direction B "Warm & Clear").
/// Never reports "All caught up" when to-dos are due today or overdue.
enum TodosSummaryLine {
    /// Leading emphasized segment + trailing muted segments (joined with " · ").
    struct Parts: Equatable, Sendable {
        var primary: String
        var trailing: [String]
    }

    static func headline(overdue: Int, dueToday: Int) -> String {
        if overdue > 0 {
            return overdue == 1 ? "1 overdue" : "\(overdue) overdue"
        }
        if dueToday > 0 {
            return dueToday == 1 ? "1 due today" : "\(dueToday) due today"
        }
        return "All caught up"
    }

    static func parts(overdue: Int, dueToday: Int, upcoming: Int) -> Parts {
        if overdue > 0 {
            let primary = overdue == 1 ? "1 overdue" : "\(overdue) overdue"
            var rest: [String] = []
            if dueToday > 0 { rest.append("\(dueToday) due today") }
            if upcoming > 0 { rest.append("\(upcoming) upcoming") }
            return Parts(primary: primary, trailing: rest)
        }
        if dueToday > 0 {
            let primary = dueToday == 1 ? "1 due today" : "\(dueToday) due today"
            var rest: [String] = []
            if upcoming > 0 { rest.append("\(upcoming) upcoming") }
            rest.append("nothing overdue")
            return Parts(primary: primary, trailing: rest)
        }
        if upcoming > 0 {
            return Parts(primary: "\(upcoming) upcoming", trailing: ["nothing overdue"])
        }
        return Parts(primary: "All caught up", trailing: [])
    }
}
