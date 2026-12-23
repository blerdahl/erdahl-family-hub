import EventKit
import Foundation

/// How a chore repeats. The live schedule is an `EKRecurrenceRule` on the
/// house list reminder. This value is the part the editor and the tests use.
enum ChoreFrequency: Equatable, Hashable {
    case daily
    case weekly(weekday: Int)

    var summary: String {
        switch self {
        case .daily:
            return "Daily"
        case .weekly(let weekday):
            return "Every \(ChoreSchedule.weekdayName(weekday))"
        }
    }

    func makeRule() -> EKRecurrenceRule {
        switch self {
        case .daily:
            return EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil)
        case .weekly(let weekday):
            return EKRecurrenceRule(
                recurrenceWith: .weekly,
                interval: 1,
                daysOfTheWeek: [EKRecurrenceDayOfWeek(Self.weekday(weekday))],
                daysOfTheMonth: nil,
                monthsOfTheYear: nil,
                weeksOfTheYear: nil,
                daysOfTheYear: nil,
                setPositions: nil,
                end: nil
            )
        }
    }

    private static func weekday(_ weekday: Int) -> EKWeekday {
        switch weekday {
        case 1:
            return .sunday
        case 2:
            return .monday
        case 3:
            return .tuesday
        case 4:
            return .wednesday
        case 5:
            return .thursday
        case 6:
            return .friday
        case 7:
            return .saturday
        default:
            return .sunday
        }
    }

    /// The chore repeat for an imported Apple Reminders rule. Chores only
    /// repeat every day or on one weekday each week, so anything else
    /// (monthly, yearly, every other week, several weekdays) imports as a
    /// one-time item rather than turning into a daily chore.
    static func from(rules: [EKRecurrenceRule]?, due: Date?, calendar: Calendar = .current) -> ChoreFrequency? {
        guard let rules, rules.count == 1, let rule = rules.first, rule.interval <= 1 else { return nil }
        switch rule.frequency {
        case .daily:
            return .daily
        case .weekly:
            let days = rule.daysOfTheWeek ?? []
            guard days.count <= 1 else { return nil }
            let weekday = days.first?.dayOfTheWeek.rawValue
                ?? due.map { calendar.component(.weekday, from: $0) }
                ?? calendar.firstWeekday
            return .weekly(weekday: weekday)
        default:
            return nil
        }
    }
}

enum ChoreSchedule {
    static func weekdayName(_ weekday: Int, calendar: Calendar = .current) -> String {
        let symbols = calendar.weekdaySymbols
        let index = weekday - 1
        guard symbols.indices.contains(index) else { return "Weekly" }
        return symbols[index]
    }

    /// The first due date for a new or edited template. A weekly chore lands on
    /// the chosen weekday, including today when today matches.
    static func initialDate(start: Date, frequency: ChoreFrequency, hasTime: Bool, calendar: Calendar = .current) -> Date {
        let time = calendar.dateComponents([.hour, .minute], from: start)
        let dayStart = calendar.startOfDay(for: start)
        let day: Date
        switch frequency {
        case .daily:
            day = dayStart
        case .weekly(let weekday):
            if calendar.component(.weekday, from: dayStart) == weekday {
                day = dayStart
            } else {
                day = nextDate(after: dayStart, frequency: frequency, calendar: calendar)
            }
        }
        guard hasTime else { return day }
        let hour = time.hour ?? 9
        let minute = time.minute ?? 0
        return ChoreSchedule.at(hour: hour, minute: minute, on: day, calendar: calendar)
    }

    /// The occurrence strictly after `date`, keeping the clock time when the
    /// reminder has one.
    static func nextDate(after date: Date, frequency: ChoreFrequency, calendar: Calendar = .current) -> Date {
        let time = calendar.dateComponents([.hour, .minute], from: date)
        let start = calendar.startOfDay(for: date)
        let day: Date
        switch frequency {
        case .daily:
            day = calendar.date(byAdding: .day, value: 1, to: start) ?? date.addingTimeInterval(24 * 60 * 60)
        case .weekly(let weekday):
            var cursor = calendar.date(byAdding: .day, value: 1, to: start) ?? date.addingTimeInterval(24 * 60 * 60)
            var found = cursor
            for _ in 0..<14 {
                if calendar.component(.weekday, from: cursor) == weekday {
                    found = cursor
                    break
                }
                cursor = calendar.date(byAdding: .day, value: 1, to: cursor) ?? cursor.addingTimeInterval(24 * 60 * 60)
            }
            day = found
        }
        guard let hour = time.hour else { return day }
        return at(hour: hour, minute: time.minute ?? 0, on: day, calendar: calendar)
    }

    /// The due date for the next occurrence when a repeating chore is checked
    /// off. Normally the occurrence after this one's due date. When the chore
    /// was overdue by more than one turn (a daily chore last due three days
    /// ago), that would still be in the past, so missed turns are skipped and
    /// the next occurrence lands today (date-only) or later than `now` (timed).
    static func nextDueAfterCompletion(dueDate: Date, hasTime: Bool, frequency: ChoreFrequency, now: Date, calendar: Calendar = .current) -> Date {
        var next = nextDate(after: dueDate, frequency: frequency, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        // Bounded so a corrupt far-past due date can't spin.
        for _ in 0..<4000 {
            let stillMissed = hasTime ? next <= now : calendar.startOfDay(for: next) < today
            guard stillMissed else { break }
            let following = nextDate(after: next, frequency: frequency, calendar: calendar)
            guard following > next else { break }
            next = following
        }
        return next
    }

    /// `hour:minute` on `day`. When that clock time doesn't exist (the hour
    /// skipped when clocks spring forward) it lands the same distance past
    /// midnight instead of collapsing to midnight itself.
    static func at(hour: Int, minute: Int, on day: Date, calendar: Calendar) -> Date {
        if let exact = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) {
            return exact
        }
        return calendar.startOfDay(for: day).addingTimeInterval(TimeInterval(hour * 3600 + minute * 60))
    }
}

struct ChoreSnapshot: Equatable {
    var id: String
    var choreID: String
    var assignee: HouseholdPerson?
    var alternates: Bool
    var isCompleted: Bool
    var completedAt: Date?
    var rotatedFrom: String?
}

struct ChoreAssigneeUpdate: Equatable {
    var id: String
    var assignee: HouseholdPerson
    var rotatedFrom: String
}

/// Who does the next turn. Alternating cycles through the configured adults
/// in order, so with two adults it swaps between them the same way it always
/// did. With fewer than two adults there is nobody to hand off to, so the
/// chore keeps its current person. An unassigned chore stays unassigned, and
/// a chore that does not alternate keeps its person.
enum ChoreRotation {
    static func nextAssignee(current: HouseholdPerson?, alternates: Bool, adults: [FamilyAdultProfile]) -> HouseholdPerson? {
        guard alternates, let person = current, adults.count > 1,
              let index = adults.firstIndex(where: { $0.id == person.rawValue }) else {
            return current
        }
        let next = adults[(index + 1) % adults.count]
        return HouseholdPerson(adultID: next.id)
    }

    /// One update per chore series. The open reminder rotates when it still
    /// carries the same person as the latest completion and this completion
    /// has not already been applied (`rotatedFrom`).
    static func updates(for snapshots: [ChoreSnapshot], adults: [FamilyAdultProfile]) -> [ChoreAssigneeUpdate] {
        let ids = Set(snapshots.map(\.choreID))
        var result: [ChoreAssigneeUpdate] = []
        for choreID in ids.sorted() {
            let group = snapshots.filter { $0.choreID == choreID }
            let open = group.filter { !$0.isCompleted }
            guard open.count == 1, let current = open.first, current.alternates else { continue }
            guard let latest = latestCompleted(in: group) else { continue }
            guard current.rotatedFrom != latest.id else { continue }
            guard current.assignee == latest.assignee else { continue }
            guard let next = nextAssignee(current: latest.assignee, alternates: true, adults: adults) else { continue }
            result.append(ChoreAssigneeUpdate(id: current.id, assignee: next, rotatedFrom: latest.id))
        }
        return result
    }

    private static func latestCompleted(in group: [ChoreSnapshot]) -> ChoreSnapshot? {
        let completed = group.filter(\.isCompleted)
        return completed.max { lhs, rhs in
            let left = lhs.completedAt ?? .distantPast
            let right = rhs.completedAt ?? .distantPast
            if left != right {
                return left < right
            }
            return lhs.id < rhs.id
        }
    }
}

struct ChoreDraft: Equatable, Identifiable {
    var choreID: String?
    var reminderID: String?
    var title: String
    var assignee: HouseholdPerson?
    var alternates: Bool
    var weekly: Bool
    var weekday: Int
    var start: Date
    var hasTime: Bool
    /// Which kid earns stars when this chore is completed, if any.
    var kidID: String?
    /// Stars earned per completion, for the optional "bigger chore" case.
    var starValue: Int = 1

    var id: String { reminderID ?? choreID ?? "new-chore" }

    var frequency: ChoreFrequency {
        if weekly {
            return .weekly(weekday: min(max(weekday, 1), 7))
        }
        return .daily
    }

    static func create(on day: Date = Date(), assignee: HouseholdPerson? = nil, kidID: String? = nil) -> ChoreDraft {
        ChoreDraft(
            choreID: nil,
            reminderID: nil,
            title: "",
            assignee: assignee,
            alternates: false,
            weekly: false,
            weekday: Calendar.current.component(.weekday, from: day),
            start: day,
            hasTime: false,
            kidID: kidID
        )
    }
}

extension ChoreDraft {
    init(item: ReminderItem) {
        let weekly: Bool
        let weekday: Int
        switch item.choreFrequency {
        case .weekly(let day):
            weekly = true
            weekday = day
        case .daily, nil:
            weekly = false
            weekday = Calendar.current.component(.weekday, from: item.dueDate ?? Date())
        }
        self.init(
            choreID: ChoreTag.choreID(in: item.notes),
            reminderID: item.id,
            title: item.title,
            assignee: item.assignee,
            alternates: ChoreTag.alternates(in: item.notes),
            weekly: weekly,
            weekday: weekday,
            start: item.dueDate ?? Date(),
            hasTime: item.dueHasTime,
            kidID: ChoreTag.kidID(in: item.notes),
            starValue: ChoreTag.starValue(in: item.notes)
        )
    }
}

struct ChoreStarter: Identifiable, Equatable {
    var id: String
    var title: String
    var weekly: Bool
    var weekday: Int
    var hasTime: Bool
    var hour: Int
    var minute: Int

    static let examples: [ChoreStarter] = [
        ChoreStarter(id: "bottles", title: "Wash bottles", weekly: false, weekday: 1, hasTime: false, hour: 9, minute: 0),
        ChoreStarter(id: "laundry", title: "Laundry", weekly: true, weekday: 7, hasTime: false, hour: 9, minute: 0),
        ChoreStarter(id: "trash", title: "Trash night", weekly: true, weekday: 5, hasTime: true, hour: 19, minute: 0),
        ChoreStarter(id: "crib", title: "Change crib sheets", weekly: true, weekday: 1, hasTime: false, hour: 9, minute: 0)
    ]

    func draft(calendar: Calendar = .current) -> ChoreDraft {
        let day = calendar.startOfDay(for: Date())
        let start = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        return ChoreDraft(
            choreID: nil,
            reminderID: nil,
            title: title,
            assignee: nil,
            alternates: false,
            weekly: weekly,
            weekday: weekday,
            start: start,
            hasTime: hasTime
        )
    }
}

/// Chore metadata lives in the reminder notes so both phones see it.
/// `Chore-ID` ties the series together. `Rotate: alternate` turns on swapping.
/// `Rotated-From` remembers which completion already moved the assignee.
enum ChoreTag {
    static func choreID(in notes: String) -> String? {
        firstValue(prefix: "chore-id:", in: notes)
    }

    static func alternates(in notes: String) -> Bool {
        guard let value = firstValue(prefix: "rotate:", in: notes) else { return false }
        return value.lowercased() == "alternate"
    }

    static func rotatedFrom(in notes: String) -> String? {
        firstValue(prefix: "rotated-from:", in: notes)
    }

    /// Which kid this chore's stars go to, if the chore is credited to one.
    static func kidID(in notes: String) -> String? {
        firstValue(prefix: "kid-id:", in: notes)
    }

    /// How many stars a completion of this chore earns its kid. Missing or
    /// invalid values default to 1 so old chores (saved before stars
    /// existed) still earn a star once a kid is assigned.
    static func starValue(in notes: String) -> Int {
        guard let raw = firstValue(prefix: "stars:", in: notes), let value = Int(raw), value > 0 else {
            return 1
        }
        return value
    }

    static func body(in notes: String) -> String {
        joined(lines(in: notes).filter { !isChoreLine($0) })
    }

    static func choreNotes(
        id: String,
        alternates: Bool,
        rotatedFrom: String?,
        assignee: HouseholdPerson?,
        kidID: String? = nil,
        starValue: Int = 1,
        body: String,
        adults: [FamilyAdultProfile]
    ) -> String {
        let base = compose(id: id, alternates: alternates, rotatedFrom: rotatedFrom, kidID: kidID, starValue: starValue, body: body)
        return AssigneeTag.notes(applying: assignee, to: base, adults: adults)
    }

    static func applyingStoredLines(from source: String, to notes: String) -> String {
        let cleaned = body(in: notes)
        guard let id = choreID(in: source) else { return cleaned }
        return compose(
            id: id,
            alternates: alternates(in: source),
            rotatedFrom: rotatedFrom(in: source),
            kidID: kidID(in: source),
            starValue: starValue(in: source),
            body: cleaned
        )
    }

    /// Sets or clears the `Kid-ID:` line, leaving every other chore line
    /// (and the assignment line) in place.
    /// `notes` without the `Rotate: alternate` line — for a chore handed to a
    /// kid or to Anyone, where there's no pair of adults left to swap.
    static func removingAlternates(from notes: String) -> String {
        guard alternates(in: notes) else { return notes }
        let kept = trimmed(lines(in: notes).filter { value(after: "rotate:", in: $0) == nil })
        return kept.joined(separator: "\n")
    }

    static func applyingKidID(_ kidID: String?, to notes: String) -> String {
        var kept = lines(in: notes).filter { value(after: "kid-id:", in: $0) == nil }
        kept = trimmed(kept)
        if let kidID {
            let trimmedID = kidID.trimmingCharacters(in: .whitespaces)
            if !trimmedID.isEmpty {
                kept.append("Kid-ID: \(trimmedID)")
            }
        }
        return kept.joined(separator: "\n")
    }

    /// Swaps the assignee and records which completion caused it, leaving the
    /// chore id, rotate line, aisle line, and any other notes in place.
    static func applyingRotation(assignee: HouseholdPerson, rotatedFrom: String, to notes: String, adults: [FamilyAdultProfile]) -> String {
        var kept = lines(in: notes).filter { line in
            value(after: "rotated-from:", in: line) == nil && value(after: "assigned:", in: line) == nil
        }
        kept = trimmed(kept)
        kept.append("Rotated-From: \(rotatedFrom)")
        let token = AssigneeTag.resolvedPerson(stored: assignee.rawValue, adults: adults)?.rawValue ?? assignee.rawValue
        kept.append("Assigned: \(token)")
        return kept.joined(separator: "\n")
    }

    private static func compose(id: String, alternates: Bool, rotatedFrom: String?, kidID: String? = nil, starValue: Int = 1, body: String) -> String {
        var kept = trimmed(lines(in: body).filter { !isChoreLine($0) })
        kept.append("Chore-ID: \(id)")
        if alternates {
            kept.append("Rotate: alternate")
        }
        if let rotatedFrom, !rotatedFrom.trimmingCharacters(in: .whitespaces).isEmpty {
            kept.append("Rotated-From: \(rotatedFrom)")
        }
        if let kidID, !kidID.trimmingCharacters(in: .whitespaces).isEmpty {
            kept.append("Kid-ID: \(kidID)")
        }
        if starValue != 1 {
            kept.append("Stars: \(starValue)")
        }
        return kept.joined(separator: "\n")
    }

    private static func isChoreLine(_ line: String) -> Bool {
        value(after: "chore-id:", in: line) != nil
            || value(after: "rotate:", in: line) != nil
            || value(after: "rotated-from:", in: line) != nil
            || value(after: "kid-id:", in: line) != nil
            || value(after: "stars:", in: line) != nil
    }

    private static func firstValue(prefix: String, in notes: String) -> String? {
        for line in lines(in: notes) {
            if let value = value(after: prefix, in: line), !value.isEmpty {
                return value
            }
        }
        return nil
    }

    private static func value(after prefix: String, in line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.lowercased().hasPrefix(prefix) else { return nil }
        return trimmed.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
    }

    private static func lines(in notes: String) -> [String] {
        notes
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
    }

    private static func trimmed(_ lines: [String]) -> [String] {
        var kept = lines
        while kept.first?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            kept.removeFirst()
        }
        while kept.last?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            kept.removeLast()
        }
        return kept
    }

    private static func joined(_ lines: [String]) -> String {
        trimmed(lines).joined(separator: "\n")
    }
}

enum ReminderNotes {
    static func displayBody(in notes: String) -> String {
        let withoutPantry = PantryTag.body(in: notes)
        return ChoreTag.body(in: AisleTag.body(in: AssigneeTag.body(in: withoutPantry)))
    }

    /// The to-do editor shows the plain note. Aisle, chore, and assignment
    /// lines from the saved reminder are written back around that text.
    static func merging(body: String, assignee: HouseholdPerson?, source: String, adults: [FamilyAdultProfile]) -> String {
        let withAisle = AisleTag.notes(applying: AisleTag.aisle(in: source), to: body)
        let withChore = ChoreTag.applyingStoredLines(from: source, to: withAisle)
        return AssigneeTag.notes(applying: assignee, to: withChore, adults: adults)
    }
}
