import Foundation
import Observation
import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Per-device preferences. Reminder and calendar changes themselves live in
/// EventKit, so they sync through shared iCloud lists. These mappings do not.
@MainActor
@Observable
final class HubSettings {
    private let defaults: UserDefaults

    private(set) var groceriesListID: String?
    private(set) var groceriesListName: String
    private(set) var houseListID: String?
    private(set) var houseListName: String
    private(set) var tasksListID: String?
    private(set) var tasksListName: String
    private(set) var milestonesListID: String?
    private(set) var milestonesListName: String
    private(set) var pantryListID: String?
    private(set) var pantryListName: String
    private(set) var defaultCalendarID: String?
    private(set) var scheduleCalendarChoices: ScheduleCalendarChoices
    private(set) var familySource: FamilySource
    private(set) var familyGroupID: String?
    private(set) var familyContactIDs: [String]
    private(set) var careRoles: [String: CareRole]
    private(set) var householdPerson: HouseholdPerson?
    private(set) var appearanceMode: AppearanceMode
    private(set) var nightModeSetting: NightModeSetting
    private(set) var nightModeStartHour: Int
    private(set) var nightModeEndHour: Int
    private(set) var dueNotificationsEnabled: Bool
    private(set) var digestNotificationsEnabled: Bool
    private(set) var digestHour: Int
    private(set) var digestMinute: Int
    private(set) var weeklySummaryNotificationsEnabled: Bool
    private(set) var weeklySummaryHour: Int
    private(set) var weeklySummaryMinute: Int
    /// Settings > Mental load toggle for showing the balance card on Home.
    /// Defaults to off — the view stays private to Settings until turned on.
    private(set) var mentalLoadHomeVisible: Bool
    /// Settings > Kids & Tracking: how many days of formula on hand counts
    /// as "running low" before `FormulaSupplyCard` nudges Groceries.
    private(set) var formulaLowStockThresholdDays: Int
    /// Optional brand name used on the auto-added Groceries reminder
    /// ("Similac Formula" instead of plain "Formula").
    private(set) var formulaBrandName: String
    /// Settings > Notifications > Engagement: the diaper/wipes/formula
    /// low-stock nudge cards (Pantry, Kids tab) and their "add to
    /// Groceries" + one-time local notification per dip.
    private(set) var supplyNudgesEnabled: Bool
    /// Settings > Notifications > Engagement: the Kids tab's "Nap window
    /// opens around …" line and its one local notification ~10 minutes
    /// ahead, replaced whenever a new sleep is logged.
    private(set) var napWindowNudgesEnabled: Bool
    /// Settings > Notifications > Engagement: the "Weekly wins" card on
    /// Home and in the Sunday digest, and its light logging-streak chip.
    private(set) var streaksEnabled: Bool
    /// Settings > Notifications > Engagement: the "Good morning" local
    /// notification summarizing the day. Off by default since the daily
    /// digest already exists; the time defaults to 7:00 AM.
    private(set) var morningBriefEnabled: Bool
    private(set) var morningBriefHour: Int
    private(set) var morningBriefMinute: Int
    /// Settings > Notifications > Engagement: the weekly "Sunday reset"
    /// planning notification (default Sunday 5:00 PM) and the Home prompt
    /// that opens `SundayResetView` on Sundays.
    private(set) var sundayResetEnabled: Bool
    private(set) var sundayResetHour: Int
    private(set) var sundayResetMinute: Int
    /// When the guided reset was last finished on this device, so Home
    /// stops offering it for the rest of that Sunday.
    private(set) var sundayResetLastCompleted: Date?
    /// Settings > Notifications > Engagement: monthly-birthday and recent
    /// "first" photo prompts plus "On this day" memories on the Kids tab,
    /// and the one monthly-birthday notification.
    private(set) var memoryPromptsEnabled: Bool
    /// Settings > Notifications > Engagement: show the nursing timer on the
    /// Lock Screen and Dynamic Island while a feed is running.
    private(set) var feedLiveActivityEnabled: Bool
    /// Settings > Notifications > Engagement: a gentle notification when the
    /// other household member logs something or checks something off, at
    /// most every 20 minutes and never during the night window.
    private(set) var partnerHeadsUpsEnabled: Bool
    /// Whether the post-onboarding how-to tour has been shown (or skipped).
    /// Reset by "Delete all my data" so a fresh family sees the tour again.
    private(set) var hasSeenTour: Bool
    /// Whether the free-trial offer card has already been shown once, right
    /// after the first-run tour finished. Not reset when the tour is
    /// replayed from Settings, so the offer never nags a second time.
    private(set) var hasShownTrialOffer: Bool
    /// Settings > Lists: per-device, off by default. On turns on the
    /// one-way app -> Reminders mirror (see `ReminderStore`); off just
    /// stops pushing further changes, without touching Reminders.
    private(set) var remindersSyncEnabled: Bool
    /// Per `ReminderBucket.rawValue`, the Reminders list this device mirrors
    /// that bucket's items into. A bucket missing here has sync off for
    /// that list even while `remindersSyncEnabled` is on.
    private(set) var mirrorListIDs: [String: String]
    /// Same idea as `mirrorListIDs`, keyed by `HouseholdListDefinition.id`
    /// instead of `ReminderBucket.rawValue` — a custom list has no bucket to
    /// key off of. A custom list missing here has sync off for that list
    /// even while `remindersSyncEnabled` is on.
    private(set) var customMirrorListIDs: [String: String]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        groceriesListID = defaults.string(forKey: Key.groceriesListID)
        // A name still saved as the old "Groceries" default shows as the
        // renamed list; the Reminders lookup (`ListDefaults.matchNames`)
        // accepts both names, and a mirrored list is found by its id.
        let storedGroceriesName = defaults.string(forKey: Key.groceriesListName)
        if let storedGroceriesName,
           ListDefaults.normalizeListName(storedGroceriesName) != ListDefaults.normalizeListName(ListDefaults.legacyGroceries) {
            groceriesListName = storedGroceriesName
        } else {
            groceriesListName = ListDefaults.groceries
        }
        houseListID = defaults.string(forKey: Key.houseListID)
        houseListName = defaults.string(forKey: Key.houseListName) ?? ListDefaults.house
        tasksListID = defaults.string(forKey: Key.tasksListID)
        tasksListName = defaults.string(forKey: Key.tasksListName) ?? ListDefaults.tasks
        milestonesListID = defaults.string(forKey: Key.milestonesListID)
        milestonesListName = defaults.string(forKey: Key.milestonesListName) ?? ListDefaults.milestones
        pantryListID = defaults.string(forKey: Key.pantryListID)
        pantryListName = defaults.string(forKey: Key.pantryListName) ?? ListDefaults.pantry
        defaultCalendarID = defaults.string(forKey: Key.defaultCalendarID)
        scheduleCalendarChoices = ScheduleCalendarChoices(
            enabledIDs: Set(defaults.stringArray(forKey: Key.scheduleEnabledCalendarIDs) ?? []),
            knownIDs: Set(defaults.stringArray(forKey: Key.scheduleKnownCalendarIDs) ?? []),
            isReady: defaults.bool(forKey: Key.scheduleCalendarChoicesReady)
        )
        if let raw = defaults.string(forKey: Key.familySource), let source = FamilySource(rawValue: raw) {
            familySource = source
        } else {
            familySource = .people
        }
        familyGroupID = defaults.string(forKey: Key.familyGroupID)
        familyContactIDs = defaults.stringArray(forKey: Key.familyContactIDs) ?? []
        if let data = defaults.data(forKey: Key.careRoles),
           let decoded = try? JSONDecoder().decode([String: CareRole].self, from: data) {
            careRoles = decoded
        } else {
            careRoles = [:]
        }
        if let raw = defaults.string(forKey: Key.householdPerson) {
            householdPerson = HouseholdPerson(rawValue: raw)
        } else {
            householdPerson = nil
        }
        if let raw = defaults.string(forKey: Key.appearanceMode), let mode = AppearanceMode(rawValue: raw) {
            appearanceMode = mode
        } else if defaults.object(forKey: Key.legacyNightMode) != nil {
            // Migrate the old "Night mode" toggle: on meant forced dark, off meant system default.
            let migratedMode: AppearanceMode = defaults.bool(forKey: Key.legacyNightMode) ? .dark : .system
            appearanceMode = migratedMode
            defaults.set(migratedMode.rawValue, forKey: Key.appearanceMode)
        } else {
            appearanceMode = .system
        }
        if let raw = defaults.string(forKey: Key.nightModeSetting), let mode = NightModeSetting(rawValue: raw) {
            nightModeSetting = mode
        } else {
            // Fresh-install default is Off, not Auto — "3 AM mode" (the
            // red-amber dim palette) should be something a family opts
            // into, not a surprise the first time they open the app after
            // 10 PM. Only reached when nothing's ever been stored for this
            // key, so anyone who already chose Auto/On/Off keeps it.
            nightModeSetting = .off
        }
        nightModeStartHour = defaults.object(forKey: Key.nightModeStartHour) as? Int ?? 22
        nightModeEndHour = defaults.object(forKey: Key.nightModeEndHour) as? Int ?? 6
        if defaults.object(forKey: Key.dueNotificationsEnabled) == nil {
            dueNotificationsEnabled = true
        } else {
            dueNotificationsEnabled = defaults.bool(forKey: Key.dueNotificationsEnabled)
        }
        if defaults.object(forKey: Key.digestNotificationsEnabled) == nil {
            digestNotificationsEnabled = true
        } else {
            digestNotificationsEnabled = defaults.bool(forKey: Key.digestNotificationsEnabled)
        }
        digestHour = defaults.object(forKey: Key.digestHour) as? Int ?? 18
        digestMinute = defaults.object(forKey: Key.digestMinute) as? Int ?? 0
        if defaults.object(forKey: Key.weeklySummaryNotificationsEnabled) == nil {
            weeklySummaryNotificationsEnabled = true
        } else {
            weeklySummaryNotificationsEnabled = defaults.bool(forKey: Key.weeklySummaryNotificationsEnabled)
        }
        weeklySummaryHour = defaults.object(forKey: Key.weeklySummaryHour) as? Int ?? WeeklySummaryPlan.hour
        weeklySummaryMinute = defaults.object(forKey: Key.weeklySummaryMinute) as? Int ?? WeeklySummaryPlan.minute
        mentalLoadHomeVisible = defaults.bool(forKey: Key.mentalLoadHomeVisible)
        if defaults.object(forKey: Key.formulaLowStockThresholdDays) == nil {
            formulaLowStockThresholdDays = FormulaSupply.defaultLowStockThresholdDays
        } else {
            formulaLowStockThresholdDays = defaults.integer(forKey: Key.formulaLowStockThresholdDays)
        }
        formulaBrandName = defaults.string(forKey: Key.formulaBrandName) ?? ""
        if defaults.object(forKey: Key.supplyNudgesEnabled) == nil {
            supplyNudgesEnabled = true
        } else {
            supplyNudgesEnabled = defaults.bool(forKey: Key.supplyNudgesEnabled)
        }
        if defaults.object(forKey: Key.napWindowNudgesEnabled) == nil {
            napWindowNudgesEnabled = true
        } else {
            napWindowNudgesEnabled = defaults.bool(forKey: Key.napWindowNudgesEnabled)
        }
        if defaults.object(forKey: Key.streaksEnabled) == nil {
            streaksEnabled = true
        } else {
            streaksEnabled = defaults.bool(forKey: Key.streaksEnabled)
        }
        morningBriefEnabled = defaults.bool(forKey: Key.morningBriefEnabled)
        morningBriefHour = defaults.object(forKey: Key.morningBriefHour) as? Int ?? MorningBrief.defaultHour
        morningBriefMinute = defaults.object(forKey: Key.morningBriefMinute) as? Int ?? MorningBrief.defaultMinute
        if defaults.object(forKey: Key.sundayResetEnabled) == nil {
            sundayResetEnabled = true
        } else {
            sundayResetEnabled = defaults.bool(forKey: Key.sundayResetEnabled)
        }
        sundayResetHour = defaults.object(forKey: Key.sundayResetHour) as? Int ?? SundayReset.defaultHour
        sundayResetMinute = defaults.object(forKey: Key.sundayResetMinute) as? Int ?? SundayReset.defaultMinute
        sundayResetLastCompleted = defaults.object(forKey: Key.sundayResetLastCompleted) as? Date
        if defaults.object(forKey: Key.memoryPromptsEnabled) == nil {
            memoryPromptsEnabled = true
        } else {
            memoryPromptsEnabled = defaults.bool(forKey: Key.memoryPromptsEnabled)
        }
        if defaults.object(forKey: Key.feedLiveActivityEnabled) == nil {
            feedLiveActivityEnabled = true
        } else {
            feedLiveActivityEnabled = defaults.bool(forKey: Key.feedLiveActivityEnabled)
        }
        if defaults.object(forKey: Key.partnerHeadsUpsEnabled) == nil {
            partnerHeadsUpsEnabled = true
        } else {
            partnerHeadsUpsEnabled = defaults.bool(forKey: Key.partnerHeadsUpsEnabled)
        }
        hasSeenTour = defaults.bool(forKey: Key.hasSeenTour)
        hasShownTrialOffer = defaults.bool(forKey: Key.hasShownTrialOffer)
        remindersSyncEnabled = defaults.bool(forKey: Key.remindersSyncEnabled)
        if let data = defaults.data(forKey: Key.mirrorListIDs),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            mirrorListIDs = decoded
        } else {
            mirrorListIDs = [:]
        }
        if let data = defaults.data(forKey: Key.customMirrorListIDs),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            customMirrorListIDs = decoded
        } else {
            customMirrorListIDs = [:]
        }
    }

    func setGroceriesList(id: String, name: String) {
        groceriesListID = id
        groceriesListName = name
        defaults.set(id, forKey: Key.groceriesListID)
        defaults.set(name, forKey: Key.groceriesListName)
    }

    func setHouseList(id: String, name: String) {
        houseListID = id
        houseListName = name
        defaults.set(id, forKey: Key.houseListID)
        defaults.set(name, forKey: Key.houseListName)
    }

    func setTasksList(id: String, name: String) {
        tasksListID = id
        tasksListName = name
        defaults.set(id, forKey: Key.tasksListID)
        defaults.set(name, forKey: Key.tasksListName)
    }

    func setMilestonesList(id: String, name: String) {
        milestonesListID = id
        milestonesListName = name
        defaults.set(id, forKey: Key.milestonesListID)
        defaults.set(name, forKey: Key.milestonesListName)
    }

    func setPantryList(id: String, name: String) {
        pantryListID = id
        pantryListName = name
        defaults.set(id, forKey: Key.pantryListID)
        defaults.set(name, forKey: Key.pantryListName)
    }

    func setAppearanceMode(_ mode: AppearanceMode) {
        appearanceMode = mode
        defaults.set(mode.rawValue, forKey: Key.appearanceMode)
    }

    func setNightModeSetting(_ setting: NightModeSetting) {
        nightModeSetting = setting
        defaults.set(setting.rawValue, forKey: Key.nightModeSetting)
    }

    /// Hours are clamped to 0–23. An overnight window (start greater than
    /// end) is valid and expected — see `NightModeSchedule.isWithinWindow`.
    func setNightModeHours(start: Int, end: Int) {
        nightModeStartHour = min(max(start, 0), 23)
        nightModeEndHour = min(max(end, 0), 23)
        defaults.set(nightModeStartHour, forKey: Key.nightModeStartHour)
        defaults.set(nightModeEndHour, forKey: Key.nightModeEndHour)
    }

    func resetListMappings() {
        groceriesListID = nil
        groceriesListName = ListDefaults.groceries
        houseListID = nil
        houseListName = ListDefaults.house
        tasksListID = nil
        tasksListName = ListDefaults.tasks
        milestonesListID = nil
        milestonesListName = ListDefaults.milestones
        pantryListID = nil
        pantryListName = ListDefaults.pantry
        defaults.removeObject(forKey: Key.groceriesListID)
        defaults.removeObject(forKey: Key.groceriesListName)
        defaults.removeObject(forKey: Key.houseListID)
        defaults.removeObject(forKey: Key.houseListName)
        defaults.removeObject(forKey: Key.tasksListID)
        defaults.removeObject(forKey: Key.tasksListName)
        defaults.removeObject(forKey: Key.milestonesListID)
        defaults.removeObject(forKey: Key.milestonesListName)
        defaults.removeObject(forKey: Key.pantryListID)
        defaults.removeObject(forKey: Key.pantryListName)
    }

    func setDefaultCalendar(id: String?) {
        defaultCalendarID = id
        if let id {
            defaults.set(id, forKey: Key.defaultCalendarID)
        } else {
            defaults.removeObject(forKey: Key.defaultCalendarID)
        }
    }

    func setScheduleCalendarChoices(_ choices: ScheduleCalendarChoices) {
        scheduleCalendarChoices = choices
        defaults.set(choices.enabledIDs.sorted(), forKey: Key.scheduleEnabledCalendarIDs)
        defaults.set(choices.knownIDs.sorted(), forKey: Key.scheduleKnownCalendarIDs)
        defaults.set(choices.isReady, forKey: Key.scheduleCalendarChoicesReady)
    }

    func isScheduleCalendarEnabled(_ id: String) -> Bool {
        scheduleCalendarChoices.enabledIDs.contains(id)
    }

    func setFamilySource(_ source: FamilySource) {
        familySource = source
        defaults.set(source.rawValue, forKey: Key.familySource)
    }

    func setFamilyGroup(id: String?) {
        familyGroupID = id
        if let id {
            defaults.set(id, forKey: Key.familyGroupID)
        } else {
            defaults.removeObject(forKey: Key.familyGroupID)
        }
    }

    func containsFamilyMember(_ id: String) -> Bool {
        familyContactIDs.contains(id)
    }

    func toggleFamilyMember(_ id: String) {
        var updated = familyContactIDs
        if let index = updated.firstIndex(of: id) {
            updated.remove(at: index)
        } else {
            updated.append(id)
        }
        familyContactIDs = updated
        defaults.set(updated, forKey: Key.familyContactIDs)
    }

    func setCareRole(_ role: CareRole?, for contactID: String) {
        var updated = careRoles
        if let role {
            updated[contactID] = role
        } else {
            updated.removeValue(forKey: contactID)
        }
        careRoles = updated
        if let data = try? JSONEncoder().encode(careRoles) {
            defaults.set(data, forKey: Key.careRoles)
        }
    }

    func role(for contactID: String) -> CareRole? {
        careRoles[contactID]
    }

    func setHouseholdPerson(_ person: HouseholdPerson?) {
        householdPerson = person
        if let person {
            defaults.set(person.rawValue, forKey: Key.householdPerson)
        } else {
            defaults.removeObject(forKey: Key.householdPerson)
        }
    }

    func setDueNotificationsEnabled(_ enabled: Bool) {
        dueNotificationsEnabled = enabled
        defaults.set(enabled, forKey: Key.dueNotificationsEnabled)
    }

    func setDigestNotificationsEnabled(_ enabled: Bool) {
        digestNotificationsEnabled = enabled
        defaults.set(enabled, forKey: Key.digestNotificationsEnabled)
    }

    func setDigestTime(hour: Int, minute: Int) {
        digestHour = min(max(hour, 0), 23)
        digestMinute = min(max(minute, 0), 59)
        defaults.set(digestHour, forKey: Key.digestHour)
        defaults.set(digestMinute, forKey: Key.digestMinute)
    }

    func setWeeklySummaryNotificationsEnabled(_ enabled: Bool) {
        weeklySummaryNotificationsEnabled = enabled
        defaults.set(enabled, forKey: Key.weeklySummaryNotificationsEnabled)
    }

    func setWeeklySummaryTime(hour: Int, minute: Int) {
        weeklySummaryHour = min(max(hour, 0), 23)
        weeklySummaryMinute = min(max(minute, 0), 59)
        defaults.set(weeklySummaryHour, forKey: Key.weeklySummaryHour)
        defaults.set(weeklySummaryMinute, forKey: Key.weeklySummaryMinute)
    }

    func setMentalLoadHomeVisible(_ enabled: Bool) {
        mentalLoadHomeVisible = enabled
        defaults.set(enabled, forKey: Key.mentalLoadHomeVisible)
    }

    func setFormulaLowStockThresholdDays(_ days: Int) {
        formulaLowStockThresholdDays = max(1, days)
        defaults.set(formulaLowStockThresholdDays, forKey: Key.formulaLowStockThresholdDays)
    }

    func setFormulaBrandName(_ name: String) {
        formulaBrandName = name
        defaults.set(name, forKey: Key.formulaBrandName)
    }

    func setSupplyNudgesEnabled(_ enabled: Bool) {
        supplyNudgesEnabled = enabled
        defaults.set(enabled, forKey: Key.supplyNudgesEnabled)
    }

    func setNapWindowNudgesEnabled(_ enabled: Bool) {
        napWindowNudgesEnabled = enabled
        defaults.set(enabled, forKey: Key.napWindowNudgesEnabled)
    }

    func setStreaksEnabled(_ enabled: Bool) {
        streaksEnabled = enabled
        defaults.set(enabled, forKey: Key.streaksEnabled)
    }

    func setMorningBriefEnabled(_ enabled: Bool) {
        morningBriefEnabled = enabled
        defaults.set(enabled, forKey: Key.morningBriefEnabled)
    }

    func setMorningBriefTime(hour: Int, minute: Int) {
        morningBriefHour = min(max(hour, 0), 23)
        morningBriefMinute = min(max(minute, 0), 59)
        defaults.set(morningBriefHour, forKey: Key.morningBriefHour)
        defaults.set(morningBriefMinute, forKey: Key.morningBriefMinute)
    }

    func setSundayResetEnabled(_ enabled: Bool) {
        sundayResetEnabled = enabled
        defaults.set(enabled, forKey: Key.sundayResetEnabled)
    }

    func setSundayResetTime(hour: Int, minute: Int) {
        sundayResetHour = min(max(hour, 0), 23)
        sundayResetMinute = min(max(minute, 0), 59)
        defaults.set(sundayResetHour, forKey: Key.sundayResetHour)
        defaults.set(sundayResetMinute, forKey: Key.sundayResetMinute)
    }

    func markSundayResetCompleted(_ date: Date?) {
        sundayResetLastCompleted = date
        if let date {
            defaults.set(date, forKey: Key.sundayResetLastCompleted)
        } else {
            defaults.removeObject(forKey: Key.sundayResetLastCompleted)
        }
    }

    func setMemoryPromptsEnabled(_ enabled: Bool) {
        memoryPromptsEnabled = enabled
        defaults.set(enabled, forKey: Key.memoryPromptsEnabled)
    }

    func setFeedLiveActivityEnabled(_ enabled: Bool) {
        feedLiveActivityEnabled = enabled
        defaults.set(enabled, forKey: Key.feedLiveActivityEnabled)
    }

    func setPartnerHeadsUpsEnabled(_ enabled: Bool) {
        partnerHeadsUpsEnabled = enabled
        defaults.set(enabled, forKey: Key.partnerHeadsUpsEnabled)
    }

    func setHasSeenTour(_ seen: Bool) {
        hasSeenTour = seen
        defaults.set(seen, forKey: Key.hasSeenTour)
    }

    func setHasShownTrialOffer(_ shown: Bool) {
        hasShownTrialOffer = shown
        defaults.set(shown, forKey: Key.hasShownTrialOffer)
    }

    func setRemindersSyncEnabled(_ enabled: Bool) {
        remindersSyncEnabled = enabled
        defaults.set(enabled, forKey: Key.remindersSyncEnabled)
    }

    func mirrorListID(for bucket: ReminderBucket) -> String? {
        mirrorListIDs[bucket.rawValue]
    }

    func setMirrorListID(_ id: String?, for bucket: ReminderBucket) {
        if let id {
            mirrorListIDs[bucket.rawValue] = id
        } else {
            mirrorListIDs.removeValue(forKey: bucket.rawValue)
        }
        if let data = try? JSONEncoder().encode(mirrorListIDs) {
            defaults.set(data, forKey: Key.mirrorListIDs)
        } else {
            defaults.removeObject(forKey: Key.mirrorListIDs)
        }
    }

    func customMirrorListID(for listID: String) -> String? {
        customMirrorListIDs[listID]
    }

    func setCustomMirrorListID(_ id: String?, for listID: String) {
        if let id {
            customMirrorListIDs[listID] = id
        } else {
            customMirrorListIDs.removeValue(forKey: listID)
        }
        if let data = try? JSONEncoder().encode(customMirrorListIDs) {
            defaults.set(data, forKey: Key.customMirrorListIDs)
        } else {
            defaults.removeObject(forKey: Key.customMirrorListIDs)
        }
    }

    /// Called from Settings' "Delete all my data", after the UserDefaults
    /// persistent domain has already been wiped, to put every published
    /// property back to its fresh-install value so the UI doesn't keep
    /// showing stale in-memory state until the app relaunches.
    func resetAllToDefaults() {
        resetListMappings()
        setDefaultCalendar(id: nil)
        setScheduleCalendarChoices(ScheduleCalendarChoices(enabledIDs: [], knownIDs: [], isReady: false))
        setFamilySource(.people)
        setFamilyGroup(id: nil)
        familyContactIDs = []
        careRoles = [:]
        setHouseholdPerson(nil)
        setAppearanceMode(.system)
        setNightModeSetting(.off)
        setNightModeHours(start: 22, end: 6)
        setDueNotificationsEnabled(true)
        setDigestNotificationsEnabled(true)
        setDigestTime(hour: 18, minute: 0)
        setWeeklySummaryNotificationsEnabled(true)
        setWeeklySummaryTime(hour: WeeklySummaryPlan.hour, minute: WeeklySummaryPlan.minute)
        setMentalLoadHomeVisible(false)
        setFormulaLowStockThresholdDays(FormulaSupply.defaultLowStockThresholdDays)
        setFormulaBrandName("")
        setSupplyNudgesEnabled(true)
        setNapWindowNudgesEnabled(true)
        setStreaksEnabled(true)
        setMorningBriefEnabled(false)
        setMorningBriefTime(hour: MorningBrief.defaultHour, minute: MorningBrief.defaultMinute)
        setSundayResetEnabled(true)
        setSundayResetTime(hour: SundayReset.defaultHour, minute: SundayReset.defaultMinute)
        markSundayResetCompleted(nil)
        setMemoryPromptsEnabled(true)
        setFeedLiveActivityEnabled(true)
        setPartnerHeadsUpsEnabled(true)
        setHasSeenTour(false)
        setRemindersSyncEnabled(false)
        mirrorListIDs = [:]
        defaults.removeObject(forKey: Key.mirrorListIDs)
        customMirrorListIDs = [:]
        defaults.removeObject(forKey: Key.customMirrorListIDs)
    }

    private enum Key {
        static let groceriesListID = "groceriesListID"
        static let groceriesListName = "groceriesListName"
        static let houseListID = "houseListID"
        static let houseListName = "houseListName"
        static let tasksListID = "tasksListID"
        static let tasksListName = "tasksListName"
        static let milestonesListID = "milestonesListID"
        static let milestonesListName = "milestonesListName"
        static let pantryListID = "pantryListID"
        static let pantryListName = "pantryListName"
        static let legacyNightMode = "nightMode"
        static let appearanceMode = "appearanceMode"
        static let nightModeSetting = "nightModeSetting"
        static let nightModeStartHour = "nightModeStartHour"
        static let nightModeEndHour = "nightModeEndHour"
        static let defaultCalendarID = "defaultCalendarID"
        static let scheduleEnabledCalendarIDs = "scheduleEnabledCalendarIDs"
        static let scheduleKnownCalendarIDs = "scheduleKnownCalendarIDs"
        static let scheduleCalendarChoicesReady = "scheduleCalendarChoicesReady"
        static let familySource = "familySource"
        static let familyGroupID = "familyGroupID"
        static let familyContactIDs = "familyContactIDs"
        static let careRoles = "careRoles"
        static let householdPerson = "householdPerson"
        static let dueNotificationsEnabled = "dueNotificationsEnabled"
        static let digestNotificationsEnabled = "digestNotificationsEnabled"
        static let digestHour = "digestHour"
        static let digestMinute = "digestMinute"
        static let weeklySummaryNotificationsEnabled = "weeklySummaryNotificationsEnabled"
        static let weeklySummaryHour = "weeklySummaryHour"
        static let weeklySummaryMinute = "weeklySummaryMinute"
        static let mentalLoadHomeVisible = "mentalLoadHomeVisible"
        static let formulaLowStockThresholdDays = "formulaLowStockThresholdDays"
        static let formulaBrandName = "formulaBrandName"
        static let supplyNudgesEnabled = "supplyNudgesEnabled"
        static let napWindowNudgesEnabled = "napWindowNudgesEnabled"
        static let streaksEnabled = "streaksEnabled"
        static let morningBriefEnabled = "morningBriefEnabled"
        static let morningBriefHour = "morningBriefHour"
        static let morningBriefMinute = "morningBriefMinute"
        static let sundayResetEnabled = "sundayResetEnabled"
        static let sundayResetHour = "sundayResetHour"
        static let sundayResetMinute = "sundayResetMinute"
        static let sundayResetLastCompleted = "sundayResetLastCompleted"
        static let memoryPromptsEnabled = "memoryPromptsEnabled"
        static let feedLiveActivityEnabled = "feedLiveActivityEnabled"
        static let partnerHeadsUpsEnabled = "partnerHeadsUpsEnabled"
        static let hasSeenTour = "hasSeenTour"
        static let hasShownTrialOffer = "hasShownTrialOffer"
        static let remindersSyncEnabled = "remindersSyncEnabled"
        static let mirrorListIDs = "remindersMirrorListIDs"
        static let customMirrorListIDs = "remindersCustomMirrorListIDs"
    }
}
