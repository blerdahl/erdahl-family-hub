#if DEBUG
import Foundation
import SwiftUI

/// Scenario names accepted by `-SeedScenario`, matched exactly
/// (case-sensitive) against the launch argument's value.
enum DemoScenario: String {
    case oneBaby
    case newbornAndToddler
    case twins
    case fourKids
    case emptyFamily
    /// Marketing screenshots: Sam & Alex, baby Wren, toddler Theo.
    case appStore
}

/// Everything `DemoSeed` hands to `AppGraph`'s stores for one scenario.
/// Kept as a plain value so `DemoSeedBuilder.build` is a pure function a
/// unit test can call without any store or CloudKit/EventKit dependency.
struct DemoSeedBundle {
    var profile: FamilyProfile
    var selectedKidID: String?
    var lists: [ReminderListInfo]
    var groceryItems: [ReminderItem]
    var houseItems: [ReminderItem]
    var taskItems: [ReminderItem]
    var milestoneItems: [ReminderItem]
    var events: [CalendarEventItem]
    var nativeLogEntries: [NativeLogEntry]
    var growthEntries: [GrowthEntry]
    var memoryEntries: [MemoryEntry]
    var solidFoodEntries: [SolidFoodEntry]
    var pantryItems: [ReminderItem] = []
    var formulaSupplyStates: [String: FormulaSupplyState] = [:]
    var diaperSupplyStates: [String: DiaperSupplyState] = [:]
    var mealPlanWeeks: [String: MealPlanWeek] = [:]
}

/// Builds the in-memory demo data for each `DemoScenario`, relative to a
/// given "now" so screenshots always look current (today's feeds, a nap in
/// progress, an appointment later this week). Pure and side-effect free —
/// `DemoSeed.applyIfNeeded(to:)` is the only caller that touches any store.
enum DemoSeedBuilder {
    static func build(scenario: DemoScenario, now: Date = Date()) -> DemoSeedBundle {
        switch scenario {
        case .oneBaby: oneBaby(now: now)
        case .newbornAndToddler: newbornAndToddler(now: now)
        case .twins: twins(now: now)
        case .fourKids: fourKids(now: now)
        case .emptyFamily: emptyFamily(now: now)
        case .appStore: appStore(now: now)
        }
    }

    // MARK: - Scenarios

    private static func oneBaby(now: Date) -> DemoSeedBundle {
        let baby = kid(name: "Maren", birthday: daysAgo(18, from: now), sex: .female)
        let profile = familyProfile(kids: [baby])
        let lists = demoLists()

        var log: [NativeLogEntry] = []
        log.append(.sleep(kidID: baby.id, start: hoursAgo(1, from: now), end: nil))
        log.append(.sleep(kidID: baby.id, start: hoursAgo(5, from: now), end: hoursAgo(3, from: now)))
        log.append(.feed(kidID: baby.id, start: hoursAgo(3.5, from: now), fields: bottleFields(amount: 3)))
        log.append(.feed(kidID: baby.id, start: hoursAgo(6, from: now), fields: breastFields(leftSeconds: 420, rightSeconds: 360)))
        log.append(.feed(kidID: baby.id, start: hoursAgo(9, from: now), fields: bottleFields(amount: 2.5)))
        log.append(.diaper(kidID: baby.id, start: hoursAgo(2, from: now), kind: .pee))
        log.append(.diaper(kidID: baby.id, start: hoursAgo(5.2, from: now), kind: .poo))
        log.append(.diaper(kidID: baby.id, start: hoursAgo(9.5, from: now), kind: .both))

        let growth = [
            growthEntry(kidID: baby.id, date: baby.birthday ?? now, weightOunces: 112, lengthInches: 19.5),
            growthEntry(kidID: baby.id, date: daysAgo(3, from: now), weightOunces: 122, lengthInches: 20.25)
        ]

        let milestones = [
            milestoneItem(kind: .first, date: daysAgo(2, from: now), value: "First smile", kidID: baby.id, listID: lists[4].id, listName: lists[4].title),
            milestoneItem(kind: .doctor, date: daysAgo(3, from: now), value: "2-week checkup", kidID: baby.id, listID: lists[4].id, listName: lists[4].title)
        ]

        let groceries = [
            grocery("Diapers", checked: false, createdAt: daysAgo(1, from: now)),
            grocery("Formula", checked: false, createdAt: daysAgo(1, from: now)),
            grocery("Bananas", checked: true, createdAt: daysAgo(2, from: now))
        ]

        let todos = [
            todo("Pack diaper bag for pediatrician", due: daysAgo(1, from: now), createdAt: daysAgo(3, from: now)),
            todo("Call pediatrician's office", due: startOfToday(now), createdAt: daysAgo(1, from: now))
        ]

        let events = [
            calendarEvent(title: "\(baby.name) · Pediatrician checkup", start: daysFromNow(2, from: now, hour: 10), end: daysFromNow(2, from: now, hour: 10, minute: 30), calendarTitle: "Family")
        ]

        return DemoSeedBundle(
            profile: profile,
            selectedKidID: baby.id,
            lists: lists,
            groceryItems: groceries,
            houseItems: todos,
            taskItems: [],
            milestoneItems: milestones,
            events: events,
            nativeLogEntries: log,
            growthEntries: growth,
            memoryEntries: [],
            solidFoodEntries: []
        )
    }

    private static func newbornAndToddler(now: Date) -> DemoSeedBundle {
        let newborn = kid(name: "Nora", birthday: daysAgo(20, from: now), sex: .female)
        let toddler = kid(name: "Theo", birthday: daysAgo(730, from: now), sex: .male)
        let profile = familyProfile(kids: [newborn, toddler])
        let lists = demoLists()

        var log: [NativeLogEntry] = []
        // Newborn: bottles + naps.
        log.append(.sleep(kidID: newborn.id, start: hoursAgo(0.5, from: now), end: nil))
        log.append(.sleep(kidID: newborn.id, start: hoursAgo(6, from: now), end: hoursAgo(4.5, from: now)))
        log.append(.feed(kidID: newborn.id, start: hoursAgo(4, from: now), fields: bottleFields(amount: 3.5)))
        log.append(.feed(kidID: newborn.id, start: hoursAgo(7.5, from: now), fields: bottleFields(amount: 3)))
        log.append(.diaper(kidID: newborn.id, start: hoursAgo(3, from: now), kind: .pee))
        log.append(.diaper(kidID: newborn.id, start: hoursAgo(7, from: now), kind: .both))
        // Toddler: solids/meals, lighter diaper log, one nap.
        log.append(.feed(kidID: toddler.id, start: hoursAgo(2, from: now), fields: solidsFields()))
        log.append(.diaper(kidID: toddler.id, start: hoursAgo(5, from: now), kind: .poo))
        log.append(.sleep(kidID: toddler.id, start: hoursAgo(4, from: now), end: hoursAgo(2.5, from: now)))

        let growth = [
            growthEntry(kidID: newborn.id, date: daysAgo(2, from: now), weightOunces: 118, lengthInches: 20),
            growthEntry(kidID: toddler.id, date: daysAgo(10, from: now), weightOunces: 460, lengthInches: 34)
        ]

        let milestones = [
            milestoneItem(kind: .first, date: daysAgo(5, from: now), value: "Took first steps", kidID: toddler.id, listID: lists[4].id, listName: lists[4].title),
            milestoneItem(kind: .doctor, date: daysAgo(2, from: now), value: "2-week checkup", kidID: newborn.id, listID: lists[4].id, listName: lists[4].title)
        ]

        let memories = [
            memoryEntry(kidID: toddler.id, title: "First steps across the kitchen", date: daysAgo(5, from: now), note: "Theo made it from the couch to the fridge"),
            memoryEntry(kidID: newborn.id, title: "First bath at home", date: daysAgo(12, from: now), note: "Nora loved the warm water")
        ]

        let solids = [
            solidFood(kidID: toddler.id, name: "Avocado", date: daysAgo(40, from: now), reaction: .loved),
            solidFood(kidID: toddler.id, name: "Peas", date: daysAgo(30, from: now), reaction: .disliked),
            solidFood(kidID: toddler.id, name: "Oatmeal", date: daysAgo(55, from: now), reaction: .ok)
        ]

        let groceries = [
            grocery("Newborn diapers", checked: false, createdAt: daysAgo(1, from: now)),
            grocery("Toddler snacks", checked: false, createdAt: daysAgo(1, from: now)),
            grocery("Whole milk", checked: true, createdAt: daysAgo(2, from: now)),
            grocery("Wipes", checked: false, createdAt: daysAgo(1, from: now))
        ]

        let todos = [
            todo("Schedule Nora's 1-month checkup", due: daysAgo(1, from: now), createdAt: daysAgo(4, from: now)),
            todo("Buy Theo new shoes", due: daysFromNow(2, from: now), createdAt: daysAgo(1, from: now))
        ]

        let events = [
            calendarEvent(title: "Family walk", start: daysFromNow(1, from: now, hour: 17), end: daysFromNow(1, from: now, hour: 18), calendarTitle: "Family"),
            calendarEvent(title: "\(newborn.name) · Pediatrician checkup", start: daysFromNow(3, from: now, hour: 9), end: daysFromNow(3, from: now, hour: 9, minute: 30), calendarTitle: "Family")
        ]

        return DemoSeedBundle(
            profile: profile,
            selectedKidID: newborn.id,
            lists: lists,
            groceryItems: groceries,
            houseItems: todos,
            taskItems: [],
            milestoneItems: milestones,
            events: events,
            nativeLogEntries: log,
            growthEntries: growth,
            memoryEntries: memories,
            solidFoodEntries: solids
        )
    }

    private static func twins(now: Date) -> DemoSeedBundle {
        let birthday = daysAgo(90, from: now)
        let liam = kid(name: "Liam", birthday: birthday, sex: .male)
        let leo = kid(name: "Leo", birthday: birthday, sex: .male)
        let profile = familyProfile(kids: [liam, leo])
        let lists = demoLists()

        var log: [NativeLogEntry] = []
        // Liam
        log.append(.sleep(kidID: liam.id, start: hoursAgo(2, from: now), end: hoursAgo(1, from: now)))
        log.append(.feed(kidID: liam.id, start: hoursAgo(1, from: now), fields: bottleFields(amount: 4)))
        log.append(.feed(kidID: liam.id, start: hoursAgo(4, from: now), fields: bottleFields(amount: 3.5)))
        log.append(.diaper(kidID: liam.id, start: hoursAgo(0.5, from: now), kind: .pee))
        // Leo — distinct times/amounts so the switcher visibly changes data.
        log.append(.sleep(kidID: leo.id, start: hoursAgo(0.75, from: now), end: nil))
        log.append(.feed(kidID: leo.id, start: hoursAgo(2.5, from: now), fields: bottleFields(amount: 3)))
        log.append(.feed(kidID: leo.id, start: hoursAgo(5.5, from: now), fields: bottleFields(amount: 4.5)))
        log.append(.diaper(kidID: leo.id, start: hoursAgo(3, from: now), kind: .both))

        let growth = [
            growthEntry(kidID: liam.id, date: daysAgo(5, from: now), weightOunces: 260, lengthInches: 24),
            growthEntry(kidID: leo.id, date: daysAgo(5, from: now), weightOunces: 245, lengthInches: 23.5)
        ]

        let milestones = [
            milestoneItem(kind: .first, date: daysAgo(4, from: now), value: "First giggle", kidID: liam.id, listID: lists[4].id, listName: lists[4].title),
            milestoneItem(kind: .first, date: daysAgo(6, from: now), value: "Rolled over", kidID: leo.id, listID: lists[4].id, listName: lists[4].title)
        ]

        let groceries = [
            grocery("Diapers (x2)", checked: false, createdAt: daysAgo(1, from: now)),
            grocery("Formula (x2)", checked: false, createdAt: daysAgo(1, from: now)),
            grocery("Burp cloths", checked: true, createdAt: daysAgo(3, from: now))
        ]

        let todos = [
            todo("Order second crib mattress", due: daysAgo(1, from: now), createdAt: daysAgo(5, from: now)),
            todo("Twins checkup paperwork", due: startOfToday(now), createdAt: daysAgo(2, from: now))
        ]

        let events = [
            calendarEvent(title: "Liam & Leo · Twins checkup", start: daysFromNow(2, from: now, hour: 11), end: daysFromNow(2, from: now, hour: 12), calendarTitle: "Family")
        ]

        return DemoSeedBundle(
            profile: profile,
            selectedKidID: liam.id,
            lists: lists,
            groceryItems: groceries,
            houseItems: todos,
            taskItems: [],
            milestoneItems: milestones,
            events: events,
            nativeLogEntries: log,
            growthEntries: growth,
            memoryEntries: [],
            solidFoodEntries: []
        )
    }

    private static func fourKids(now: Date) -> DemoSeedBundle {
        let maximiliana = kid(name: "Maximiliana Alexandra", birthday: daysAgo(1460, from: now), sex: .female)
        let nova = kid(name: "🌟 Nova", birthday: daysAgo(540, from: now), sex: .female)
        let aj = kid(name: "AJ", birthday: daysAgo(30, from: now), sex: .male)
        let sam = kid(name: "Sam", birthday: daysAgo(900, from: now), sex: .male)
        let kids = [maximiliana, nova, aj, sam]
        let profile = familyProfile(kids: kids)
        let lists = demoLists()

        var log: [NativeLogEntry] = []
        // AJ: newborn, full feed/sleep/diaper log.
        log.append(.sleep(kidID: aj.id, start: hoursAgo(1, from: now), end: nil))
        log.append(.feed(kidID: aj.id, start: hoursAgo(3, from: now), fields: bottleFields(amount: 3)))
        log.append(.feed(kidID: aj.id, start: hoursAgo(6, from: now), fields: breastFields(leftSeconds: 300, rightSeconds: 300)))
        log.append(.diaper(kidID: aj.id, start: hoursAgo(2, from: now), kind: .pee))
        log.append(.diaper(kidID: aj.id, start: hoursAgo(6.5, from: now), kind: .poo))
        // Nova: toddler, solids + diaper + nap.
        log.append(.feed(kidID: nova.id, start: hoursAgo(2.5, from: now), fields: solidsFields()))
        log.append(.diaper(kidID: nova.id, start: hoursAgo(4, from: now), kind: .both))
        log.append(.sleep(kidID: nova.id, start: hoursAgo(5, from: now), end: hoursAgo(3.5, from: now)))
        // Sam: toddler, solids + diaper + a nap.
        log.append(.feed(kidID: sam.id, start: hoursAgo(3, from: now), fields: solidsFields()))
        log.append(.diaper(kidID: sam.id, start: hoursAgo(5.5, from: now), kind: .poo))
        log.append(.sleep(kidID: sam.id, start: hoursAgo(4, from: now), end: hoursAgo(2, from: now)))
        // Maximiliana: preschooler — breakfast, lunch, and last night's
        // sleep, not just the one dry diaper she had before. Without a feed
        // or sleep entry, her own Kids page (and Home, if she's the
        // selected kid) read "No feed logged yet"/"No sleep logged yet"
        // even though she's a real kid with a real day (TestFlight
        // screenshot run 6af66827bcee0892d66ca335).
        log.append(.feed(kidID: maximiliana.id, start: hoursAgo(5, from: now), fields: solidsFields()))
        log.append(.feed(kidID: maximiliana.id, start: hoursAgo(1, from: now), fields: solidsFields()))
        log.append(.sleep(kidID: maximiliana.id, start: hoursAgo(14, from: now), end: hoursAgo(7, from: now)))
        log.append(.diaper(kidID: maximiliana.id, start: hoursAgo(8, from: now), kind: .dry))

        let growth = [
            growthEntry(kidID: aj.id, date: daysAgo(2, from: now), weightOunces: 128, lengthInches: 21),
            growthEntry(kidID: nova.id, date: daysAgo(10, from: now), weightOunces: 330, lengthInches: 31),
            growthEntry(kidID: sam.id, date: daysAgo(14, from: now), weightOunces: 520, lengthInches: 37),
            growthEntry(kidID: maximiliana.id, date: daysAgo(20, from: now), weightOunces: 680, lengthInches: 41)
        ]

        let milestones = [
            milestoneItem(kind: .doctor, date: daysAgo(2, from: now), value: "1-month checkup", kidID: aj.id, listID: lists[4].id, listName: lists[4].title),
            milestoneItem(kind: .first, date: daysAgo(30, from: now), value: "First words", kidID: nova.id, listID: lists[4].id, listName: lists[4].title),
            milestoneItem(kind: .first, date: daysAgo(400, from: now), value: "Potty trained", kidID: sam.id, listID: lists[4].id, listName: lists[4].title),
            milestoneItem(kind: .first, date: daysAgo(60, from: now), value: "Lost first tooth", kidID: maximiliana.id, listID: lists[4].id, listName: lists[4].title)
        ]

        let memories = [
            memoryEntry(kidID: maximiliana.id, title: "First day of preschool", date: daysAgo(90, from: now), note: "Maximiliana wore her favorite dress"),
            memoryEntry(kidID: sam.id, title: "Built a tower of blocks", date: daysAgo(15, from: now), note: "Tallest one yet")
        ]

        let solids = [
            solidFood(kidID: nova.id, name: "Sweet potato", date: daysAgo(200, from: now), reaction: .loved),
            solidFood(kidID: sam.id, name: "Broccoli", date: daysAgo(500, from: now), reaction: .disliked)
        ]

        let groceries = [
            grocery("Newborn diapers", checked: false, createdAt: daysAgo(1, from: now)),
            grocery("Toddler snacks", checked: false, createdAt: daysAgo(1, from: now)),
            grocery("Preschool lunch supplies", checked: true, createdAt: daysAgo(2, from: now)),
            grocery("Wipes", checked: false, createdAt: daysAgo(1, from: now)),
            grocery("Formula", checked: false, createdAt: daysAgo(1, from: now))
        ]

        let todos = [
            todo("AJ's 1-month checkup paperwork", due: daysAgo(1, from: now), createdAt: daysAgo(3, from: now)),
            todo("Sign Maximiliana's permission slip", due: startOfToday(now), createdAt: daysAgo(1, from: now)),
            todo("Pack Sam's swim bag", due: daysFromNow(2, from: now), createdAt: daysAgo(1, from: now))
        ]

        let events = [
            calendarEvent(title: "AJ · Pediatrician checkup", start: daysFromNow(1, from: now, hour: 9), end: daysFromNow(1, from: now, hour: 9, minute: 30), calendarTitle: "Family"),
            calendarEvent(title: "Maximiliana · Preschool pickup", start: daysFromNow(1, from: now, hour: 15), end: daysFromNow(1, from: now, hour: 15, minute: 30), calendarTitle: "Family"),
            calendarEvent(title: "Family game night", start: daysFromNow(3, from: now, hour: 18), end: daysFromNow(3, from: now, hour: 19, minute: 30), calendarTitle: "Family")
        ]

        return DemoSeedBundle(
            profile: profile,
            // AJ (the newborn) so the first Home screenshot shows a full
            // feed/sleep/diaper care log rather than Maximiliana's lighter
            // preschooler one — Maximiliana's own Kids page still shows her
            // own meals/sleep (above) once she's selected there.
            selectedKidID: aj.id,
            lists: lists,
            groceryItems: groceries,
            houseItems: todos,
            taskItems: [],
            milestoneItems: milestones,
            events: events,
            nativeLogEntries: log,
            growthEntries: growth,
            memoryEntries: memories,
            solidFoodEntries: solids
        )
    }

    private static func emptyFamily(now: Date) -> DemoSeedBundle {
        let profile = familyProfile(kids: [])
        let lists = demoLists()

        let groceries = [
            grocery("Coffee", checked: false, createdAt: daysAgo(1, from: now)),
            grocery("Eggs", checked: false, createdAt: daysAgo(1, from: now)),
            grocery("Bread", checked: true, createdAt: daysAgo(2, from: now))
        ]

        let todos = [
            todo("Submit insurance paperwork", due: daysFromNow(2, from: now), createdAt: daysAgo(1, from: now))
        ]

        return DemoSeedBundle(
            profile: profile,
            selectedKidID: nil,
            lists: lists,
            groceryItems: groceries,
            houseItems: todos,
            taskItems: [],
            milestoneItems: [],
            events: [],
            nativeLogEntries: [],
            growthEntries: [],
            memoryEntries: [],
            solidFoodEntries: []
        )
    }


    /// Fictional Parker family used for App Store screenshots. Names are
    /// Sam, Alex, Wren, and Theo — never real family names.
    private static func appStore(now: Date) -> DemoSeedBundle {
        let samID = "demo-adult-sam"
        let alexID = "demo-adult-alex"
        let sam = FamilyAdultProfile(id: samID, name: "Sam", color: .teal)
        let alex = FamilyAdultProfile(id: alexID, name: "Alex", color: .blue)
        let wren = kid(name: "Wren", birthday: daysAgo(56, from: now), sex: .female)
        let theo = kid(name: "Theo", birthday: daysAgo(730, from: now), sex: .male)
        let adults = [sam, alex]
        let profile = FamilyProfile(familyName: "Parker", adults: adults, kids: [wren, theo])
        let lists = demoLists()
        let samPerson = HouseholdPerson(adultID: samID)
        let alexPerson = HouseholdPerson(adultID: alexID)

        var log: [NativeLogEntry] = []
        // Wren: today's feeds, nap, and diapers so Home, Kids, and Handoff
        // read as right now, plus 6 prior days so predictions, streaks,
        // and formula/diaper supply day-estimates all compute cleanly.
        log.append(.feed(kidID: wren.id, start: hoursAgo(1.1, from: now), fields: bottleFields(amount: 3.5)))
        log.append(.feed(kidID: wren.id, start: hoursAgo(4.2, from: now), fields: breastFields(leftSeconds: 480, rightSeconds: 360)))
        log.append(.feed(kidID: wren.id, start: hoursAgo(7.2, from: now), fields: bottleFields(amount: 3.5)))
        log.append(.sleep(kidID: wren.id, start: hoursAgo(3.8, from: now), end: hoursAgo(2.4, from: now)))
        log.append(.diaper(kidID: wren.id, start: hoursAgo(0.7, from: now), kind: .pee))
        log.append(.diaper(kidID: wren.id, start: hoursAgo(4.0, from: now), kind: .both))
        log.append(.diaper(kidID: wren.id, start: hoursAgo(7.0, from: now), kind: .pee))

        for dayOffset in 1...6 {
            let baseHours = Double(dayOffset) * 24.0
            log.append(.feed(kidID: wren.id, start: hoursAgo(baseHours + 2.0, from: now), fields: bottleFields(amount: 4.0)))
            log.append(.feed(kidID: wren.id, start: hoursAgo(baseHours + 5.2, from: now), fields: breastFields(leftSeconds: 420, rightSeconds: 420)))
            log.append(.feed(kidID: wren.id, start: hoursAgo(baseHours + 8.5, from: now), fields: bottleFields(amount: 3.5)))
            log.append(.feed(kidID: wren.id, start: hoursAgo(baseHours + 12.0, from: now), fields: bottleFields(amount: 3.5)))
            log.append(.feed(kidID: wren.id, start: hoursAgo(baseHours + 15.5, from: now), fields: bottleFields(amount: 4.0)))
            log.append(.sleep(kidID: wren.id, start: hoursAgo(baseHours + 3.5, from: now), end: hoursAgo(baseHours + 2.1, from: now)))
            log.append(.sleep(kidID: wren.id, start: hoursAgo(baseHours + 10.0, from: now), end: hoursAgo(baseHours + 8.6, from: now)))
            log.append(.diaper(kidID: wren.id, start: hoursAgo(baseHours + 1.5, from: now), kind: .pee))
            log.append(.diaper(kidID: wren.id, start: hoursAgo(baseHours + 5.0, from: now), kind: .poo))
            log.append(.diaper(kidID: wren.id, start: hoursAgo(baseHours + 9.0, from: now), kind: .pee))
            log.append(.diaper(kidID: wren.id, start: hoursAgo(baseHours + 13.0, from: now), kind: .both))
        }

        // Theo: daily meals, naps, and diapers so switching kids looks full.
        log.append(.feed(kidID: theo.id, start: hoursAgo(3.0, from: now), fields: solidsFields()))
        log.append(.sleep(kidID: theo.id, start: hoursAgo(5.5, from: now), end: hoursAgo(4.0, from: now)))
        log.append(.diaper(kidID: theo.id, start: hoursAgo(2.5, from: now), kind: .poo))
        for dayOffset in 1...4 {
            let baseHours = Double(dayOffset) * 24.0
            log.append(.feed(kidID: theo.id, start: hoursAgo(baseHours + 4.0, from: now), fields: solidsFields()))
            log.append(.sleep(kidID: theo.id, start: hoursAgo(baseHours + 6.5, from: now), end: hoursAgo(baseHours + 5.0, from: now)))
            log.append(.diaper(kidID: theo.id, start: hoursAgo(baseHours + 3.5, from: now), kind: .pee))
        }

        let groceries = [
            grocery("Bananas", checked: false, createdAt: daysAgo(1, from: now), assignee: alexPerson, adults: adults),
            grocery("Avocados", checked: false, createdAt: daysAgo(1, from: now)),
            grocery("Chicken thighs", checked: false, createdAt: daysAgo(1, from: now), assignee: samPerson, adults: adults),
            grocery("Milk", checked: false, createdAt: daysAgo(1, from: now), assignee: samPerson, adults: adults),
            grocery("Greek yogurt", checked: false, createdAt: daysAgo(1, from: now), assignee: alexPerson, adults: adults),
            grocery("Sourdough", checked: false, createdAt: daysAgo(1, from: now)),
            grocery("Oatmeal", checked: false, createdAt: daysAgo(1, from: now)),
            grocery("Olive oil", checked: false, createdAt: daysAgo(2, from: now), assignee: samPerson, adults: adults),
            grocery("Coffee", checked: false, createdAt: daysAgo(2, from: now), assignee: alexPerson, adults: adults),
            grocery("Paper towels", checked: false, createdAt: daysAgo(2, from: now)),
            grocery("Diapers", checked: false, createdAt: daysAgo(1, from: now), assignee: alexPerson, adults: adults),
            grocery("Spinach", checked: true, createdAt: daysAgo(2, from: now))
        ]

        // Overlap Milk, Coffee, Oatmeal, and Olive oil so the grocery list
        // shows "In pantry" badges, with stocked staples on Pantry too.
        let pantry = [
            pantryItem("Milk", createdAt: daysAgo(3, from: now)),
            pantryItem("Coffee", createdAt: daysAgo(8, from: now)),
            pantryItem("Oatmeal", createdAt: daysAgo(5, from: now)),
            pantryItem("Olive oil", createdAt: daysAgo(12, from: now)),
            pantryItem("Pasta", createdAt: daysAgo(10, from: now)),
            pantryItem("Rice", createdAt: daysAgo(9, from: now)),
            pantryItem("Canned tomatoes", createdAt: daysAgo(14, from: now)),
            pantryItem("Peanut butter", createdAt: daysAgo(6, from: now)),
            pantryItem("Chicken broth", createdAt: daysAgo(11, from: now)),
            pantryItem("Honey", createdAt: daysAgo(15, from: now))
        ]

        let todos = [
            todo("Buy a birthday card", due: startOfToday(now), createdAt: daysAgo(2, from: now), assignee: samPerson, adults: adults),
            todo("Text the sitter", due: startOfToday(now), createdAt: daysAgo(1, from: now), assignee: alexPerson, adults: adults),
            todo("Order stroller rain cover", due: startOfToday(now), createdAt: daysAgo(3, from: now), isCompleted: true, completionDate: hoursAgo(2, from: now), assignee: samPerson, adults: adults),
            todo("Pack Theo's swim bag", due: daysFromNow(2, from: now), createdAt: daysAgo(1, from: now), assignee: alexPerson, adults: adults),
            todo("Schedule 2-month checkup", due: daysFromNow(3, from: now), createdAt: daysAgo(2, from: now), assignee: samPerson, adults: adults)
        ]

        let events = [
            calendarEvent(title: "Farmers market", start: daysFromNow(0, from: now, hour: 9), end: daysFromNow(0, from: now, hour: 10), calendarTitle: "Family"),
            calendarEvent(title: "Family brunch", start: daysFromNow(0, from: now, hour: 11), end: daysFromNow(0, from: now, hour: 12, minute: 30), calendarTitle: "Family"),
            calendarEvent(title: "Theo · Park playdate", start: daysFromNow(0, from: now, hour: 14, minute: 30), end: daysFromNow(0, from: now, hour: 15, minute: 30), calendarTitle: "Family"),
            calendarEvent(title: "Dinner prep", start: daysFromNow(0, from: now, hour: 17, minute: 30), end: daysFromNow(0, from: now, hour: 18, minute: 15), calendarTitle: "Family"),
            calendarEvent(title: "Wren · Pediatrician", start: daysFromNow(1, from: now, hour: 10), end: daysFromNow(1, from: now, hour: 10, minute: 30), calendarTitle: "Family"),
            calendarEvent(title: "Grocery pickup", start: daysFromNow(1, from: now, hour: 16, minute: 30), end: daysFromNow(1, from: now, hour: 17), calendarTitle: "Family"),
            calendarEvent(title: "Theo · Swim class", start: daysFromNow(2, from: now, hour: 9, minute: 30), end: daysFromNow(2, from: now, hour: 10, minute: 15), calendarTitle: "Family"),
            calendarEvent(title: "Family dinner", start: daysFromNow(3, from: now, hour: 18), end: daysFromNow(3, from: now, hour: 19, minute: 30), calendarTitle: "Family"),
            calendarEvent(title: "Date night · Sitter arrives", start: daysFromNow(4, from: now, hour: 18), end: daysFromNow(4, from: now, hour: 21), calendarTitle: "Family"),
            calendarEvent(title: "Library story time", start: daysFromNow(5, from: now, hour: 11), end: daysFromNow(5, from: now, hour: 11, minute: 45), calendarTitle: "Family"),
            calendarEvent(title: "Soccer in the park", start: daysFromNow(6, from: now, hour: 10), end: daysFromNow(6, from: now, hour: 11), calendarTitle: "Family")
        ]

        let growth = [
            growthEntry(kidID: wren.id, date: wren.birthday ?? now, weightOunces: 114, lengthInches: 19.75),
            growthEntry(kidID: wren.id, date: daysAgo(28, from: now), weightOunces: 128, lengthInches: 20.75),
            growthEntry(kidID: wren.id, date: daysAgo(7, from: now), weightOunces: 140, lengthInches: 21.5),
            growthEntry(kidID: theo.id, date: daysAgo(180, from: now), weightOunces: 410, lengthInches: 32.5),
            growthEntry(kidID: theo.id, date: daysAgo(14, from: now), weightOunces: 458, lengthInches: 34.0)
        ]

        let memories = [
            memoryEntry(kidID: wren.id, title: "First real grin after morning bottle", date: daysAgo(12, from: now), note: "Smiled right at Sam after burping"),
            memoryEntry(kidID: wren.id, title: "First stroller walk around the lake", date: daysAgo(26, from: now), note: "Slept the whole loop under the trees"),
            memoryEntry(kidID: theo.id, title: "First time down the big slide", date: daysAgo(4, from: now), note: "Theo went down twice and asked to go again")
        ]

        let solids = [
            solidFood(kidID: theo.id, name: "Avocado", date: daysAgo(40, from: now), reaction: .loved),
            solidFood(kidID: theo.id, name: "Sweet potato", date: daysAgo(35, from: now), reaction: .loved),
            solidFood(kidID: theo.id, name: "Oatmeal", date: daysAgo(55, from: now), reaction: .ok),
            solidFood(kidID: theo.id, name: "Blueberries", date: daysAgo(20, from: now), reaction: .loved)
        ]

        let formulaSupplyStates: [String: FormulaSupplyState] = [
            wren.id: FormulaSupplyState(
                onHandOz: 112,
                containerYieldOz: 140,
                updatedAt: hoursAgo(2, from: now),
                lowStockReminderAdded: false
            )
        ]

        let diaperSupplyStates: [String: DiaperSupplyState] = [
            wren.id: DiaperSupplyState(
                diaperPacks: 2,
                diapersPerPack: 32,
                wipePacks: 3,
                wipesPerPack: 64,
                wipesPerChange: 2,
                updatedAt: hoursAgo(2, from: now),
                diaperLowStockReminderAdded: false,
                wipeLowStockReminderAdded: false
            )
        ]

        let weekStart = WeekCalendar.startOfWeek(containing: now)
        let weekKey = MealPlanWeekKey.key(for: weekStart)
        let dinnerNames = [
            "Sheet-pan lemon chicken",
            "Pasta & roasted veggies",
            "Turkey taco bowls",
            "Salmon & rice",
            "Homemade pizza night",
            "Slow-cooker chili",
            "Sunday roast"
        ]
        let mealDays = WeekCalendar.days(containing: now).enumerated().map { idx, day in
            let title = dinnerNames[idx % dinnerNames.count]
            return MealPlanDay(date: day, dinner: PlannedDinner(title: title, ingredients: []))
        }
        let mealPlanWeeks = [weekKey: MealPlanWeek(weekStart: weekStart, days: mealDays)]

        let taskTodos = [
            todo("Pick up dry cleaning", due: startOfToday(now), createdAt: daysAgo(1, from: now), listID: tasksListID, listName: ListDefaults.tasks, bucket: .tasks, assignee: samPerson, adults: adults),
            todo("Confirm Saturday sitter", due: daysFromNow(1, from: now), createdAt: daysAgo(2, from: now), listID: tasksListID, listName: ListDefaults.tasks, bucket: .tasks, assignee: alexPerson, adults: adults)
        ]

        return DemoSeedBundle(
            profile: profile,
            selectedKidID: wren.id,
            lists: lists,
            groceryItems: groceries,
            houseItems: todos,
            taskItems: taskTodos,
            milestoneItems: [],
            events: events,
            nativeLogEntries: log,
            growthEntries: growth,
            memoryEntries: memories,
            solidFoodEntries: solids,
            pantryItems: pantry,
            formulaSupplyStates: formulaSupplyStates,
            diaperSupplyStates: diaperSupplyStates,
            mealPlanWeeks: mealPlanWeeks
        )
    }

    // MARK: - Family profile helpers

    private static func familyProfile(kids: [FamilyKidProfile]) -> FamilyProfile {
        FamilyProfile(
            familyName: "Rivera",
            adults: [
                FamilyAdultProfile(id: UUID().uuidString, name: "Maya", color: .teal),
                FamilyAdultProfile(id: UUID().uuidString, name: "Chris", color: .blue)
            ],
            kids: kids
        )
    }

    private static func kid(name: String, birthday: Date, sex: ChildSex?) -> FamilyKidProfile {
        FamilyKidProfile(id: UUID().uuidString, name: name, birthday: birthday, sex: sex)
    }

    // MARK: - Reminders helpers

    private static let groceriesListID = "demo-list-groceries"
    private static let pantryListID = "demo-list-pantry"
    private static let houseListID = ReminderBucket.house.appListID
    private static let tasksListID = ReminderBucket.tasks.appListID
    private static let milestonesListID = "demo-list-milestones"

    private static func demoLists() -> [ReminderListInfo] {
        [
            ReminderListInfo(id: groceriesListID, title: ListDefaults.groceries, source: "Demo", allowsModifications: true, tint: HubColor.sage),
            ReminderListInfo(id: pantryListID, title: ListDefaults.pantry, source: "Demo", allowsModifications: true, tint: HubColor.sage),
            ReminderListInfo(id: houseListID, title: ListDefaults.house, source: "Demo", allowsModifications: true, tint: HubColor.amber),
            ReminderListInfo(id: tasksListID, title: ListDefaults.tasks, source: "Demo", allowsModifications: true, tint: HubColor.plum),
            ReminderListInfo(id: milestonesListID, title: ListDefaults.milestones, source: "Demo", allowsModifications: true, tint: HubColor.sage)
        ]
    }

    private static func reminderItem(
        title: String,
        notes: String = "",
        isCompleted: Bool = false,
        dueDate: Date? = nil,
        dueHasTime: Bool = false,
        completionDate: Date? = nil,
        createdAt: Date,
        listID: String,
        listName: String,
        bucket: ReminderBucket
    ) -> ReminderItem {
        ReminderItem(
            id: UUID().uuidString,
            title: title,
            notes: notes,
            isCompleted: isCompleted,
            dueDate: dueDate,
            dueHasTime: dueHasTime,
            completionDate: completionDate,
            createdAt: createdAt,
            listID: listID,
            listName: listName,
            bucket: bucket,
            hasAlarm: false,
            choreFrequency: nil,
            assignee: nil
        )
    }

    private static func grocery(
        _ title: String,
        checked: Bool,
        createdAt: Date,
        assignee: HouseholdPerson? = nil,
        adults: [FamilyAdultProfile] = []
    ) -> ReminderItem {
        var item = reminderItem(
            title: title,
            isCompleted: checked,
            completionDate: checked ? createdAt : nil,
            createdAt: createdAt,
            listID: groceriesListID,
            listName: ListDefaults.groceries,
            bucket: .groceries
        )
        if let assignee {
            item.notes = AssigneeTag.notes(applying: assignee, to: item.notes, adults: adults)
            item.assignee = assignee
        }
        return item
    }

    private static func pantryItem(_ title: String, createdAt: Date) -> ReminderItem {
        reminderItem(
            title: title,
            createdAt: createdAt,
            listID: pantryListID,
            listName: ListDefaults.pantry,
            bucket: .pantry
        )
    }

    private static func todo(
        _ title: String,
        due: Date,
        createdAt: Date,
        isCompleted: Bool = false,
        completionDate: Date? = nil,
        listID: String = houseListID,
        listName: String = ListDefaults.house,
        bucket: ReminderBucket = .house,
        assignee: HouseholdPerson? = nil,
        adults: [FamilyAdultProfile] = []
    ) -> ReminderItem {
        var item = reminderItem(
            title: title,
            isCompleted: isCompleted,
            dueDate: due,
            dueHasTime: false,
            completionDate: completionDate,
            createdAt: createdAt,
            listID: listID,
            listName: listName,
            bucket: bucket
        )
        if let assignee {
            item.notes = AssigneeTag.notes(applying: assignee, to: item.notes, adults: adults)
            item.assignee = assignee
        }
        return item
    }

    private static func milestoneItem(kind: MilestoneKind, date: Date, value: String, kidID: String, listID: String, listName: String) -> ReminderItem {
        let parsed = ParsedMilestone(kind: kind, date: date, includesTime: kind == .doctor, value: value, note: "", eventID: nil, weightPounds: nil, kidID: kidID)
        let notes = MilestoneNote.notes(for: parsed)
        let title = MilestoneNote.reminderTitle(kind: kind, value: value)
        return reminderItem(
            title: title,
            notes: notes,
            isCompleted: true,
            completionDate: date,
            createdAt: date,
            listID: listID,
            listName: listName,
            bucket: .milestones
        )
    }

    // MARK: - Calendar helpers

    private static func calendarEvent(title: String, start: Date, end: Date, calendarTitle: String) -> CalendarEventItem {
        let calendarID = "demo-calendar"
        return CalendarEventItem(
            id: UUID().uuidString,
            calendarItemIdentifier: UUID().uuidString,
            title: title,
            location: "",
            notes: "",
            start: start,
            end: end,
            isAllDay: false,
            calendarID: calendarID,
            calendarTitle: calendarTitle,
            tint: HubColor.sage,
            isRecurring: false,
            badges: [EventCalendarBadge(id: calendarID, title: calendarTitle, tint: HubColor.sage, allowsModifications: true)]
        )
    }

    // MARK: - Native log helpers

    private static func bottleFields(amount: Double) -> NativeFeedFields {
        NativeFeedFields(feedKind: .bottle, bottleAmount: amount, bottleUnit: .oz, leftSeconds: nil, rightSeconds: nil, solidFoodID: nil)
    }

    private static func breastFields(leftSeconds: Double?, rightSeconds: Double?) -> NativeFeedFields {
        NativeFeedFields(feedKind: .breast, bottleAmount: nil, bottleUnit: nil, leftSeconds: leftSeconds, rightSeconds: rightSeconds, solidFoodID: nil)
    }

    private static func solidsFields() -> NativeFeedFields {
        NativeFeedFields(feedKind: .solids, bottleAmount: nil, bottleUnit: nil, leftSeconds: nil, rightSeconds: nil, solidFoodID: nil)
    }

    // MARK: - Growth / memory / solids helpers

    private static func growthEntry(kidID: String, date: Date, weightOunces: Double?, lengthInches: Double?) -> GrowthEntry {
        GrowthEntry(
            id: UUID().uuidString,
            kidID: kidID,
            date: date,
            weightOunces: weightOunces,
            lengthInches: lengthInches,
            headCircumferenceInches: nil,
            linkedMilestoneID: nil,
            note: ""
        )
    }

    private static func memoryEntry(kidID: String, title: String, date: Date, note: String) -> MemoryEntry {
        MemoryEntry(id: UUID().uuidString, kidID: kidID, title: title, date: date, note: note)
    }

    private static func solidFood(kidID: String, name: String, date: Date, reaction: SolidFoodReaction) -> SolidFoodEntry {
        SolidFoodEntry(id: UUID().uuidString, kidID: kidID, name: name, firstTriedDate: date, reaction: reaction, note: "")
    }

    // MARK: - Date helpers

    private static func hoursAgo(_ hours: Double, from now: Date) -> Date {
        now.addingTimeInterval(-hours * 3600)
    }

    private static func daysAgo(_ days: Double, from now: Date) -> Date {
        now.addingTimeInterval(-days * 86400)
    }

    private static func daysFromNow(_ days: Double, from now: Date) -> Date {
        now.addingTimeInterval(days * 86400)
    }

    private static func daysFromNow(_ days: Double, from now: Date, hour: Int, minute: Int = 0) -> Date {
        let day = daysFromNow(days, from: now)
        return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    private static func startOfToday(_ now: Date) -> Date {
        Calendar.current.startOfDay(for: now)
    }
}
#endif
