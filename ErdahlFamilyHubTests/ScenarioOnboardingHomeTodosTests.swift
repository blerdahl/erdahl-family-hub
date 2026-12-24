import EventKit
import SwiftUI
import XCTest
@testable import ErdahlFamilyHub

/// Broad scenario-test round: fresh-install onboarding end to end through
/// `FamilyProfileStore`, Home's unified Today timeline (`TodayTimelineItem`),
/// `HomeGrocerySummary` at scale, `ReminderItem.isOverdue(at:calendar:)`/
/// `isDueToday(at:calendar:)` across time zones and DST, and `ReminderStore`
/// end to end (House/Tasks/custom lists/built-in list renaming & hiding)
/// against a temp-file-backed `FamilySyncStore` so nothing here touches the
/// shared on-disk cache or CloudKit.
final class ScenarioOnboardingHomeTodosTests: XCTestCase {
    @MainActor
    private struct Harness {
        var defaults: UserDefaults
        var familyCloud: FamilyCloud
        var familySync: FamilySyncStore
        var settings: HubSettings
        var familyProfile: FamilyProfileStore
        var reminders: ReminderStore
    }

    @MainActor
    private func makeHarness(name: String = #function) -> Harness {
        let suite = "ScenarioOnboardingHomeTodosTests.\(name).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let cacheURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(suite).json")
        try? FileManager.default.removeItem(at: cacheURL)
        addTeardownBlock {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: cacheURL)
        }

        let familyCloud = FamilyCloud(defaults: defaults)
        let familySync = FamilySyncStore(familyCloud: familyCloud, defaults: defaults, cacheURL: cacheURL)
        let settings = HubSettings(defaults: defaults)
        let familyProfile = FamilyProfileStore(familySync: familySync, familyCloud: familyCloud, defaults: defaults)
        let reminders = ReminderStore(eventStore: EKEventStore(), settings: settings, familySync: familySync, familyProfile: familyProfile)
        return Harness(defaults: defaults, familyCloud: familyCloud, familySync: familySync, settings: settings, familyProfile: familyProfile, reminders: reminders)
    }

    // MARK: - Onboarding

    @MainActor
    func testFreshInstallNeedsOnboardingUntilFinished() async {
        let harness = makeHarness()
        harness.familyProfile.prepareForLaunch(settings: harness.settings)
        XCTAssertTrue(harness.familyProfile.needsOnboarding)
        XCTAssertNil(harness.familyProfile.profile)

        let profile = FamilyProfile(familyName: "The Test Family", adults: [.create(name: "Alex", color: .blue)], kids: [])
        await harness.familyProfile.finishOnboarding(with: profile)
        XCTAssertFalse(harness.familyProfile.needsOnboarding)
        XCTAssertEqual(harness.familyProfile.profile?.familyName, "The Test Family")
    }

    /// An install that already has household data (a care role set, in this
    /// case) before `FamilyProfile` ever existed skips onboarding and is
    /// auto-seeded with `FamilyProfile.seededForExistingInstall` instead.
    @MainActor
    func testInstallWithPriorDataSkipsOnboardingAndAutoSeeds() {
        let harness = makeHarness()
        harness.settings.setCareRole(.pediatrician, for: "contact-1")
        harness.familyProfile.prepareForLaunch(settings: harness.settings)
        XCTAssertFalse(harness.familyProfile.needsOnboarding)
        XCTAssertEqual(harness.familyProfile.profile?.adults.count, FamilyProfile.seededForExistingInstall.adults.count)
        XCTAssertEqual(harness.familyProfile.profile?.kids.count, FamilyProfile.seededForExistingInstall.kids.count)
    }

    /// 0 kids, 1 kid, multiple kids, and Unicode names must all round-trip
    /// through onboarding the same way.
    @MainActor
    func testOnboardingSupportsVaryingKidCountsAndUnicodeNames() async {
        let kidSets: [[FamilyKidProfile]] = [
            [],
            [.create(name: "Zoë", birthday: nil)],
            [
                .create(name: "Zoë", birthday: nil),
                .create(name: "Jiàn", birthday: nil),
                .create(name: "Søren", birthday: nil)
            ]
        ]
        for kids in kidSets {
            let harness = makeHarness(name: "kids-\(kids.count)")
            harness.familyProfile.prepareForLaunch(settings: harness.settings)
            XCTAssertTrue(harness.familyProfile.needsOnboarding, "kids.count=\(kids.count)")

            let profile = FamilyProfile(familyName: "", adults: [.create(name: "Parent", color: .blue)], kids: kids)
            await harness.familyProfile.finishOnboarding(with: profile)
            XCTAssertFalse(harness.familyProfile.needsOnboarding, "kids.count=\(kids.count)")
            XCTAssertEqual(harness.familyProfile.profile?.kids.count, kids.count, "kids.count=\(kids.count)")

            if kids.isEmpty {
                XCTAssertNil(harness.familyProfile.selectedKid)
                XCTAssertEqual(harness.familyProfile.kidName, "Child")
                XCTAssertNil(harness.familyProfile.firstKidID)
            } else {
                XCTAssertEqual(harness.familyProfile.selectedKid?.id, kids[0].id, "kids.count=\(kids.count)")
                XCTAssertEqual(harness.familyProfile.kidName, kids[0].name, "kids.count=\(kids.count)")
                XCTAssertEqual(harness.familyProfile.firstKidID, kids[0].id, "kids.count=\(kids.count)")
                if kids.count > 1 {
                    harness.familyProfile.selectKid(kids[1].id)
                    XCTAssertEqual(harness.familyProfile.selectedKid?.id, kids[1].id)
                    XCTAssertFalse(harness.familyProfile.isFirstKid(kids[1].id))
                    XCTAssertTrue(harness.familyProfile.isFirstKid(kids[0].id))
                }
            }
        }
    }

    @MainActor
    func testExpectedBabyRoundTripsThroughSaveAndAFreshStoreInstance() async {
        let harness = makeHarness()
        let pregnancy = FamilyPregnancy.create(dueDate: Date(timeIntervalSince1970: 1_800_000_000), name: "Bean")
        var profile = FamilyProfile(familyName: "", adults: [.create(name: "Parent", color: .blue)], kids: [])
        profile.expectedBaby = pregnancy
        await harness.familyProfile.finishOnboarding(with: profile)
        XCTAssertEqual(harness.familyProfile.profile?.expectedBaby?.name, "Bean")

        // A second store instance reading the same synced cache decodes the
        // pregnancy back out, the same way the other phone would.
        let reloaded = FamilyProfileStore(familySync: harness.familySync, familyCloud: harness.familyCloud, defaults: harness.defaults)
        XCTAssertEqual(reloaded.profile?.expectedBaby?.dueDate, pregnancy.dueDate)
        XCTAssertEqual(reloaded.profile?.expectedBaby?.name, "Bean")
    }

    /// Current list-name defaults and the auto-seeded profile must never
    /// carry the previous owning family's names — only the *legacy* name
    /// constants (kept solely so an existing Reminders list from before the
    /// rename is still found) are allowed to.
    func testNoHardcodedFamilyNamesInCurrentDefaultsOrSeededProfile() {
        let forbidden = ["Erdahl", "Jack", "Jordyn", "Ben"]
        let currentListNames = [
            ListDefaults.groceries, ListDefaults.pantry, ListDefaults.house, ListDefaults.tasks, ListDefaults.milestones,
            BuiltInListDefaults.name(for: .house), BuiltInListDefaults.name(for: .tasks),
            BuiltInListDefaults.name(for: .groceries), BuiltInListDefaults.name(for: .milestones), BuiltInListDefaults.name(for: .pantry)
        ]
        for name in currentListNames {
            for word in forbidden {
                XCTAssertFalse(name.localizedCaseInsensitiveContains(word), "name=\(name) word=\(word)")
            }
        }
        let profile = FamilyProfile.seededForExistingInstall
        for adult in profile.adults {
            for word in forbidden {
                XCTAssertFalse(adult.name.localizedCaseInsensitiveContains(word), "adult=\(adult.name) word=\(word)")
            }
        }
        for kid in profile.kids {
            for word in forbidden {
                XCTAssertFalse(kid.name.localizedCaseInsensitiveContains(word), "kid=\(kid.name) word=\(word)")
            }
        }
    }

    // MARK: - Home Today timeline

    private func event(title: String, start: Date, end: Date, isAllDay: Bool) -> CalendarEventItem {
        CalendarEventItem(
            id: UUID().uuidString, calendarItemIdentifier: UUID().uuidString, title: title, location: "", notes: "",
            start: start, end: end, isAllDay: isAllDay, calendarID: "cal", calendarTitle: "Family", tint: .blue, isRecurring: false
        )
    }

    private func reminderTask(title: String, due: Date?, hasTime: Bool, isCompleted: Bool = false) -> ReminderItem {
        ReminderItem(
            id: UUID().uuidString, title: title, notes: "", isCompleted: isCompleted, dueDate: due, dueHasTime: hasTime,
            completionDate: isCompleted ? Date() : nil, createdAt: .distantPast, listID: ReminderBucket.house.appListID,
            listName: "House", bucket: .house, hasAlarm: false, choreFrequency: nil, assignee: nil
        )
    }

    func testTodayTimelineSortsAllDayLikeItemsBeforeTimedOnesThenByTimeThenTitle() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let babyEvent = JackTimelineEntry(id: "b1", kind: .feed, title: "Bottle", timeLabel: "9:00 AM", symbolName: "drop", start: now.addingTimeInterval(-3600))
        let timedEvent = event(title: "Checkup", start: now.addingTimeInterval(1800), end: now.addingTimeInterval(2400), isAllDay: false)
        let allDayEvent = event(title: "Trip", start: now, end: now.addingTimeInterval(86400), isAllDay: true)
        let timedTask = reminderTask(title: "Call dentist", due: now.addingTimeInterval(3600), hasTime: true)
        let noTimeTask = reminderTask(title: "Aardvark errand", due: now, hasTime: false)

        let items: [TodayTimelineItem] = [.babyEvent(babyEvent), .event(timedEvent), .event(allDayEvent), .task(timedTask), .task(noTimeTask)]
        let sorted = items.sortedChronologically()

        XCTAssertTrue(sorted[0].isAllDayLike)
        XCTAssertTrue(sorted[1].isAllDayLike)
        XCTAssertFalse(sorted[2].isAllDayLike)
        XCTAssertFalse(sorted[3].isAllDayLike)
        XCTAssertFalse(sorted[4].isAllDayLike)
        // "Aardvark errand" sorts before "Trip" among the all-day-like group.
        XCTAssertEqual(sorted[0].title, "Aardvark errand")
        XCTAssertEqual(sorted[1].title, "Trip")
        // Among timed items: baby event (earlier today), then checkup, then the task.
        XCTAssertEqual(sorted[2].title, "Bottle")
        XCTAssertEqual(sorted[3].title, "Checkup")
        XCTAssertEqual(sorted[4].title, "Call dentist")
    }

    func testIsEarlierAcrossEachTimelineKind() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertTrue(TodayTimelineItem.babyEvent(JackTimelineEntry(id: "1", kind: .feed, title: "x", timeLabel: "x", symbolName: "x", start: now)).isEarlier(now: now))

        let pastEvent = event(title: "x", start: now.addingTimeInterval(-7200), end: now.addingTimeInterval(-3600), isAllDay: false)
        XCTAssertTrue(TodayTimelineItem.event(pastEvent).isEarlier(now: now))

        let futureEvent = event(title: "x", start: now.addingTimeInterval(3600), end: now.addingTimeInterval(7200), isAllDay: false)
        XCTAssertFalse(TodayTimelineItem.event(futureEvent).isEarlier(now: now))

        // All-day events never read as "earlier", regardless of their end time.
        let pastAllDay = event(title: "x", start: now.addingTimeInterval(-90_000), end: now.addingTimeInterval(-3600), isAllDay: true)
        XCTAssertFalse(TodayTimelineItem.event(pastAllDay).isEarlier(now: now))

        let doneTask = reminderTask(title: "x", due: nil, hasTime: false, isCompleted: true)
        XCTAssertTrue(TodayTimelineItem.task(doneTask).isEarlier(now: now))

        // An overdue-but-undone task still needs doing, so it is NOT "earlier".
        let overdueOpenTask = reminderTask(title: "x", due: now.addingTimeInterval(-3600), hasTime: true, isCompleted: false)
        XCTAssertFalse(TodayTimelineItem.task(overdueOpenTask).isEarlier(now: now))
    }

    /// `ReminderStore.todos` must only ever surface House/Tasks rows — never
    /// groceries, pantry, milestones, or a custom list's own items, which
    /// each have their own home elsewhere in the app.
    @MainActor
    func testReminderStoreTodosExcludesEveryNonHouseTasksBucket() async throws {
        let harness = makeHarness()
        let reminders = harness.reminders
        await reminders.prepare()

        try await reminders.addGrocery(title: "Milk")
        _ = try await reminders.addPantryItems(["Rice"])
        var houseDraft = TodoDraft.create(bucket: .house)
        houseDraft.title = "Take out trash"
        _ = try await reminders.saveTodo(houseDraft)
        var taskDraft = TodoDraft.create(bucket: .tasks)
        taskDraft.title = "Pay the water bill"
        _ = try await reminders.saveTodo(taskDraft)
        try await reminders.addMilestone(MilestoneComposer(kind: .first, date: Date(), value: "smiled", note: ""), eventID: nil, kidID: nil)
        let list = try await reminders.createCustomList(name: "Costco", icon: HouseholdCustomListIcon.cart.rawValue)
        try await reminders.addCustomListItem(title: "Paper towels", listID: list.id)
        await reminders.refresh()

        let todoTitles = Set(reminders.todos.map(\.displayTitle))
        XCTAssertEqual(todoTitles, ["Take out trash", "Pay the water bill"])
        XCTAssertFalse(reminders.todos.contains { $0.bucket == .groceries })
        XCTAssertFalse(reminders.todos.contains { $0.bucket == .pantry })
        XCTAssertFalse(reminders.todos.contains { $0.bucket == .milestones })
        XCTAssertFalse(reminders.todos.contains { $0.customListID != nil })
        XCTAssertEqual(reminders.incompleteGroceryCount, 1)
        XCTAssertEqual(reminders.incompletePantryCount, 1)
        XCTAssertEqual(reminders.openCustomListItemCount(listID: list.id), 1)
    }

    // MARK: - HomeGrocerySummary at scale and the negative-previewLimit fix

    private func groceryItem(id: String, title: String, isCompleted: Bool = false) -> ReminderItem {
        ReminderItem(
            id: id, title: title, notes: "", isCompleted: isCompleted, dueDate: nil, dueHasTime: false,
            completionDate: isCompleted ? Date() : nil, createdAt: .distantPast, listID: ReminderBucket.groceries.appListID,
            listName: "Groceries and household goods", bucket: .groceries, hasAlarm: false, choreFrequency: nil, assignee: nil
        )
    }

    func testHomeGrocerySummaryCountsScaleUpToFiveHundredItems() {
        for count in [0, 1, 3, 10, 500] {
            let items = (0..<count).map { groceryItem(id: "g\($0)", title: "Item \($0)") }
            let content = HomeGrocerySummary.make(from: items)
            XCTAssertEqual(content.neededCount, count, "count=\(count)")
            XCTAssertTrue(content.accessibilityLabel.hasPrefix("Groceries and household goods"), "count=\(count)")
        }
    }

    /// A negative `previewLimit` (a defensive-programming edge case, not
    /// something the app itself ever passes) must not trap on
    /// `uniqueNames.prefix(previewLimit)`.
    func testHomeGrocerySummaryNegativePreviewLimitDoesNotTrap() {
        let items = [groceryItem(id: "1", title: "Milk"), groceryItem(id: "2", title: "Eggs"), groceryItem(id: "3", title: "Bread")]
        for limit in [-1, -5, Int.min] {
            let content = HomeGrocerySummary.make(from: items, previewLimit: limit)
            XCTAssertEqual(content.neededCount, 3, "limit=\(limit)")
            XCTAssertNotNil(content.previewText, "limit=\(limit)")
        }
    }

    // MARK: - ReminderItem.isOverdue(at:calendar:) / isDueToday(at:calendar:)

    private func calendar(_ identifier: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: identifier)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    func testIsOverdueAndIsDueTodayAcrossTimedAndDateOnlyItemsAndManyTimeZones() {
        let zones = ["America/Chicago", "UTC", "Asia/Tokyo", "Pacific/Auckland"]
        for zoneID in zones {
            let calendar = calendar(zoneID)
            let noon = calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12))!
            let yesterday = calendar.date(byAdding: .day, value: -1, to: noon)!
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: noon)!

            let timedPastDue = ReminderItem(
                id: "t1", title: "x", notes: "", isCompleted: false, dueDate: yesterday, dueHasTime: true,
                completionDate: nil, createdAt: .distantPast, listID: "app:house", listName: "House", bucket: .house,
                hasAlarm: false, choreFrequency: nil, assignee: nil
            )
            XCTAssertTrue(timedPastDue.isOverdue(at: noon, calendar: calendar), "zone=\(zoneID)")
            XCTAssertFalse(timedPastDue.isDueToday(at: noon, calendar: calendar), "zone=\(zoneID)")

            let dueTodayDateOnly = ReminderItem(
                id: "t2", title: "x", notes: "", isCompleted: false, dueDate: noon, dueHasTime: false,
                completionDate: nil, createdAt: .distantPast, listID: "app:house", listName: "House", bucket: .house,
                hasAlarm: false, choreFrequency: nil, assignee: nil
            )
            XCTAssertFalse(dueTodayDateOnly.isOverdue(at: noon, calendar: calendar), "zone=\(zoneID)")
            XCTAssertTrue(dueTodayDateOnly.isDueToday(at: noon, calendar: calendar), "zone=\(zoneID)")

            let futureTimed = ReminderItem(
                id: "t3", title: "x", notes: "", isCompleted: false, dueDate: tomorrow, dueHasTime: true,
                completionDate: nil, createdAt: .distantPast, listID: "app:house", listName: "House", bucket: .house,
                hasAlarm: false, choreFrequency: nil, assignee: nil
            )
            XCTAssertFalse(futureTimed.isOverdue(at: noon, calendar: calendar), "zone=\(zoneID)")
            XCTAssertFalse(futureTimed.isDueToday(at: noon, calendar: calendar), "zone=\(zoneID)")

            let completedPastDue = ReminderItem(
                id: "t4", title: "x", notes: "", isCompleted: true, dueDate: yesterday, dueHasTime: true,
                completionDate: noon, createdAt: .distantPast, listID: "app:house", listName: "House", bucket: .house,
                hasAlarm: false, choreFrequency: nil, assignee: nil
            )
            XCTAssertFalse(completedPastDue.isOverdue(at: noon, calendar: calendar), "zone=\(zoneID) completed items are never overdue")

            let noDueDate = ReminderItem(
                id: "t5", title: "x", notes: "", isCompleted: false, dueDate: nil, dueHasTime: false,
                completionDate: nil, createdAt: .distantPast, listID: "app:house", listName: "House", bucket: .house,
                hasAlarm: false, choreFrequency: nil, assignee: nil
            )
            XCTAssertFalse(noDueDate.isOverdue(at: noon, calendar: calendar), "zone=\(zoneID)")
            XCTAssertFalse(noDueDate.isDueToday(at: noon, calendar: calendar), "zone=\(zoneID)")
        }
    }

    /// Crossing local midnight (23:59:59 -> 00:00:00) flips a date-only due
    /// item from "due today" to overdue, in every zone tested.
    func testIsOverdueFlipsAcrossLocalMidnightRolloverInEveryTimeZone() {
        for zoneID in ["America/Chicago", "UTC", "Asia/Tokyo", "Pacific/Auckland"] {
            let calendar = calendar(zoneID)
            let dueDay = calendar.date(from: DateComponents(year: 2026, month: 6, day: 15))!
            let justBeforeMidnight = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: dueDay)!
            let justAfterMidnight = calendar.date(byAdding: .day, value: 1, to: dueDay)!

            let item = ReminderItem(
                id: "x", title: "x", notes: "", isCompleted: false, dueDate: dueDay, dueHasTime: false,
                completionDate: nil, createdAt: .distantPast, listID: "app:house", listName: "House", bucket: .house,
                hasAlarm: false, choreFrequency: nil, assignee: nil
            )
            XCTAssertFalse(item.isOverdue(at: justBeforeMidnight, calendar: calendar), "zone=\(zoneID)")
            XCTAssertTrue(item.isOverdue(at: justAfterMidnight, calendar: calendar), "zone=\(zoneID)")
        }
    }

    func testIsOverdueAcrossBothDSTTransitionDaysInChicago() {
        let calendar = calendar("America/Chicago")
        let timeZone = calendar.timeZone
        guard let springForward = timeZone.nextDaylightSavingTimeTransition(after: calendar.date(from: DateComponents(year: 2026, month: 1, day: 1))!),
              let fallBack = timeZone.nextDaylightSavingTimeTransition(after: springForward.addingTimeInterval(86_400)) else {
            return XCTFail("expected both 2026 DST transitions to be discoverable")
        }
        for transition in [springForward, fallBack] {
            let dayStart = calendar.startOfDay(for: transition)
            let item = ReminderItem(
                id: "x", title: "x", notes: "", isCompleted: false, dueDate: dayStart, dueHasTime: false,
                completionDate: nil, createdAt: .distantPast, listID: "app:house", listName: "House", bucket: .house,
                hasAlarm: false, choreFrequency: nil, assignee: nil
            )
            XCTAssertTrue(item.isDueToday(at: transition, calendar: calendar), "due date is the transition day itself, so it must read as due today, transition=\(transition)")
            let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart)!
            XCTAssertTrue(item.isOverdue(at: nextDay.addingTimeInterval(60), calendar: calendar), "transition=\(transition)")
        }
    }

    // MARK: - ReminderStore end to end: House/Tasks CRUD

    @MainActor
    func testReminderStoreCreateCompleteRenameDeleteHouseAndTasksItems() async throws {
        let harness = makeHarness()
        let reminders = harness.reminders
        await reminders.prepare()

        var houseDraft = TodoDraft.create(bucket: .house)
        houseDraft.title = "Mow the lawn"
        let houseID = try await reminders.saveTodo(houseDraft)
        var taskDraft = TodoDraft.create(bucket: .tasks)
        taskDraft.title = "Renew passport"
        let taskID = try await reminders.saveTodo(taskDraft)
        await reminders.refresh()

        XCTAssertTrue(reminders.houseItems.contains { $0.id == houseID && $0.displayTitle == "Mow the lawn" })
        XCTAssertTrue(reminders.taskItems.contains { $0.id == taskID && $0.displayTitle == "Renew passport" })

        try await reminders.rename(reminders.houseItems.first { $0.id == houseID }!, to: "Mow the backyard")
        XCTAssertTrue(reminders.houseItems.contains { $0.id == houseID && $0.displayTitle == "Mow the backyard" })

        try await reminders.setCompleted(true, id: taskID)
        XCTAssertTrue(reminders.taskItems.first { $0.id == taskID }?.isCompleted == true)

        try await reminders.delete(id: houseID)
        XCTAssertFalse(reminders.houseItems.contains { $0.id == houseID })
    }

    // MARK: - ReminderStore end to end: custom lists

    @MainActor
    func testReminderStoreCustomListLifecycleTombstonesItemsAndStaysIsolatedFromTodos() async throws {
        let harness = makeHarness()
        let reminders = harness.reminders
        await reminders.prepare()

        let list = try await reminders.createCustomList(name: "Packing", icon: HouseholdCustomListIcon.suitcase.rawValue)
        try await reminders.addCustomListItem(title: "Passport", listID: list.id)
        try await reminders.addCustomListItem(title: "Sunscreen", listID: list.id)
        await reminders.refresh()
        XCTAssertEqual(reminders.customListItems(for: list.id).count, 2)
        XCTAssertEqual(reminders.openCustomListItemCount(listID: list.id), 2)
        XCTAssertFalse(reminders.todos.contains { reminders.customListItems(for: list.id).map(\.id).contains($0.id) })

        let packingItems = reminders.customListItems(for: list.id)
        let passportItem = try XCTUnwrap(packingItems.first(where: { $0.title == "Passport" }))
        try await reminders.renameCustomListItem(passportItem, to: "Passports")
        let renamedItems = reminders.customListItems(for: list.id)
        XCTAssertTrue(renamedItems.contains(where: { $0.id == passportItem.id && $0.title == "Passports" }))

        try await reminders.renameCustomList(id: list.id, to: "Vacation Packing", icon: HouseholdCustomListIcon.star.rawValue)
        XCTAssertTrue(reminders.customLists.contains { $0.id == list.id && $0.name == "Vacation Packing" })

        try await reminders.deleteCustomList(id: list.id)
        XCTAssertFalse(reminders.customLists.contains { $0.id == list.id })
        XCTAssertTrue(reminders.customListItems(for: list.id).isEmpty, "deleting a list must tombstone its items too")
    }

    // MARK: - ReminderStore end to end: renaming/hiding built-in lists

    @MainActor
    func testRenameAndHideBuiltInListsWithAutoReappearOnNewOpenItem() async throws {
        let harness = makeHarness()
        let reminders = harness.reminders
        await reminders.prepare()

        try await reminders.renameBuiltInList(.house, name: "Chores", icon: HouseholdCustomListIcon.house.rawValue)
        XCTAssertEqual(reminders.houseMeta.name, "Chores")

        var draft = TodoDraft.create(bucket: .house)
        draft.title = "Vacuum"
        _ = try await reminders.saveTodo(draft)
        await reminders.refresh()
        XCTAssertTrue(reminders.houseListVisible)

        try await reminders.hideBuiltInList(.house)
        XCTAssertFalse(reminders.houseListVisible, "hidden with no open items left must not be visible")
        XCTAssertTrue(reminders.houseItems.filter { !$0.isCompleted }.isEmpty)

        var reappearDraft = TodoDraft.create(bucket: .house)
        reappearDraft.title = "Take out the recycling"
        _ = try await reminders.saveTodo(reappearDraft)
        await reminders.refresh()
        XCTAssertTrue(reminders.houseListVisible, "a new open item must bring a hidden built-in list back")
    }

    // MARK: - HouseholdCustomListPlanner.reservedNames vs. the renamed Groceries list

    func testCustomListCreationRejectsEveryReservedNameIncludingTheRenamedGroceriesList() {
        for name in HouseholdCustomListPlanner.reservedNames {
            let result = HouseholdCustomListPlanner.create(name: name, icon: nil, existing: [])
            switch result {
            case .success: XCTFail("expected \"\(name)\" to be rejected as a reserved built-in list name")
            case .failure: break
            }
        }
        XCTAssertTrue(HouseholdCustomListPlanner.reservedNames.contains(ListDefaults.groceries))
    }

    // MARK: - Huge dataset

    @MainActor
    func testReminderStoreHandlesOneThousandItemsInOneBatch() async throws {
        let harness = makeHarness()
        let reminders = harness.reminders
        await reminders.prepare()

        var additions: [GroceryAddition] = []
        for index in 0..<1000 {
            additions.append(GroceryAddition(title: "Grocery item \(index)", notes: ""))
        }
        let result = try await reminders.addGroceries(additions)
        XCTAssertEqual(result.added, 1000)
        await reminders.refresh()
        XCTAssertEqual(reminders.incompleteGroceryCount, 1000)
        XCTAssertEqual(reminders.groceryItems.count, 1000)
    }

    // MARK: - Grocery add paths

    @MainActor
    func testRecipeBatchAddSavesEveryItemAndShowsThemAfterReload() async throws {
        let harness = makeHarness()
        let reminders = harness.reminders
        await reminders.prepare()
        let additions = [
            GroceryAddition(title: "2 Tbsp olive oil", notes: "For: Baked Ziti"),
            GroceryAddition(title: "1 lb ziti", notes: "For: Baked Ziti"),
            GroceryAddition(title: "15 oz ricotta", notes: "For: Baked Ziti")
        ]
        let result = try await reminders.addGroceries(additions)
        XCTAssertEqual(result.added, 3)
        XCTAssertEqual(result.addedIDs.count, 3)
        let wanted: Set<String> = ["2 Tbsp olive oil", "1 lb ziti", "15 oz ricotta"]
        let shown = Set(reminders.groceryItems.filter { !$0.isCompleted }.map(\.title))
        XCTAssertTrue(shown.isSuperset(of: wanted))
        await reminders.refresh()
        let reloaded = Set(reminders.groceryItems.filter { !$0.isCompleted }.map(\.title))
        XCTAssertTrue(reloaded.isSuperset(of: wanted))
        // A second store reading the same on-disk cache sees the batch too.
        let stored = Set(HouseholdListStore(familySync: harness.familySync).freshItems.filter { $0.bucket == .groceries }.map(\.title))
        XCTAssertTrue(stored.isSuperset(of: wanted))
    }

    @MainActor
    func testRecipeBatchAddRightAfterTypingAnItemKeepsBothAndSkipsDuplicates() async throws {
        let harness = makeHarness()
        let reminders = harness.reminders
        await reminders.prepare()
        try await reminders.addGrocery(title: "Milk")
        let result = try await reminders.addGroceries([
            GroceryAddition(title: "2 cups milk", notes: ""),
            GroceryAddition(title: "Eggs", notes: "")
        ])
        XCTAssertEqual(result.added, 1)
        XCTAssertEqual(result.skipped, 1)
        await reminders.refresh()
        let shown = reminders.groceryItems.filter { !$0.isCompleted }.map(\.title)
        XCTAssertTrue(shown.contains("Milk"))
        XCTAssertTrue(shown.contains("Eggs"))
        XCTAssertEqual(shown.filter { PantryName.matchKey($0) == "milk" }.count, 1)
    }

    @MainActor
    func testBatchAddedGroceryStaysDeletedAfterTheUserDeletesIt() async throws {
        let harness = makeHarness()
        let reminders = harness.reminders
        await reminders.prepare()
        let result = try await reminders.addGroceries([
            GroceryAddition(title: "Ricotta", notes: "For: Baked Ziti")
        ])
        XCTAssertEqual(result.added, 1)
        guard let id = result.addedIDs.first else {
            return XCTFail("expected an added id")
        }
        try await reminders.delete(id: id)
        await reminders.refresh()
        XCTAssertFalse(reminders.groceryItems.contains { $0.id == id })
        let stored = HouseholdListStore(familySync: harness.familySync).freshItems
        XCTAssertFalse(stored.contains { $0.id == id })
    }

    func testStaleOlderServerSnapshotDoesNotReplaceANewerGrocery() throws {
        let item = HouseholdListRecord(bucket: .groceries, title: "1 lb ziti", notes: "For: Baked Ziti")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let payload = String(data: try encoder.encode(item), encoding: .utf8)!
        var stale = item
        stale.title = "old ziti"
        let stalePayload = String(data: try encoder.encode(stale), encoding: .utf8)!
        let local = FamilyExtraRecord(key: "houselist:\(item.id)", payload: payload, updatedAt: Date(timeIntervalSince1970: 200))
        let remote = FamilyExtraRecord(key: local.key, payload: stalePayload, updatedAt: Date(timeIntervalSince1970: 100))
        let resolved = FamilyRecordMerge.resolve(local: local, remote: remote, basePayload: nil)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let kept = try decoder.decode(HouseholdListRecord.self, from: Data(resolved.payload.utf8))
        XCTAssertEqual(kept.title, "1 lb ziti")
    }

    @MainActor
    func testTypedGroceryAddIsSavedToStorage() async throws {
        let harness = makeHarness()
        let reminders = harness.reminders
        await reminders.prepare()
        try await reminders.addGrocery(title: "Bananas")
        await reminders.refresh()
        XCTAssertTrue(reminders.groceryItems.contains { $0.title == "Bananas" && !$0.isCompleted })
        let stored = HouseholdListStore(familySync: harness.familySync).freshItems
        XCTAssertTrue(stored.contains { $0.bucket == .groceries && $0.title == "Bananas" })
    }
}
