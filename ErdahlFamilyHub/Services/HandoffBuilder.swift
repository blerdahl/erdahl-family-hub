import Foundation

/// Builds a `HandoffSnapshot` for the "Hand off" card: the last feed, sleep,
/// and diaper within the window, the next-feed estimate, meds given in the
/// window with their next-dose-OK times, and today's open to-dos.
///
/// `feeds`/`sleeps`/`diapers` are the caller's choice of source: `jack`
/// is pinned to one kid (see `FamilyProfileStore.firstKidID`), so the
/// caller passes `jack.feedEvents`/etc. for that kid and
/// `JackNativeLogStore` events for every other kid, rather than this
/// function reading `JackStore` directly and mixing them up.
@MainActor
enum HandoffBuilder {
    static func make(
        childName: String,
        kidID: String?,
        windowHours: Double,
        feeds: [JackFeedEvent],
        sleeps: [JackSleepEvent],
        diapers: [JackDiaperEvent],
        birthdate: Date? = nil,
        activeSleepStart: Date? = nil,
        calendar: Calendar,
        health: JackHealthStore,
        reminders: ReminderStore,
        now: Date = Date()
    ) -> HandoffSnapshot {
        let windowStart = now.addingTimeInterval(-windowHours * 3600)
        let doses = kidID.map(health.doses(forKidID:)) ?? []

        return HandoffSnapshot(
            childName: childName,
            windowHours: windowHours,
            generatedAt: now,
            lastFeed: lastFeedEvent(feeds, windowStart: windowStart, now: now, calendar: calendar),
            lastSleep: lastSleepEvent(sleeps, windowStart: windowStart, now: now, calendar: calendar),
            lastDiaper: lastDiaperEvent(diapers, windowStart: windowStart, now: now, calendar: calendar),
            nextFeed: JackSummary.nextFeedEstimate(feeds: feeds, now: now, calendar: calendar),
            nextNap: JackSummary.nextNapEstimate(sleeps: sleeps, activeSleepStart: activeSleepStart, birthdate: birthdate, now: now, calendar: calendar),
            dosesGiven: dosesGiven(doses, windowStart: windowStart, now: now),
            nextDoses: nextDoses(doses, health: health, kidID: kidID, windowStart: windowStart, now: now),
            todosDueToday: todosDueToday(reminders, now: now, calendar: calendar)
        )
    }

    private static func lastFeedEvent(_ feeds: [JackFeedEvent], windowStart: Date, now: Date, calendar: Calendar) -> HandoffEvent? {
        guard let feed = feeds.filter({ $0.start >= windowStart && $0.start <= now }).max(by: { $0.start < $1.start }) else {
            return nil
        }
        return HandoffEvent(
            title: JackSummary.feedTitle(feed),
            time: feed.start,
            timeLabel: JackSummary.timeLabel(feed.start, calendar: calendar),
            ago: JackSummary.timeSince(from: feed.start, to: now)
        )
    }

    private static func lastSleepEvent(_ sleeps: [JackSleepEvent], windowStart: Date, now: Date, calendar: Calendar) -> HandoffEvent? {
        guard let sleep = sleeps.filter({ $0.start >= windowStart && $0.start <= now }).max(by: { $0.start < $1.start }) else {
            return nil
        }
        return HandoffEvent(
            title: JackSummary.sleepTitle(sleep),
            time: sleep.start,
            timeLabel: JackSummary.timeLabel(sleep.start, calendar: calendar),
            ago: JackSummary.timeSince(from: sleep.start, to: now)
        )
    }

    private static func lastDiaperEvent(_ diapers: [JackDiaperEvent], windowStart: Date, now: Date, calendar: Calendar) -> HandoffEvent? {
        guard let diaper = diapers.filter({ $0.start >= windowStart && $0.start <= now }).max(by: { $0.start < $1.start }) else {
            return nil
        }
        return HandoffEvent(
            title: diaper.kind.title,
            time: diaper.start,
            timeLabel: JackSummary.timeLabel(diaper.start, calendar: calendar),
            ago: JackSummary.timeSince(from: diaper.start, to: now)
        )
    }

    private static func dosesGiven(_ doses: [MedicineDoseRecord], windowStart: Date, now: Date) -> [HandoffDose] {
        doses
            .filter { $0.time >= windowStart && $0.time <= now }
            .sorted { $0.time > $1.time }
            .map { dose in
                HandoffDose(
                    id: dose.id,
                    name: dose.medicineName,
                    amount: dose.amount,
                    time: dose.time,
                    timeLabel: JackMedicineSchedule.timeLabel(dose.time)
                )
            }
    }

    /// Next-dose-OK time for each medicine given inside the window, in the
    /// order it was first given.
    private static func nextDoses(_ doses: [MedicineDoseRecord], health: JackHealthStore, kidID: String?, windowStart: Date, now: Date) -> [HandoffNextDose] {
        guard let kidID else { return [] }
        var seen = Set<String>()
        var keys: [String] = []
        for dose in doses where dose.time >= windowStart && dose.time <= now {
            if seen.insert(dose.medicineKey).inserted {
                keys.append(dose.medicineKey)
            }
        }
        return keys.compactMap { key -> HandoffNextDose? in
            guard let last = health.lastDose(forKey: key, kidID: kidID), let nextOK = health.nextDoseOK(forKey: key, kidID: kidID) else { return nil }
            return HandoffNextDose(
                id: key,
                name: last.medicineName,
                time: nextOK,
                timeLabel: JackMedicineSchedule.timeLabel(nextOK),
                isReady: nextOK <= now
            )
        }
    }

    private static func todosDueToday(_ reminders: ReminderStore, now: Date, calendar: Calendar) -> [ReminderItem] {
        reminders.todos
            .filter { !$0.isCompleted && ($0.isOverdue || isDueToday($0, now: now, calendar: calendar)) }
            .sortedForTodos()
    }

    private static func isDueToday(_ item: ReminderItem, now: Date, calendar: Calendar) -> Bool {
        guard let due = item.dueDate else { return false }
        return calendar.isDate(due, inSameDayAs: now)
    }
}
