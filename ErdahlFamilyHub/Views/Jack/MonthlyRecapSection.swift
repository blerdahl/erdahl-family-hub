import SwiftUI
import UIKit

/// Card that appears once Jack crosses a month birthday, linking to the
/// "Jack at N months" recap. Earlier months stay reachable from inside the
/// recap sheet with the previous/next controls.
struct MonthlyRecapSection: View {
    @Environment(JackStore.self) private var jack
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(EntitlementStore.self) private var entitlements

    @State private var showingRecap = false
    @State private var showPaywall = false

    private var birthdate: Date { familyProfile.kidBirthday ?? jack.birthdate ?? JackInsightsData.fallbackBirthdate }

    private var latestMonth: Int {
        JackMonthlyRecapCalendar.latestCompletedMonth(birthdate: birthdate, now: jack.clock(), calendar: jack.calendar)
    }

    var body: some View {
        if latestMonth >= 1 {
            Section {
                Button {
                    if entitlements.isUnlocked(.monthlyRecap) {
                        showingRecap = true
                    } else {
                        showPaywall = true
                    }
                } label: {
                    HStack(spacing: 12) {
                        SymbolBadge(systemName: "gift.fill", tint: Color("HubHoney"), size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(familyProfile.kidName) at \(latestMonth) month\(latestMonth == 1 ? "" : "s")")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(entitlements.isUnlocked(.monthlyRecap) ? "Photos, milestones, and averages from the month" : "Photos, milestones, and averages — BrightDoor Premium")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            } header: {
                HStack {
                    Text("Monthly recap")
                    Spacer()
                    InfoButton(
                        title: "Monthly recap",
                        message: "A recap for each month \(familyProfile.kidName) has crossed, with that month's milestone photos, milestones, and feeding and sleep averages. Open it to look back at earlier months."
                    )
                }
            }
            .sheet(isPresented: $showingRecap) {
                MonthlyRecapView(initialMonth: latestMonth, latestMonth: latestMonth)
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView()
            }
        }
    }
}

/// Full recap for one month of Jack's life, with previous/next controls so
/// earlier months stay reachable, and a Share button that renders the
/// recap into an image via `ImageRenderer`.
struct MonthlyRecapView: View {
    @Environment(JackStore.self) private var jack
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(ReminderStore.self) private var reminders
    @Environment(MilestonePhotoStore.self) private var photos
    @Environment(JackMemoryStore.self) private var memories
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dismiss) private var dismiss

    var initialMonth: Int
    var latestMonth: Int

    @State private var monthNumber: Int
    @State private var log: HuckleberryDecodedLog?
    @State private var isLoadingLog = false
    @State private var shareImage: Image?

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    init(initialMonth: Int, latestMonth: Int) {
        self.initialMonth = initialMonth
        self.latestMonth = latestMonth
        _monthNumber = State(initialValue: initialMonth)
    }

    private var birthdate: Date { familyProfile.kidBirthday ?? jack.birthdate ?? JackInsightsData.fallbackBirthdate }

    private var interval: DateInterval? {
        JackMonthlyRecapCalendar.interval(forMonth: monthNumber, birthdate: birthdate, calendar: jack.calendar)
    }

    /// Huckleberry only tracks one baby (`familyProfile.huckleberryKidID`),
    /// so its feed/sleep/diaper averages only apply to that kid's recap —
    /// every other kid's averages come from the native log instead.
    private var usesHuckleberryData: Bool {
        familyProfile.isHuckleberryKid(familyProfile.selectedKid?.id)
    }

    private var recap: JackMonthlyRecap? {
        guard let interval else { return nil }
        let kidID = familyProfile.selectedKid?.id
        return JackMonthlyRecap.make(
            monthNumber: monthNumber,
            interval: interval,
            milestoneEntries: kidID.map {
                MilestoneNote.entries(from: reminders.milestoneItems, forKidID: $0, firstKidID: familyProfile.profile?.kids.first?.id)
            } ?? [],
            memoryEntries: kidID.map { memories.entries(forKidID: $0) } ?? [],
            hasPhoto: photos.hasPhoto,
            log: log,
            calendar: jack.calendar,
            preferredUnits: nil,
            locale: jack.calendar.locale ?? .current
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let recap {
                    content(recap)
                } else {
                    Text("No recap available for this month.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding()
                }
            }
            .hubCanvas()
            .navigationTitle(recap.map { $0.title(childName: familyProfile.kidName) } ?? "Monthly recap")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let shareImage, let recap {
                        ShareLink(
                            item: shareImage,
                            preview: SharePreview(recap.title(childName: familyProfile.kidName), image: shareImage)
                        )
                    }
                }
            }
        }
        .task {
            await reminders.prepare()
            await photos.fetchAll()
            await memories.fetchAll()
        }
        .task(id: monthNumber) {
            await loadMonth()
        }
    }

    private func content(_ recap: JackMonthlyRecap) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            monthHeader(recap)
            photoGrid(recap)
            milestonesList(recap)
            memoriesCard(recap)
            averagesCard(recap)
        }
        .padding(16)
        .hubReadableWidth()
    }

    private func monthHeader(_ recap: JackMonthlyRecap) -> some View {
        HStack {
            Button {
                monthNumber -= 1
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(monthNumber <= 1)

            VStack(spacing: 2) {
                Text(recap.title(childName: familyProfile.kidName))
                    .font(.title2.weight(.bold))
                Text(recap.dateRangeText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)

            Button {
                monthNumber += 1
            } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(monthNumber >= latestMonth)
        }
        .buttonStyle(.plain)
        .font(.title3.weight(.semibold))
        .foregroundStyle(HubColor.sectionKids)
    }

    private func photoGrid(_ recap: JackMonthlyRecap) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Photos this month")
                .font(.headline)
            if recap.photoItems.isEmpty {
                Text("No photos logged this month.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(recap.photoItems) { item in
                        if let image = photos.thumbnail(for: item.key) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(height: 110)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .accessibilityLabel(item.title)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubCard()
    }

    private func memoriesCard(_ recap: JackMonthlyRecap) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Firsts & memories")
                .font(.headline)
            if recap.memories.isEmpty {
                Text("Nothing logged this month.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(recap.memories) { memory in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(memory.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(HubColor.sectionKids)
                            Spacer()
                            Text(memory.dateLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !memory.note.isEmpty {
                            Text(memory.note)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubCard()
    }

    private func milestonesList(_ recap: JackMonthlyRecap) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Milestones")
                .font(.headline)
            if recap.milestones.isEmpty {
                Text("No milestones logged this month.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(recap.milestones) { milestone in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(milestone.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(HubColor.sectionKids)
                            Spacer()
                            Text(milestone.dateLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(milestone.value)
                            .font(.body.weight(.semibold))
                        if !milestone.note.isEmpty {
                            Text(milestone.note)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubCard()
    }

    private func averagesCard(_ recap: JackMonthlyRecap) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Feeding and sleep averages")
                .font(.headline)
            if usesHuckleberryData, !jack.isSignedIn {
                Text("Sign in to Huckleberry to see averages for this month.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if isLoadingLog {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if recap.averages.isEmpty {
                Text("No feeds, diapers, or sleep logged this month.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    if let feeds = recap.averages.feedsPerDayText {
                        averageTile(symbol: "fork.knife", tint: HubColor.sectionKids, value: feeds, label: "feeds")
                    }
                    if let milk = recap.averages.milkPerDayText {
                        averageTile(symbol: "waterbottle.fill", tint: Color("HubHoney"), value: milk, label: "milk")
                    }
                    if let sleep = recap.averages.sleepPerDayText {
                        averageTile(symbol: "moon.zzz.fill", tint: HubColor.dustyBlue, value: sleep, label: "sleep")
                    }
                    if let diapers = recap.averages.diapersPerDayText {
                        averageTile(symbol: "drop.fill", tint: HubColor.jordyn, value: diapers, label: "diapers")
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubCard()
    }

    private func averageTile(symbol: String, tint: Color, value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SymbolBadge(systemName: symbol, tint: tint, size: 28)
            Text(value)
                .font(.subheadline.weight(.bold))
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func loadMonth() async {
        log = nil
        shareImage = nil
        if let interval {
            if usesHuckleberryData, jack.isSignedIn {
                isLoadingLog = true
                log = try? await jack.loadMonthlyLog(window: interval)
                isLoadingLog = false
            } else if !usesHuckleberryData, let kidID = familyProfile.selectedKid?.id {
                log = HuckleberryDecodedLog(
                    feeds: nativeLog.feedEvents(forKidID: kidID).filter { interval.contains($0.start) },
                    diapers: nativeLog.diaperEvents(forKidID: kidID).filter { interval.contains($0.start) },
                    pumps: [],
                    sleeps: nativeLog.sleepEvents(forKidID: kidID).filter { interval.contains($0.start) },
                    skippedRecords: 0
                )
            }
        }
        renderShareImage()
    }

    private func renderShareImage() {
        guard let recap else { return }
        let renderer = ImageRenderer(content: MonthlyRecapShareCard(recap: recap, photos: photos, childName: familyProfile.kidName))
        renderer.scale = UIScreen.main.scale
        if let uiImage = renderer.uiImage {
            shareImage = Image(uiImage: uiImage)
        }
    }
}

/// Rendered by `ImageRenderer` into the image shared from `MonthlyRecapView`.
/// Uses a fixed light background so the shared image reads the same
/// regardless of the device's appearance setting.
private struct MonthlyRecapShareCard: View {
    var recap: JackMonthlyRecap
    var photos: MilestonePhotoStore
    var childName: String

    private let columns = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(recap.title(childName: childName))
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(.black)
                Text(recap.dateRangeText)
                    .font(.subheadline)
                    .foregroundStyle(.gray)
            }

            if !recap.photoItems.isEmpty {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(recap.photoItems.prefix(6)) { item in
                        if let image = photos.thumbnail(for: item.key) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 104, height: 104)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }

            if !recap.milestones.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Milestones")
                        .font(.headline)
                        .foregroundStyle(.black)
                    ForEach(recap.milestones.prefix(5)) { milestone in
                        Text("• \(milestone.value)")
                            .font(.subheadline)
                            .foregroundStyle(.black)
                    }
                }
            }

            if !recap.memories.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Firsts & memories")
                        .font(.headline)
                        .foregroundStyle(.black)
                    ForEach(recap.memories.prefix(5)) { memory in
                        Text("• \(memory.title)")
                            .font(.subheadline)
                            .foregroundStyle(.black)
                    }
                }
            }

            if !recap.averages.isEmpty {
                HStack(spacing: 18) {
                    if let feeds = recap.averages.feedsPerDayText {
                        shareStat("Feeds", feeds)
                    }
                    if let milk = recap.averages.milkPerDayText {
                        shareStat("Milk", milk)
                    }
                    if let sleep = recap.averages.sleepPerDayText {
                        shareStat("Sleep", sleep)
                    }
                    if let diapers = recap.averages.diapersPerDayText {
                        shareStat("Diapers", diapers)
                    }
                }
            }
        }
        .padding(24)
        .frame(width: 360, alignment: .leading)
        .background(Color.white)
    }

    private func shareStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.black)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.gray)
        }
    }
}
