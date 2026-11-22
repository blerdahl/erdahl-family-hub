import SwiftUI
import UserNotifications

/// Settings > Notifications: due reminders, the daily digest, and the
/// weekly summary, plus the system notification status.
struct SettingsNotificationsView: View {
    @Environment(HubSettings.self) private var settings
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(JackStore.self) private var jack
    @Environment(TaskNotificationScheduler.self) private var notifications
    @Environment(FamilyProfileStore.self) private var familyProfile

    @State private var notificationAuthorization: UNAuthorizationStatus = .notDetermined
    @State private var showingWeeklyReview = false
    @State private var showingSundayReset = false

    var body: some View {
        Form {
            notificationsSection
            engagementSection
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .hubCanvas()
        .sheet(isPresented: $showingWeeklyReview) {
            WeekInReviewView()
        }
        .sheet(isPresented: $showingSundayReset) {
            SundayResetView()
        }
        .task {
            notificationAuthorization = await notifications.authorizationStatus()
        }
    }

    private var notificationsSection: some View {
        Section {
            Toggle("Due reminders", isOn: dueNotificationsBinding)
            Toggle("Daily digest", isOn: digestNotificationsBinding)
            if settings.digestNotificationsEnabled {
                DatePicker("Digest time", selection: digestTimeBinding, displayedComponents: .hourAndMinute)
            }
            Toggle("Weekly summary", isOn: weeklySummaryNotificationsBinding)
            if settings.weeklySummaryNotificationsEnabled {
                DatePicker("Weekly summary time", selection: weeklySummaryTimeBinding, displayedComponents: .hourAndMinute)
            }
            Button("View Sunday digest") { showingWeeklyReview = true }
            Button("Start Sunday reset") { showingSundayReset = true }
            notificationStatus
        } header: {
            HStack {
                SageSectionHeader("Notifications")
                Spacer()
                InfoButton(
                    title: "Notifications",
                    message: "A due time notifies at that time. A date without a time notifies at 9:00 AM. Items that already have an alarm are left alone. The digest lists your overdue and due-today items. Unassigned items with a due date can notify this phone too. The weekly summary — the Sunday digest — notifies every Sunday with the week’s to-dos, groceries, your child’s feeding and sleep, and what’s coming up next week; the time defaults to 6 PM and can be changed above."
                )
            }
        }
    }

    private var engagementSection: some View {
        Section {
            Toggle("Supply nudges", isOn: supplyNudgesBinding)
            Toggle("Nap window nudges", isOn: napWindowNudgesBinding)
            Toggle("Streaks & weekly wins", isOn: streaksBinding)
            Toggle("Morning brief", isOn: morningBriefBinding)
            if settings.morningBriefEnabled {
                DatePicker("Morning brief time", selection: morningBriefTimeBinding, displayedComponents: .hourAndMinute)
            }
            Toggle("Partner heads-ups", isOn: partnerHeadsUpsBinding)
            Toggle("Milestone & memory prompts", isOn: memoryPromptsBinding)
            Toggle("Feed timer Live Activity", isOn: feedLiveActivityBinding)
            Toggle("Sunday reset", isOn: sundayResetBinding)
            if settings.sundayResetEnabled {
                DatePicker("Sunday reset time", selection: sundayResetTimeBinding, displayedComponents: .hourAndMinute)
            }
        } header: {
            HStack {
                SageSectionHeader("Engagement")
                Spacer()
                InfoButton(
                    title: "Engagement",
                    message: "Supply nudges estimate days of diapers, wipes, and formula left from what you've logged, and offer a one-tap add to Groceries when diapers or wipes are about 3 days from running out. Nap window nudges estimate when the next nap is likely to open, based on recent wake times, and can notify you shortly before. Streaks & weekly wins shows a quiet card for days logged, to-dos done, and a light logging streak — it only ever celebrates what happened, never calls out a day you missed. Morning brief sends one short notification each morning with the day's events, to-dos due, the grocery count, and yesterday's feeds and diapers. Sunday reset sends a Sunday notification (5 PM by default) that opens a short guided plan: review the week, plan groceries, and plan to-dos. It's separate from the Sunday digest. Milestone & memory prompts suggest a photo on monthly birthdays and after a new first, show \"On this day\" memories from earlier months, and send one notification on the next monthly birthday morning. Partner heads-ups notify you when the other person logs something or checks something off, at most once every 20 minutes (changes in between are bundled) and anything during the night window set for 3 AM mode waits until that window ends. Feed timer Live Activity shows a running nursing timer on the Lock Screen and Dynamic Island. Widgets (including the new Today widget) are added from your Home Screen or Lock Screen."
                )
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Supply nudges: watch diapers, wipes, and formula on hand and suggest restocking before you run out.")
                Text("Nap window nudges: estimate when the next nap is likely to open, based on recent wake times.")
                Text("Streaks & weekly wins: a quiet weekly recap of days logged and to-dos done — never a guilt trip about a day you missed.")
                Text("Morning brief: one notification each morning summarizing your day.")
                Text("Sunday reset: a weekly nudge and a 3-step plan for the week ahead.")
                Text("Milestone & memory prompts: photo prompts and \"On this day\" memories on the Kids tab.")
                Text("Partner heads-ups: a gentle note when the other person logs or checks off something, at most every 20 minutes. Overnight activity waits until morning.")
                Text("Feed timer Live Activity: the nursing timer on your Lock Screen. Add the Today widget from your Home Screen.")
            }
        }
    }

    @ViewBuilder
    private var notificationStatus: some View {
        switch notificationAuthorization {
        case .denied:
            Text("Notifications are off.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Open Settings", action: openSystemSettings)
        case .notDetermined:
            Text("Allow notifications for reminders.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .authorized, .provisional, .ephemeral:
            EmptyView()
        @unknown default:
            EmptyView()
        }
    }

    private var dueNotificationsBinding: Binding<Bool> {
        Binding(
            get: { settings.dueNotificationsEnabled },
            set: { newValue in
                settings.setDueNotificationsEnabled(newValue)
                Task { await refreshNotificationPreference(requestPermission: newValue) }
            }
        )
    }

    private var digestNotificationsBinding: Binding<Bool> {
        Binding(
            get: { settings.digestNotificationsEnabled },
            set: { newValue in
                settings.setDigestNotificationsEnabled(newValue)
                Task { await refreshNotificationPreference(requestPermission: newValue) }
            }
        )
    }

    private var digestTimeBinding: Binding<Date> {
        Binding(
            get: { timePickerDate(hour: settings.digestHour, minute: settings.digestMinute) },
            set: { newValue in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                settings.setDigestTime(hour: parts.hour ?? 18, minute: parts.minute ?? 0)
                Task { await notifications.reschedule(reminders: reminders, settings: settings) }
            }
        )
    }

    private var weeklySummaryTimeBinding: Binding<Date> {
        Binding(
            get: { timePickerDate(hour: settings.weeklySummaryHour, minute: settings.weeklySummaryMinute) },
            set: { newValue in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                settings.setWeeklySummaryTime(hour: parts.hour ?? 18, minute: parts.minute ?? 0)
                Task {
                    await notifications.rescheduleWeeklySummary(reminders: reminders, schedule: schedule, jack: jack, settings: settings)
                }
            }
        )
    }

    private var weeklySummaryNotificationsBinding: Binding<Bool> {
        Binding(
            get: { settings.weeklySummaryNotificationsEnabled },
            set: { newValue in
                settings.setWeeklySummaryNotificationsEnabled(newValue)
                Task {
                    if newValue {
                        _ = await notifications.requestAuthorization()
                    }
                    notificationAuthorization = await notifications.authorizationStatus()
                    await notifications.rescheduleWeeklySummary(reminders: reminders, schedule: schedule, jack: jack, settings: settings)
                }
            }
        )
    }

    private var supplyNudgesBinding: Binding<Bool> {
        Binding(
            get: { settings.supplyNudgesEnabled },
            set: { newValue in
                settings.setSupplyNudgesEnabled(newValue)
                if !newValue {
                    Task { await SupplyLowStockNotifier.cancelAll() }
                }
            }
        )
    }

    private var napWindowNudgesBinding: Binding<Bool> {
        Binding(
            get: { settings.napWindowNudgesEnabled },
            set: { newValue in
                settings.setNapWindowNudgesEnabled(newValue)
                if !newValue {
                    Task { await NapWindowNotifier.cancelAll() }
                }
            }
        )
    }

    private var streaksBinding: Binding<Bool> {
        Binding(
            get: { settings.streaksEnabled },
            set: { newValue in settings.setStreaksEnabled(newValue) }
        )
    }

    private var morningBriefBinding: Binding<Bool> {
        Binding(
            get: { settings.morningBriefEnabled },
            set: { newValue in
                settings.setMorningBriefEnabled(newValue)
                Task {
                    if newValue {
                        _ = await notifications.requestAuthorization()
                    }
                    notificationAuthorization = await notifications.authorizationStatus()
                    await notifications.rescheduleMorningBrief(reminders: reminders, schedule: schedule, jack: jack, settings: settings)
                }
            }
        )
    }

    private var morningBriefTimeBinding: Binding<Date> {
        Binding(
            get: { timePickerDate(hour: settings.morningBriefHour, minute: settings.morningBriefMinute) },
            set: { newValue in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                settings.setMorningBriefTime(hour: parts.hour ?? MorningBrief.defaultHour, minute: parts.minute ?? MorningBrief.defaultMinute)
                Task { await notifications.rescheduleMorningBrief(reminders: reminders, schedule: schedule, jack: jack, settings: settings) }
            }
        )
    }

    private var partnerHeadsUpsBinding: Binding<Bool> {
        Binding(
            get: { settings.partnerHeadsUpsEnabled },
            set: { newValue in
                settings.setPartnerHeadsUpsEnabled(newValue)
                if newValue {
                    Task {
                        _ = await notifications.requestAuthorization()
                        notificationAuthorization = await notifications.authorizationStatus()
                    }
                } else {
                    PartnerHeadsUpMonitor.shared.cancelPending()
                }
            }
        )
    }

    private var memoryPromptsBinding: Binding<Bool> {
        Binding(
            get: { settings.memoryPromptsEnabled },
            set: { newValue in
                settings.setMemoryPromptsEnabled(newValue)
                if newValue {
                    // Same as the other engagement toggles: ask for permission
                    // now and schedule the next monthly-birthday note right
                    // away, instead of waiting for a Kids tab visit.
                    Task {
                        _ = await notifications.requestAuthorization()
                        notificationAuthorization = await notifications.authorizationStatus()
                        await MonthlyBirthdayNotifier.reschedule(
                            birthDate: familyProfile.kidBirthday ?? jack.birthdate,
                            childName: MonthlyBirthdayNotifier.childName(familyProfile.selectedKid?.name),
                            enabled: true
                        )
                    }
                } else {
                    MonthlyBirthdayNotifier.cancel()
                }
            }
        )
    }

    private var feedLiveActivityBinding: Binding<Bool> {
        Binding(
            get: { settings.feedLiveActivityEnabled },
            set: { newValue in
                settings.setFeedLiveActivityEnabled(newValue)
                if !newValue {
                    LiveActivityManager.shared.endFeedActivities()
                }
            }
        )
    }

    private var sundayResetBinding: Binding<Bool> {
        Binding(
            get: { settings.sundayResetEnabled },
            set: { newValue in
                settings.setSundayResetEnabled(newValue)
                Task {
                    if newValue {
                        _ = await notifications.requestAuthorization()
                    }
                    notificationAuthorization = await notifications.authorizationStatus()
                    await notifications.rescheduleSundayReset(settings: settings)
                }
            }
        )
    }

    private var sundayResetTimeBinding: Binding<Date> {
        Binding(
            get: { timePickerDate(hour: settings.sundayResetHour, minute: settings.sundayResetMinute) },
            set: { newValue in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                settings.setSundayResetTime(hour: parts.hour ?? SundayReset.defaultHour, minute: parts.minute ?? SundayReset.defaultMinute)
                Task { await notifications.rescheduleSundayReset(settings: settings) }
            }
        )
    }

    private func refreshNotificationPreference(requestPermission: Bool) async {
        if requestPermission {
            _ = await notifications.requestAuthorization()
        }
        notificationAuthorization = await notifications.authorizationStatus()
        await notifications.reschedule(reminders: reminders, settings: settings)
    }

    /// DatePicker needs a full date, not hour/minute alone. A DateComponents
    /// with only a time lands in year 1, where America/Chicago (and others)
    /// use a historical local-mean offset, so the compact picker can show
    /// the wrong clock time. Pin the time to today in the current calendar.
    private func timePickerDate(hour: Int, minute: Int, now: Date = Date(), calendar: Calendar = .current) -> Date {
        var parts = calendar.dateComponents([.year, .month, .day], from: now)
        parts.hour = hour
        parts.minute = minute
        parts.second = 0
        return calendar.date(from: parts) ?? now
    }

}

#Preview("Settings Notifications") {
    NavigationStack {
        SettingsNotificationsView()
    }
    .hubPreview()
}
