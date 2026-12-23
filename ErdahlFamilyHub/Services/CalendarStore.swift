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
    /// Events overlapping today and the next six days, from the calendars turned on.
    private(set) var comingUp: [CalendarEventItem] = []
    private(set) var hasLoaded = false
    private(set) var anchor = Date()
    /// Whether `events` covers a week or a full visible month. `ScheduleView` sets this.
    private(set) var mode: ScheduleMode = .week
    var errorMessage: String?

    private var isRequestingAccess = false
    private let changeObserverBox = StoreChangeObserver()

    init(eventStore: EKEventStore, settings: HubSettings) {
        self.eventStore = eventStore
        self.settings = settings
        authorization = EKEventStore.authorizationStatus(for: .event)
        changeObserverBox.owner = self
        NotificationCenter.default.addObserver(
            changeObserverBox,
            selector: #selector(StoreChangeObserver.eventStoreChanged),
            name: .EKEventStoreChanged,
            object: eventStore
        )
    }

    /// Calendars currently turned on for the schedule.
    var includedCalendars: [CalendarInfo] {
        let enabled = settings.scheduleCalendarChoices.enabledIDs
        return calendars.filter { enabled.contains($0.id) }
    }

    var calendarGroups: [CalendarAccountGroup] {
        let grouped = Dictionary(grouping: calendars, by: \.sourceID)
        return grouped.map { sourceID, items in
            CalendarAccountGroup(
                id: sourceID,
                title: items.first?.sourceTitle ?? "Other",
                calendars: items.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            )
        }
        .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    var scheduleCalendarSummary: String {
        let total = calendars.count
        guard total > 0 else { return "None yet" }
        let shown = includedCalendars.count
        if shown == total { return "All" }
        return "\(shown) of \(total)"
    }

    var access: HubAccess {
        AccessMapping.reminders(authorization)
    }

    var writableCalendars: [CalendarInfo] {
        calendars.filter(\.allowsModifications)
    }

    func prepare() async {
        #if DEBUG
        if DemoSeed.isActive { return }
        #endif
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
        #if DEBUG
        if DemoSeed.isActive { return }
        #endif
        anchor = date
        authorization = EKEventStore.authorizationStatus(for: .event)
        guard access == .granted else {
            if access != .notDetermined {
                events = []
                comingUp = []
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

        let updatedChoices = ScheduleCalendarPolicy.reconcile(
            settings.scheduleCalendarChoices,
            calendars: calendars.map(\.selectionSnapshot)
        )
        if updatedChoices != settings.scheduleCalendarChoices {
            settings.setScheduleCalendarChoices(updatedChoices)
        }

        let interval = mode == .month ? MonthCalendar.interval(containing: date) : WeekCalendar.interval(containing: date)
        events = events(in: interval, choices: updatedChoices)
        let horizonStart = Calendar.current.startOfDay(for: Date())
        let horizonEnd = Calendar.current.date(byAdding: .day, value: 7, to: horizonStart)
            ?? horizonStart.addingTimeInterval(7 * 24 * 3600)
        comingUp = events(in: DateInterval(start: horizonStart, end: horizonEnd), choices: updatedChoices)
            .sorted { lhs, rhs in
                if lhs.start != rhs.start { return lhs.start < rhs.start }
                return lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle) == .orderedAscending
            }
        hasLoaded = true
    }

    /// Reloads the week already on screen. `RootTabView` calls this when EventKit
    /// posts `EKEventStoreChanged`, and this store listens for that notice too,
    /// so a calendar a parent shares or an account added in Settings shows up
    /// without leaving the schedule.
    func reloadAnchor() {
        load(containing: anchor)
    }

    /// `ScheduleView` calls this when the Week/Month toggle changes, so the next
    /// fetch covers the right span.
    func setMode(_ newMode: ScheduleMode) {
        guard mode != newMode else { return }
        mode = newMode
        guard access == .granted else { return }
        load(containing: anchor)
    }

    func setCalendar(_ id: String, included: Bool) {
        var choices = settings.scheduleCalendarChoices
        choices.isReady = true
        choices.knownIDs.insert(id)
        if included {
            choices.enabledIDs.insert(id)
        } else {
            choices.enabledIDs.remove(id)
        }
        settings.setScheduleCalendarChoices(choices)
        reloadAnchor()
    }

    func includeAllCalendars() {
        settings.setScheduleCalendarChoices(
            ScheduleCalendarPolicy.enablingAll(
                settings.scheduleCalendarChoices,
                calendars: calendars.map(\.selectionSnapshot)
            )
        )
        reloadAnchor()
    }

    func hideHolidayAndBirthdayCalendars() {
        settings.setScheduleCalendarChoices(
            ScheduleCalendarPolicy.hidingHolidaysAndBirthdays(
                settings.scheduleCalendarChoices,
                calendars: calendars.map(\.selectionSnapshot)
            )
        )
        reloadAnchor()
    }

    /// `calendars: nil` would search every calendar on the phone, including ones
    /// turned off in Settings. An empty list is not the same as nil on every iOS
    /// version, so skip the query when nothing is selected.
    private func events(in interval: DateInterval, choices: ScheduleCalendarChoices) -> [CalendarEventItem] {
        let selected = calendars.filter { choices.enabledIDs.contains($0.id) }
        let selectedIDs = Set(selected.map(\.id))
        let ekCalendars = selected.compactMap { eventStore.calendar(withIdentifier: $0.id) }
        guard !ekCalendars.isEmpty else { return [] }

        let predicate = eventStore.predicateForEvents(withStart: interval.start, end: interval.end, calendars: ekCalendars)
        let records = eventStore.events(matching: predicate).compactMap { event -> ScheduleEventRecord? in
            guard let calendarID = event.calendar?.calendarIdentifier, selectedIDs.contains(calendarID) else { return nil }
            return makeRecord(event)
        }
        let colors = Dictionary(calendars.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ScheduleEventMerger.merge(records).map { item(from: $0, colors: colors) }
    }

    /// A fresh EventKit read that does not change the week on screen.
    func eventsForAsk(on day: Date) -> [CalendarEventItem] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        return eventsForAsk(in: DateInterval(start: start, end: end))
    }

    func eventsForAsk(in interval: DateInterval) -> [CalendarEventItem] {
        events(in: interval, choices: settings.scheduleCalendarChoices)
            .sorted { lhs, rhs in
                if lhs.start != rhs.start {
                    return lhs.start < rhs.start
                }
                return lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle) == .orderedAscending
            }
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

    /// Events on `day` from today through the next six days (`comingUp`), which
    /// doesn't follow the week or month currently open on the Schedule tab.
    /// The Today widget and the morning brief use this, so browsing another
    /// week in Schedule doesn't empty today's widget or the brief.
    func comingUpEvents(on day: Date) -> [CalendarEventItem] {
        comingUp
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

    @discardableResult
    func save(_ draft: EventDraft) throws -> String {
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
            // `event` above is the value being edited, so the lookup method
            // has to be called on self. Xcode 26 treats the bare name as the value.
            guard let existing = self.event(matching: draft) else {
                if draft.isRecurring {
                    throw HubError(message: "That event changed since it was opened. Close it and try again.")
                }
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
        return event.calendarItemIdentifier
    }

    /// Doctor visits from the Kids tab. The alarm is 24 hours before the start.
    func addJackVisit(title: String, start: Date, note: String, childName: String) throws -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw HubError(message: "Add a name for the visit.")
        }
        guard access == .granted else {
            throw HubError(message: "Allow full calendar access to put the visit on the calendar.")
        }
        let calendarID = preferredCalendarID()
        guard let calendar = eventStore.calendar(withIdentifier: calendarID), calendar.allowsContentModifications else {
            throw HubError(message: "Choose a calendar you can edit under Settings → New events.")
        }
        let event = EKEvent(eventStore: eventStore)
        event.calendar = calendar
        let child = childName.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank ?? "Visit"
        event.title = "\(child) · \(trimmed)"
        var lines = ["Milestones"]
        if let trimmedNote = note.nilIfBlank {
            lines.append(trimmedNote)
        }
        event.notes = lines.joined(separator: "\n")
        event.timeZone = .current
        event.isAllDay = false
        event.startDate = start
        let end = Calendar.current.date(byAdding: .hour, value: 1, to: start) ?? start.addingTimeInterval(3600)
        event.endDate = end
        event.addAlarm(EKAlarm(relativeOffset: -24 * 60 * 60))
        try eventStore.save(event, span: .thisEvent, commit: true)
        load(containing: anchor)
        return event.calendarItemIdentifier
    }

    func deleteCalendarItem(id: String) {
        guard access == .granted else { return }
        guard let event = eventStore.calendarItem(withIdentifier: id) as? EKEvent else { return }
        guard event.calendar?.allowsContentModifications != false else { return }
        try? eventStore.remove(event, span: .thisEvent, commit: true)
        load(containing: anchor)
    }

    func delete(_ draft: EventDraft) throws {
        guard draft.id != nil else { return }
        guard let event = self.event(matching: draft) else {
            if draft.isRecurring {
                throw HubError(message: "That event changed since it was opened. Close it and try again.")
            }
            return
        }
        guard event.calendar?.allowsContentModifications != false else {
            throw HubError(message: "“\(event.calendar?.title ?? "This calendar")” is read-only.")
        }
        try eventStore.remove(event, span: .thisEvent, commit: true)
        load(containing: anchor)
    }

    private func makeInfo(_ calendar: EKCalendar) -> CalendarInfo {
        let sourceID = calendar.source.sourceIdentifier.nilIfBlank ?? "source:\(calendar.source.title)"
        let birthday = calendar.type == .birthday || calendar.source.sourceType == .birthdays
        return CalendarInfo(
            id: calendar.calendarIdentifier,
            title: calendar.title,
            source: calendar.source.title,
            sourceID: sourceID,
            allowsModifications: calendar.allowsContentModifications,
            tint: Color(cgColor: calendar.cgColor),
            isBirthdayCalendar: birthday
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
        // A repeating event whose opened occurrence moved (for example on a
        // partner's phone) has several same-id occurrences nearby; guessing
        // could change or delete a different day. Ask for a refresh instead.
        return nil
    }

    private func isSameOccurrence(_ event: EKEvent, as draft: EventDraft) -> Bool {
        if event.isAllDay {
            let eventDay = Self.localDay(fromAllDay: event.startDate)
            return Calendar.current.isDate(eventDay, inSameDayAs: draft.occurrenceStart)
        }
        return abs(event.startDate.timeIntervalSince(draft.occurrenceStart)) < 60
    }

    private func makeRecord(_ event: EKEvent) -> ScheduleEventRecord {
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
        let calendar = event.calendar
        return ScheduleEventRecord(
            occurrenceID: "\(identifier)\u{001E}\(start.timeIntervalSince1970)",
            calendarItemIdentifier: identifier,
            title: event.title ?? "",
            location: event.location ?? "",
            notes: event.notes ?? "",
            start: start,
            end: end,
            isAllDay: isAllDay,
            calendarID: calendar?.calendarIdentifier ?? "",
            calendarTitle: calendar?.title ?? "Calendar",
            isRecurring: event.hasRecurrenceRules,
            allowsModifications: calendar?.allowsContentModifications ?? false
        )
    }

    private func item(from merged: MergedScheduleEvent, colors: [String: CalendarInfo]) -> CalendarEventItem {
        let record = merged.record
        let badges = merged.calendars.map { ref in
            EventCalendarBadge(
                id: ref.id,
                title: ref.title,
                tint: colors[ref.id]?.tint ?? .accentColor,
                allowsModifications: ref.allowsModifications
            )
        }
        return CalendarEventItem(
            id: record.occurrenceID,
            calendarItemIdentifier: record.calendarItemIdentifier,
            title: record.title,
            location: record.location,
            notes: record.notes,
            start: record.start,
            end: record.end,
            isAllDay: record.isAllDay,
            calendarID: record.calendarID,
            calendarTitle: badges.first?.title ?? record.calendarTitle,
            tint: badges.first?.tint ?? .accentColor,
            isRecurring: record.isRecurring,
            badges: badges
        )
    }
}

struct CalendarAccountGroup: Identifiable {
    var id: String
    var title: String
    var calendars: [CalendarInfo]
}

#if DEBUG
extension CalendarStore {
    /// `DemoSeed`'s entry point: sets `events`/`comingUp` directly and marks
    /// authorization as granted, so Schedule and Home's week outlook render
    /// the sample events instead of a permission wall. `prepare()`/
    /// `load(containing:)` are both guarded to no-op while
    /// `DemoSeed.isActive`, so a later reload never overwrites this with a
    /// real — and, in a CI simulator, empty or permission-walled —
    /// EventKit read.
    func applyDemoEvents(_ events: [CalendarEventItem]) {
        authorization = .fullAccess
        let family = CalendarInfo(
            id: "demo-calendar",
            title: "Family",
            source: "Demo",
            sourceID: "demo-source",
            allowsModifications: true,
            tint: HubColor.sage,
            isBirthdayCalendar: false
        )
        self.calendars = [family]
        settings.setScheduleCalendarChoices(
            ScheduleCalendarPolicy.enablingAll(.unset, calendars: [family.selectionSnapshot])
        )
        self.events = events
        let horizonStart = Calendar.current.startOfDay(for: Date())
        let horizonEnd = Calendar.current.date(byAdding: .day, value: 7, to: horizonStart) ?? horizonStart.addingTimeInterval(7 * 24 * 3600)
        self.comingUp = events
            .filter { $0.start < horizonEnd && $0.end > horizonStart }
            .sorted { $0.start < $1.start }
        hasLoaded = true
    }
}
#endif

/// Holds the EventKit change callback without making `CalendarStore` an `NSObject`.
private final class StoreChangeObserver: NSObject {
    weak var owner: CalendarStore?

    @objc func eventStoreChanged() {
        Task { @MainActor in
            self.owner?.reloadAnchor()
        }
    }
}
