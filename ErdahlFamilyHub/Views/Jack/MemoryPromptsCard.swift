import SwiftUI
import UserNotifications

/// Settings > Notifications > Engagement "Milestone & memory prompts":
/// gentle photo prompts at the top of the Kids tab's "Firsts & memories"
/// section — a monthly-birthday photo ("Add a photo for 4 months?"), a
/// recent first with no photo yet, and "On this day" memories from earlier
/// months and years. Everything reuses `JackMemoryStore` and
/// `MilestonePhotoStore`; a monthly-birthday photo becomes an ordinary
/// memory with a stable id (`MonthlyBirthday.memoryID`).
struct MemoryPromptsCard: View {
    @Environment(JackMemoryStore.self) private var memories
    @Environment(JackStore.self) private var jack
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(MilestonePhotoStore.self) private var photos
    @Environment(ReminderStore.self) private var reminders
    @Environment(HubSettings.self) private var settings

    /// Comma-separated prompt keys the user tapped "Not now" on.
    @AppStorage("memoryPromptsDismissed") private var dismissedRaw = ""

    private static let recentFirstWindowDays = 14

    var body: some View {
        if settings.memoryPromptsEnabled, let kidID = familyProfile.selectedKid?.id {
            content(kidID: kidID, now: Date())
        }
    }

    @ViewBuilder
    private func content(kidID: String, now: Date) -> some View {
        let calendar = Calendar.current
        let birthdayMonths = monthlyBirthdayPrompt(kidID: kidID, now: now, calendar: calendar)
        let recentFirst = recentFirstWithoutPhoto(kidID: kidID, now: now, calendar: calendar)
        let onThisDay = onThisDayRows(kidID: kidID, now: now, calendar: calendar)
        if birthdayMonths != nil || recentFirst != nil || !onThisDay.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if let months = birthdayMonths {
                    birthdayRow(kidID: kidID, months: months, now: now)
                }
                if let recentFirst {
                    recentFirstRow(recentFirst)
                }
                if !onThisDay.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SageSectionHeader("On this day", systemImage: "clock.arrow.circlepath")
                        ForEach(onThisDay) { row in
                            HStack(spacing: 10) {
                                JackPhotoControl(photoKey: row.photoKey)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(row.title)
                                        .font(.subheadline.weight(.semibold))
                                    Text(row.label)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sageCard()
            .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
            .listRowBackground(Color.clear)
        }
    }

    // MARK: - Monthly birthday

    private var birthdate: Date? { familyProfile.kidBirthday ?? jack.birthdate }

    private var childName: String {
        MonthlyBirthdayNotifier.childName(familyProfile.selectedKid?.name)
    }

    private func monthlyBirthdayPrompt(kidID: String, now: Date, calendar: Calendar) -> Int? {
        guard let birthdate,
              let months = MonthlyBirthday.monthsOldToday(birthDate: birthdate, today: now, calendar: calendar),
              MonthlyBirthday.shouldPrompt(months: months) else { return nil }
        let memoryID = MonthlyBirthday.memoryID(kidID: kidID, months: months)
        guard !isDismissed(memoryID), !photos.hasPhoto(for: JackMemoryPhotoKey.make(for: memoryID)) else { return nil }
        return months
    }

    private func birthdayRow(kidID: String, months: Int, now: Date) -> some View {
        let memoryID = MonthlyBirthday.memoryID(kidID: kidID, months: months)
        let photoKey = JackMemoryPhotoKey.make(for: memoryID)
        let age = MonthlyBirthday.ageLabel(months: months)
        return promptRow(
            icon: "birthday.cake.fill",
            title: "\(childName) is \(age) today",
            subtitle: "Add a photo for \(age)?",
            photoKey: photoKey,
            dismissKey: memoryID
        )
        .onChange(of: photos.hasPhoto(for: photoKey)) { _, hasPhoto in
            guard hasPhoto, !memories.entries.contains(where: { $0.id == memoryID }) else { return }
            let entry = MemoryEntry(id: memoryID, kidID: kidID, title: age, date: now, note: "")
            Task { await memories.save(entry) }
        }
    }

    // MARK: - Recent first without a photo

    private struct RecentFirst {
        var id: String
        var title: String
    }

    private func recentFirstWithoutPhoto(kidID: String, now: Date, calendar: Calendar) -> RecentFirst? {
        let entries = MilestoneNote.entries(from: reminders.milestoneItems, forKidID: kidID, firstKidID: familyProfile.profile?.kids.first?.id)
        guard let windowStart = calendar.date(byAdding: .day, value: -Self.recentFirstWindowDays, to: now) else { return nil }
        let latest = entries
            .filter { $0.kind == .first && $0.date >= windowStart && $0.date <= now }
            .filter { !photos.hasPhoto(for: $0.id) && !isDismissed("first-\($0.id)") }
            .max { $0.date < $1.date }
        guard let candidate = latest else { return nil }
        let value = candidate.value.trimmingCharacters(in: .whitespacesAndNewlines)
        return RecentFirst(id: candidate.id, title: value.isEmpty ? candidate.kind.title : value)
    }

    private func recentFirstRow(_ first: RecentFirst) -> some View {
        promptRow(
            icon: "star.fill",
            title: first.title,
            subtitle: "Add a photo of this first?",
            photoKey: first.id,
            dismissKey: "first-\(first.id)"
        )
    }

    // MARK: - On this day

    private struct OnThisDayRow: Identifiable {
        var id: String
        var title: String
        var label: String
        var photoKey: String
    }

    private func onThisDayRows(kidID: String, now: Date, calendar: Calendar) -> [OnThisDayRow] {
        let memoryEntries = memories.entries(forKidID: kidID)
        let milestoneEntries = MilestoneNote.entries(from: reminders.milestoneItems, forKidID: kidID, firstKidID: familyProfile.profile?.kids.first?.id)
            .filter { $0.kind == .first }
        var titles: [String: String] = [:]
        var photoKeys: [String: String] = [:]
        var items: [(id: String, date: Date)] = []
        for entry in memoryEntries {
            let key = "memory:\(entry.id)"
            titles[key] = entry.title
            photoKeys[key] = JackMemoryPhotoKey.make(for: entry.id)
            items.append((id: key, date: entry.date))
        }
        for entry in milestoneEntries {
            let key = "milestone:\(entry.id)"
            let value = entry.value.trimmingCharacters(in: .whitespacesAndNewlines)
            titles[key] = value.isEmpty ? entry.kind.title : value
            photoKeys[key] = entry.id
            items.append((id: key, date: entry.date))
        }
        return OnThisDay.matches(items, today: now, calendar: calendar)
            .prefix(3)
            .map { match in
                OnThisDayRow(
                    id: match.id,
                    title: titles[match.id] ?? "A memory",
                    label: match.label,
                    photoKey: photoKeys[match.id] ?? match.id
                )
            }
    }

    // MARK: - Shared

    private func promptRow(icon: String, title: String, subtitle: String, photoKey: String, dismissKey: String) -> some View {
        HStack(spacing: 10) {
            JackPhotoControl(photoKey: photoKey)
            VStack(alignment: .leading, spacing: 2) {
                Label(title, systemImage: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Not now") { dismiss(dismissKey) }
                .font(.caption.weight(.semibold))
                .buttonStyle(.borderless)
        }
    }

    private func isDismissed(_ key: String) -> Bool {
        dismissedRaw.split(separator: ",").contains { $0 == Substring(key) }
    }

    private func dismiss(_ key: String) {
        var keys = dismissedRaw.split(separator: ",").map(String.init)
        guard !keys.contains(key) else { return }
        keys.append(key)
        // Keep the list short; old prompts never come back anyway.
        dismissedRaw = keys.suffix(100).joined(separator: ",")
    }
}

/// The one pending "is N months today" notification, for the next prompted
/// monthly birthday at 9 AM. Rescheduled from `MemoryPromptsCard` and
/// cancelled when the toggle is turned off.
enum MonthlyBirthdayNotifier {
    /// The kid's name from the family profile, or a neutral fallback.
    static func childName(_ raw: String?) -> String {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "Your little one" : trimmed
    }

    static func reschedule(birthDate: Date?, childName: String, enabled: Bool) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [MonthlyBirthday.notificationID])
        guard enabled, let birthDate,
              let next = MonthlyBirthday.next(birthDate: birthDate, after: Date(), calendar: .current) else { return }
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional || status == .ephemeral else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(childName) is \(MonthlyBirthday.ageLabel(months: next.months)) today"
        content.body = "Add a photo to remember it by."
        content.sound = .default
        let interval = next.date.timeIntervalSinceNow
        guard interval > 1 else { return }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: MonthlyBirthday.notificationID, content: content, trigger: trigger))
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [MonthlyBirthday.notificationID])
    }
}
