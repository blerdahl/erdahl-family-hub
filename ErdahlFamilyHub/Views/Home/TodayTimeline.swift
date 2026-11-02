import SwiftUI

/// One row in Home's unified Today timeline: a baby log entry, a calendar
/// event, a to-do/chore due today, or a grocery reminder due today. Letting
/// all four share one chronological list is what replaces the separate
/// "Today's priorities" and "Today" sections that used to duplicate this
/// view of the day.
enum TodayTimelineItem: Identifiable {
    case babyEvent(JackTimelineEntry)
    case event(CalendarEventItem)
    case task(ReminderItem)
    case grocery(ReminderItem)

    var id: String {
        switch self {
        case .babyEvent(let entry): return "baby-\(entry.id)"
        case .event(let event): return "event-\(event.id)"
        case .task(let item): return "task-\(item.id)"
        case .grocery(let item): return "grocery-\(item.id)"
        }
    }

    var title: String {
        switch self {
        case .babyEvent(let entry): return entry.title
        case .event(let event): return event.displayTitle
        case .task(let item): return item.displayTitle
        case .grocery(let item): return item.displayTitle
        }
    }

    var systemImage: String {
        switch self {
        case .babyEvent(let entry): return entry.symbolName
        case .event: return "calendar"
        case .task: return "checklist"
        case .grocery: return "cart.fill"
        }
    }

    /// Already happened and no longer needs attention: a baby log entry (a
    /// record of something past by definition), a calendar event that's
    /// finished, or a completed to-do/grocery. An overdue-but-undone to-do
    /// stays out of this bucket since it still needs doing.
    func isEarlier(now: Date) -> Bool {
        switch self {
        case .babyEvent: return true
        case .event(let event): return event.isAllDay ? false : event.end <= now
        case .task(let item): return item.isCompleted
        case .grocery(let item): return item.isCompleted
        }
    }

    /// All-day events and no-time due dates sort before timed items, matching
    /// the convention already used for the week outlook's day detail.
    var isAllDayLike: Bool {
        switch self {
        case .babyEvent: return false
        case .event(let event): return event.isAllDay
        case .task(let item): return item.dueDate == nil || !item.dueHasTime
        case .grocery(let item): return item.dueDate == nil || !item.dueHasTime
        }
    }

    var sortDate: Date {
        switch self {
        case .babyEvent(let entry): return entry.start
        case .event(let event): return event.start
        case .task(let item): return item.dueDate ?? .distantFuture
        case .grocery(let item): return item.dueDate ?? .distantFuture
        }
    }

    var timeLabel: String? {
        switch self {
        case .babyEvent(let entry): return entry.timeLabel
        case .event(let event): return event.isAllDay ? "All day" : event.start.formatted(date: .omitted, time: .shortened)
        case .task(let item): return item.dueHasTime ? item.dueDate?.formatted(date: .omitted, time: .shortened) : nil
        case .grocery(let item): return item.dueHasTime ? item.dueDate?.formatted(date: .omitted, time: .shortened) : nil
        }
    }
}

extension [TodayTimelineItem] {
    /// All-day/no-time items first, then by time, then by title.
    func sortedChronologically() -> [TodayTimelineItem] {
        sorted { lhs, rhs in
            if lhs.isAllDayLike != rhs.isAllDayLike { return lhs.isAllDayLike && !rhs.isAllDayLike }
            if lhs.sortDate != rhs.sortDate { return lhs.sortDate < rhs.sortDate }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }
}

/// Home's unified Today card: baby events, calendar events, and to-dos and
/// groceries due today in one chronological list, with a "Now" marker and
/// earlier/completed items tucked into a collapsed disclosure so the card
/// stays calm instead of listing everything at once.
struct TodayTimelineSection: View {
    @Environment(FamilyProfileStore.self) private var familyProfile

    var items: [TodayTimelineItem]
    var now: Date
    var onToggleReminder: (ReminderItem) -> Void
    var onSelectEvent: () -> Void
    var onSelectBaby: () -> Void

    private var adults: [FamilyAdultProfile] {
        familyProfile.profile?.adults ?? []
    }

    private var earlierItems: [TodayTimelineItem] {
        Array(items.filter { $0.isEarlier(now: now) }.sortedChronologically().reversed())
    }

    private var upcomingItems: [TodayTimelineItem] {
        items.filter { !$0.isEarlier(now: now) }.sortedChronologically()
    }

    var body: some View {
        HubSectionCard(icon: "list.bullet.clipboard.fill", title: "Today", tint: HubColor.sectionHome) {
            VStack(alignment: .leading, spacing: 10) {
                if !earlierItems.isEmpty {
                    DisclosureGroup("Earlier today (\(earlierItems.count))") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(earlierItems) { item in
                                row(for: item)
                            }
                        }
                        .padding(.top, 10)
                    }
                    .font(.subheadline.weight(.semibold))
                    .tint(.secondary)
                }

                nowMarker
                if !upcomingItems.isEmpty {
                    ForEach(upcomingItems) { item in
                        row(for: item)
                    }
                } else {
                    Text(earlierItems.isEmpty ? "Nothing on the list today 🎉" : "Nothing else today 🎉")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var nowMarker: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Color.accentColor)
                .frame(width: 6, height: 6)
            Text("Now")
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.accentColor)
            Rectangle()
                .fill(Color.accentColor.opacity(0.25))
                .frame(height: 1)
        }
    }

    @ViewBuilder
    private func row(for item: TodayTimelineItem) -> some View {
        switch item {
        case .babyEvent(let entry):
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(HubColor.jordyn)
                    .frame(width: 4, height: 22)
                timeText(item.timeLabel)
                Text(entry.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: entry.symbolName)
                    .font(.caption)
                    .foregroundStyle(HubColor.jordyn)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onSelectBaby)
        case .event(let event):
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(event.personMarker(adults: adults) ?? event.tint)
                    .frame(width: 4, height: 22)
                timeText(item.timeLabel)
                Text(event.displayTitle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onSelectEvent)
        case .task(let task):
            reminderRow(task, timeLabel: item.timeLabel, tint: HubColor.sectionTodos)
        case .grocery(let grocery):
            reminderRow(grocery, timeLabel: item.timeLabel, tint: HubColor.sectionGroceries)
        }
    }

    private func reminderRow(_ item: ReminderItem, timeLabel: String?, tint: Color) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(item.isOverdue ? Color.red : tint)
                .frame(width: 4, height: 22)
            timeText(timeLabel)
            Text(item.displayTitle)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .strikethrough(item.isCompleted)
                .foregroundStyle(item.isCompleted ? .secondary : .primary)
            Spacer(minLength: 8)
            CheckCircle(
                isOn: item.isCompleted,
                accessibilityLabel: "Mark \(item.displayTitle) done"
            ) {
                onToggleReminder(item)
            }
        }
    }

    @ViewBuilder
    private func timeText(_ label: String?) -> some View {
        if let label {
            Text(label)
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)
        }
    }
}
