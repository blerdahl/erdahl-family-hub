import Foundation

/// A calendar as the schedule needs it, without EventKit or SwiftUI types, so the
/// choice of which calendars to show can be tested on its own.
struct ScheduleCalendarSnapshot: Equatable {
    var id: String
    var title: String
    var isBirthdayCalendar: Bool
    var allowsModifications: Bool
}

/// Saved on this iPhone. `knownIDs` remembers calendars we have already decided
/// about, so a calendar the user turned off stays off, while a calendar that
/// appears later (a parent's shared calendar, a newly added account) still gets
/// the first-run default.
struct ScheduleCalendarChoices: Equatable {
    var enabledIDs: Set<String>
    var knownIDs: Set<String>
    var isReady: Bool

    static let unset = ScheduleCalendarChoices(enabledIDs: [], knownIDs: [], isReady: false)
}

enum ScheduleCalendarPolicy {
    /// Birthdays, and read-only calendars with “holiday” in the name, stay off
    /// until someone turns them on. Those lists are public holidays and contact
    /// birthdays, which crowd the week. A parent's shared iCloud calendar or their
    /// Google calendars do not match, so they are included the first time they
    /// show up. A calendar the family can edit is kept even if the name says
    /// “holiday”, because that one is theirs.
    static func includeByDefault(_ calendar: ScheduleCalendarSnapshot) -> Bool {
        !isBirthday(calendar) && !isReadOnlyHoliday(calendar)
    }

    static func isBirthday(_ calendar: ScheduleCalendarSnapshot) -> Bool {
        if calendar.isBirthdayCalendar { return true }
        let name = normalizedTitle(calendar.title)
        return name == "birthdays" || name == "birthday"
    }

    static func isReadOnlyHoliday(_ calendar: ScheduleCalendarSnapshot) -> Bool {
        guard !calendar.allowsModifications else { return false }
        let name = normalizedTitle(calendar.title)
        return holidayWords.contains { name.contains($0) }
    }

    /// "Holidays" as Apple's subscribed holiday calendar is titled in common
    /// device languages (already case- and accent-folded), so it stays off by
    /// default on a non-English iPhone too.
    static let holidayWords: [String] = [
        "holiday", "feiertag", "fetes", "jours feries", "feriados", "festivos",
        "festivita", "festivi", "feestdagen", "helgdagar", "helligdag", "pyhapaiv",
        "swieta", "праздн", "祝日", "节假日", "假日", "假期", "공휴일", "tatil"
    ]

    static func reconcile(
        _ choices: ScheduleCalendarChoices,
        calendars: [ScheduleCalendarSnapshot]
    ) -> ScheduleCalendarChoices {
        var next = choices
        if !next.isReady {
            next.enabledIDs = []
            next.knownIDs = []
            for calendar in calendars {
                next.knownIDs.insert(calendar.id)
                if includeByDefault(calendar) {
                    next.enabledIDs.insert(calendar.id)
                }
            }
            next.isReady = true
            return next
        }

        for calendar in calendars where !next.knownIDs.contains(calendar.id) {
            next.knownIDs.insert(calendar.id)
            if includeByDefault(calendar) {
                next.enabledIDs.insert(calendar.id)
            }
        }
        return next
    }

    static func enablingAll(
        _ choices: ScheduleCalendarChoices,
        calendars: [ScheduleCalendarSnapshot]
    ) -> ScheduleCalendarChoices {
        var next = choices
        next.isReady = true
        for calendar in calendars {
            next.knownIDs.insert(calendar.id)
            next.enabledIDs.insert(calendar.id)
        }
        return next
    }

    /// Turns holiday and birthday calendars off. Leaves every other choice alone.
    static func hidingHolidaysAndBirthdays(
        _ choices: ScheduleCalendarChoices,
        calendars: [ScheduleCalendarSnapshot]
    ) -> ScheduleCalendarChoices {
        var next = choices
        next.isReady = true
        for calendar in calendars {
            next.knownIDs.insert(calendar.id)
            if !includeByDefault(calendar) {
                next.enabledIDs.remove(calendar.id)
            }
        }
        return next
    }

    static func normalizedTitle(_ title: String) -> String {
        title
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}

/// One occurrence on one calendar, before duplicates are folded together.
struct ScheduleEventRecord: Equatable {
    var occurrenceID: String
    var calendarItemIdentifier: String
    var title: String
    var location: String
    var notes: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var calendarID: String
    var calendarTitle: String
    var isRecurring: Bool
    var allowsModifications: Bool
}

struct MergedCalendarRef: Equatable, Identifiable {
    var id: String
    var title: String
    var allowsModifications: Bool
}

struct MergedScheduleEvent: Equatable {
    /// The copy we open when someone taps the row. A calendar they can edit wins
    /// over a read-only copy of the same time.
    var record: ScheduleEventRecord
    /// Every calendar this time came from, editable one first.
    var calendars: [MergedCalendarRef]
}

enum ScheduleEventMerger {
    /// Folds events that share a title, start, and end into one row.
    /// Title matching ignores capitalization and extra spaces. Start and end
    /// have to be the same instant. The first time each distinct event is seen
    /// keeps its place in the list.
    static func merge(_ events: [ScheduleEventRecord]) -> [MergedScheduleEvent] {
        var groups: [Key: [ScheduleEventRecord]] = [:]
        var order: [Key] = []
        for event in events {
            let key = Key(event)
            if groups[key] == nil {
                order.append(key)
                groups[key] = []
            }
            groups[key]?.append(event)
        }
        return order.compactMap { key in
            groups[key].map(mergeGroup)
        }
    }

    private struct Key: Hashable {
        var title: String
        var start: Date
        var end: Date

        init(_ event: ScheduleEventRecord) {
            title = ScheduleCalendarPolicy.normalizedTitle(event.title)
            start = event.start
            end = event.end
        }
    }

    private static func mergeGroup(_ group: [ScheduleEventRecord]) -> MergedScheduleEvent {
        let sorted = group.sorted { lhs, rhs in
            if lhs.allowsModifications != rhs.allowsModifications {
                return lhs.allowsModifications && !rhs.allowsModifications
            }
            let titleOrder = lhs.calendarTitle.localizedCaseInsensitiveCompare(rhs.calendarTitle)
            if titleOrder != .orderedSame {
                return titleOrder == .orderedAscending
            }
            return lhs.calendarID < rhs.calendarID
        }

        var seen = Set<String>()
        var unique: [ScheduleEventRecord] = []
        for event in sorted where seen.insert(event.calendarID).inserted {
            unique.append(event)
        }

        let primary = unique[0]
        let location = firstText(unique.map(\.location))
        let notes = firstText(unique.map(\.notes))
        var record = primary
        record.location = location
        record.notes = notes
        return MergedScheduleEvent(
            record: record,
            calendars: unique.map {
                MergedCalendarRef(id: $0.calendarID, title: $0.calendarTitle, allowsModifications: $0.allowsModifications)
            }
        )
    }

    private static func firstText(_ values: [String]) -> String {
        for value in values {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return ""
    }
}
