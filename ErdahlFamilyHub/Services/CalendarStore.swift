import EventKit
import Observation
import SwiftUI

@MainActor
@Observable
final class CalendarStore: HubErrorReporting {
    private let eventStore: EKEventStore
    private let settings: HubSettings

    private(set) var authorization: EKAuthorizationStatus
    private(set) var calendars: [CalendarInfo] = []
    private(set) var events: [CalendarEventItem] = []
    private(set) var hasLoaded = false
    private(set) var anchor = Date()
    var errorMessage: String?

    private var isRequestingAccess = false

    init(eventStore: EKEventStore, settings: HubSettings) {
        self.eventStore = eventStore
        self.settings = settings
        authorization = EKEventStore.authorizationStatus(for: .event)
    }

    var access: HubAccess {
        AccessMapping.reminders(authorization)
    }

    var writableCalendars: [CalendarInfo] {
        calendars.filter(\.allowsModifications)
    }

    func prepare() async {
        authorization = EKEventStore.authorizationStatus(for: .event)
        if access == .notDetermined {
            guard !isRequestingAccess else { return }
            isRequestingAccess = true
            do {
                _ = try await eventStore.requestFullAccessToEvents()
            } catch {
                errorMessage = error.localizedDescription
            }
            isRequestingAccess = false
            authorization = EKEventStore.authorizationStatus(for: .event)
        }
        if access == .granted {
            load(containing: anchor)
        }
    }

    func load(containing date: Date) {
        anchor = date
        authorization = EKEventStore.authorizationStatus(for: .event)
        guard access == .granted else {
            if access != .notDetermined {
                events = []
                calendars = []
                hasLoaded = true
            }
            return
        }

        calendars = eventStore.calendars(for: .event)
            .map(makeInfo)
            .sorted { lhs, rhs in
                if lhs.allowsModifications != rhs.allowsModifications {
                    return lhs.allowsModifications && !rhs.allowsModifications
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }

        let interval = WeekCalendar.interval(containing: date)
        let predicate = eventStore.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        events = eventStore.events(matching: predicate).map(makeItem)
        hasLoaded = true
    }

    func reloadAnchor() {
        load(containing: anchor)
    }

    func events(on day: Date) -> [CalendarEventItem] {
        events
            .filter { $0.occurs(on: day) }
            .sorted { lhs, rhs in
                if lhs.isAllDay != rhs.isAllDay {
                    return lhs.isAllDay && !rhs.isAllDay
                }
                if lhs.start != rhs.start {
                    return lhs.start < rhs.start
                }
                return lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle) == .orderedAscending
            }
    }

    func preferredCalendarID() -> String {
        if let id = settings.defaultCalendarID,
           calendars.contains(where: { $0.id == id && $0.allowsModifications }) {
            return id
        }
        if let identifier = eventStore.defaultCalendarForNewEvents?.calendarIdentifier,
           calendars.contains(where: { $0.id == identifier && $0.allowsModifications }) {
            return identifier
        }
        return writableCalendars.first?.id ?? ""
    }

    func save(_ draft: EventDraft) throws {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw HubError(message: "Add a title first.")
        }
        guard access == .granted else {
            throw HubError(message: "Allow full calendar access first.")
        }
        guard let calendar = eventStore.calendar(withIdentifier: draft.calendarID) else {
            throw HubError(message: "Choose a calendar for this event.")
        }
        guard calendar.allowsContentModifications else {
            throw HubError(message: "“\(calendar.title)” is read-only. Pick a calendar you can edit.")
        }

        let event: EKEvent
        if draft.id != nil {
            guard let existing = event(matching: draft) else {
                throw HubError(message: "That event is no longer on the calendar.")
            }
            event = existing
        } else {
            event = EKEvent(eventStore: eventStore)
        }

        event.calendar = calendar
        event.title = title
        event.location = draft.location.nilIfBlank
        event.notes = draft.notes.nilIfBlank

        if draft.isAllDay {
            let bounds = Self.allDayBounds(start: draft.start, end: max(draft.start, draft.end))
            event.timeZone = TimeZone(secondsFromGMT: 0)
            event.isAllDay = true
            event.startDate = bounds.start
            event.endDate = bounds.end
        } else {
            event.timeZone = .current
            event.isAllDay = false
            event.startDate = draft.start
            if draft.end > draft.start {
                event.endDate = draft.end
            } else {
                event.endDate = Calendar.current.date(byAdding: .hour, value: 1, to: draft.start) ?? draft.start.addingTimeInterval(3600)
            }
        }

        try eventStore.save(event, span: .thisEvent, commit: true)
        load(containing: anchor)
    }

    func delete(_ draft: EventDraft) throws {
        guard draft.id != nil, let event = event(matching: draft) else { return }
        guard event.calendar?.allowsContentModifications != false else {
            throw HubError(message: "“\(event.calendar?.title ?? "This calendar")” is read-only.")
        }
        try eventStore.remove(event, span: .thisEvent, commit: true)
        load(containing: anchor)
    }

    private func makeInfo(_ calendar: EKCalendar) -> CalendarInfo {
        CalendarInfo(
            id: calendar.calendarIdentifier,
            title: calendar.title,
            source: calendar.source.title,
            allowsModifications: calendar.allowsContentModifications,
            tint: Color(cgColor: calendar.cgColor)
        )
    }

    /// All-day EventKit dates are midnight in GMT. Compare and write year/month/day
    /// in that calendar so an event created in Calendar.app stays on the same day.
    private static var gmtCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }

    private static func allDayBounds(start: Date, end: Date) -> (start: Date, end: Date) {
        let local = Calendar.current
        let startParts = local.dateComponents([.year, .month, .day], from: start)
        let endParts = local.dateComponents([.year, .month, .day], from: end)
        let gmt = gmtCalendar
        let startDate = gmt.date(from: startParts) ?? start
        let inclusiveEnd = gmt.date(from: endParts) ?? startDate
        let exclusiveEnd = gmt.date(byAdding: .day, value: 1, to: inclusiveEnd) ?? startDate.addingTimeInterval(24 * 3600)
        return (startDate, exclusiveEnd)
    }

    private static func localDay(fromAllDay date: Date) -> Date {
        let parts = gmtCalendar.dateComponents([.year, .month, .day], from: date)
        return Calendar.current.date(from: parts) ?? Calendar.current.startOfDay(for: date)
    }

    private func event(matching draft: EventDraft) -> EKEvent? {
        guard let identifier = draft.id else { return nil }
        let windowStart = Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: draft.occurrenceStart)) ?? draft.occurrenceStart
        let windowEnd = Calendar.current.date(byAdding: .day, value: 2, to: Calendar.current.startOfDay(for: draft.occurrenceStart)) ?? draft.occurrenceStart
        let predicate = eventStore.predicateForEvents(withStart: windowStart, end: windowEnd, calendars: nil)
        let matches = eventStore.events(matching: predicate).filter { $0.calendarItemIdentifier == identifier }
        if let exact = matches.first(where: { isSameOccurrence($0, as: draft) }) {
            return exact
        }
        if let item = eventStore.calendarItem(withIdentifier: identifier) as? EKEvent, !item.hasRecurrenceRules {
            return item
        }
        return matches.first
    }

    private func isSameOccurrence(_ event: EKEvent, as draft: EventDraft) -> Bool {
        if event.isAllDay {
            let eventDay = Self.localDay(fromAllDay: event.startDate)
            return Calendar.current.isDate(eventDay, inSameDayAs: draft.occurrenceStart)
        }
        return abs(event.startDate.timeIntervalSince(draft.occurrenceStart)) < 60
    }

    private func makeItem(_ event: EKEvent) -> CalendarEventItem {
        let isAllDay = event.isAllDay
        let start: Date
        let end: Date
        if isAllDay {
            start = Self.localDay(fromAllDay: event.startDate)
            let exclusive = Self.localDay(fromAllDay: event.endDate)
            let inclusive = Calendar.current.date(byAdding: .day, value: -1, to: exclusive) ?? start
            end = max(start, Calendar.current.startOfDay(for: inclusive))
        } else {
            start = event.startDate
            end = event.endDate
        }
        let identifier = event.calendarItemIdentifier
        return CalendarEventItem(
            id: "\(identifier)\u{001E}\(start.timeIntervalSince1970)",
            calendarItemIdentifier: identifier,
            title: event.title ?? "",
            location: event.location ?? "",
            notes: event.notes ?? "",
            start: start,
            end: end,
            isAllDay: isAllDay,
            calendarID: event.calendar?.calendarIdentifier ?? "",
            calendarTitle: event.calendar?.title ?? "Calendar",
            tint: event.calendar.map { Color(cgColor: $0.cgColor) } ?? .accentColor,
            isRecurring: event.hasRecurrenceRules
        )
    }
}
