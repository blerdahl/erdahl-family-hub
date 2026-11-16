import Charts
import SwiftUI
import UIKit

struct MilestonesSection: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(HubSettings.self) private var settings
    @Environment(JackStore.self) private var jack
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(MilestonePhotoStore.self) private var photos
    @Environment(JackMemoryStore.self) private var memories
    @Environment(EntitlementStore.self) private var entitlements

    @State private var showingAdd = false
    @State private var infoMessage: String?
    @State private var showingPDFPaywall = false
    @State private var showingEmptyBabyBookAlert = false
    @State private var pdfTarget: PDFViewerTarget?
    @State private var shareTarget: MilestoneEntry?

    var body: some View {
        Section {
            if !entries.isEmpty {
                milestonesSummaryCard
            }
            milestoneRows
            babyBookRow
            Color.clear
                .frame(width: 0, height: 0)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .accessibilityHidden(true)
                .sheet(isPresented: $showingAdd) {
                    MilestoneEditorSheet()
                }
                .sheet(isPresented: $showingPDFPaywall) {
                    PaywallView()
                }
                .sheet(item: $shareTarget) { entry in
                    MilestoneShareSheet(entry: entry)
                }
                .fullScreenCover(item: $pdfTarget) { target in
                    PDFViewerSheet(target: target)
                }
                .alert("Baby book is empty", isPresented: $showingEmptyBabyBookAlert) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("Your baby book is empty for now — add a milestone or memory and it will appear here.")
                }
                .infoAlert($infoMessage)
                .task {
                    await reminders.prepare()
                    await schedule.prepare()
                    await photos.fetchAll()
                }
        } header: {
            HStack {
                Text("Milestones")
                Spacer()
                InfoButton(
                    title: "Milestones",
                    message: "Saved on the milestones list. Share that list so the other phone can see it. A doctor visit also goes on the calendar, with an alert a day before."
                )
            }
        }
    }

    @ViewBuilder
    private var milestoneRows: some View {
        if reminders.access != .granted {
            Text("Allow Reminders to log one.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Allow Reminders Access") {
                Task { await reminders.prepare() }
            }
        } else if !reminders.hasLoaded {
            ProgressView()
        } else if reminders.resolvedMilestones == nil {
            Button("Create “\(settings.milestonesListName)”") {
                createList()
            }
        } else {
            if weightPoints.isEmpty {
                Text("Log a weight to see the chart.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            } else {
                weightChart(weightPoints)
                    .frame(height: 180)
                    .listRowBackground(Color.clear)
                Text("Pounds")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            Button {
                showingAdd = true
            } label: {
                Label("Log a milestone", systemImage: "plus")
            }
            .accessibilityIdentifier("milestones-add")
            .disabled(reminders.resolvedMilestones?.allowsModifications != true)
            .listRowBackground(Color.clear)
            if !hasBirthday {
                MissingBirthdayPrompt(kidName: familyProfile.kidName)
                    .listRowBackground(Color.clear)
            }
            if entries.isEmpty && upcomingItems.isEmpty {
                Text("Nothing logged yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    MilestoneTimelineRow(
                        isFirst: index == 0,
                        isLast: index == entries.count - 1 && upcomingItems.isEmpty,
                        systemName: entry.kind.symbolName,
                        tint: HubColor.sectionKids,
                        dimmed: false
                    ) {
                        achievedContent(entry)
                    }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .swipeActions {
                        Button(role: .destructive) {
                            remove(entry)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                    .swipeActions(edge: .leading) {
                        Button {
                            shareTarget = entry
                        } label: {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .tint(HubColor.sage)
                    }
                    .contextMenu {
                        Button("Share card", systemImage: "square.and.arrow.up") {
                            shareTarget = entry
                        }
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            remove(entry)
                        }
                    }
                }
                ForEach(Array(upcomingItems.enumerated()), id: \.element) { index, item in
                    MilestoneTimelineRow(
                        isFirst: entries.isEmpty && index == 0,
                        isLast: index == upcomingItems.count - 1,
                        systemName: item.domain.symbolName,
                        tint: .secondary,
                        dimmed: true
                    ) {
                        upcomingContent(item)
                    }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }
        }
    }

    /// A modest row to the same keepsake PDF `SettingsKidsTrackingView`'s
    /// "Baby Book PDF" row builds, reachable here too since this is the
    /// milestones a baby book is made from.
    private var babyBookRow: some View {
        Button {
            exportBabyBookPDF()
        } label: {
            if entitlements.isUnlocked(.babyBookPDF) {
                SageLabel("Baby Book PDF", systemImage: "book.closed.fill", tint: HubColor.clay)
            } else {
                SageLabel("Baby Book PDF", systemImage: "lock.fill", tint: HubColor.amber)
            }
        }
        .accessibilityIdentifier("milestones-babybook-pdf")
        .listRowBackground(Color.clear)
    }

    private func exportBabyBookPDF() {
        guard entitlements.isUnlocked(.babyBookPDF) else {
            showingPDFPaywall = true
            return
        }
        guard let kidID = familyProfile.selectedKid?.id else { return }
        let book = BabyBookBuilder.make(
            kidName: familyProfile.kidName,
            birthday: familyProfile.kidBirthday,
            milestones: entries,
            memories: memories.entries(forKidID: kidID),
            hasPhoto: photos.hasPhoto,
            now: jack.clock(),
            calendar: jack.calendar
        )
        guard !book.isEmpty else {
            showingEmptyBabyBookAlert = true
            return
        }
        guard let url = DataExportService.writeBabyBookPDF(book: book, thumbnail: photos.thumbnail) else { return }
        pdfTarget = PDFViewerTarget(url: url, title: "Baby Book PDF")
    }

    /// Count + most recent, so the screen opens with a glanceable summary
    /// instead of jumping straight to a plain chart/list.
    private var milestonesSummaryCard: some View {
        HStack(spacing: 12) {
            SymbolBadge(systemName: "star.fill", tint: Color("HubHoney"), size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(milestonesCountLabel)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(HubColor.ink)
                if let latest = entries.max(by: { $0.date < $1.date }) {
                    Text("Latest: \(latest.value.nilIfBlank ?? latest.kind.title) · \(ageAtMilestoneLabel(for: latest))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .sageCard()
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .listRowBackground(Color.clear)
    }

    private var milestonesCountLabel: String {
        entries.count == 1 ? "1 milestone" : "\(entries.count) milestones"
    }

    private func achievedContent(_ entry: MilestoneEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(entry.kind.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HubColor.sectionKids)
                    Spacer()
                    Text(ageAtMilestoneLabel(for: entry))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(entry.value.isEmpty ? entry.kind.title : entry.value)
                    .font(.body.weight(.semibold))
                if let note = entry.note.nilIfBlank {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            JackPhotoControl(photoKey: entry.id)
        }
        .padding(.vertical, 2)
    }

    private func upcomingContent(_ item: JackMilestoneGuideItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Coming up")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(currentCheckpoint?.ageLabel ?? "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(item.text)
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private func ageAtMilestoneLabel(for entry: MilestoneEntry) -> String {
        guard let birthdate = familyProfile.kidBirthday ?? jack.birthdate,
              let ageLabel = MilestoneNote.ageLabel(from: birthdate, to: entry.date, calendar: jack.calendar) else {
            return entry.dateLabel
        }
        return "\(entry.dateLabel) · \(ageLabel)"
    }

    /// `nil` when the birthday is unknown — "Coming up" is age-based and
    /// must not run off a guessed date; `MissingBirthdayPrompt` asks for it
    /// instead.
    private var currentCheckpoint: JackMilestoneGuide.Checkpoint? {
        guard let birthdate = familyProfile.kidBirthday ?? jack.birthdate else { return nil }
        let months = JackInsightsData.ageInMonths(birthdate: birthdate, now: jack.clock(), calendar: jack.calendar)
        return JackMilestoneGuide.upcoming(forAgeInMonths: months)
    }

    private var upcomingItems: [JackMilestoneGuideItem] {
        currentCheckpoint?.items ?? []
    }

    private var hasBirthday: Bool {
        (familyProfile.kidBirthday ?? jack.birthdate) != nil
    }

    private func weightChart(_ points: [WeightPoint]) -> some View {
        let values = points.map(\.pounds)
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let padding = max((high - low) * 0.2, 0.5)
        return Chart(points) { point in
            LineMark(
                x: .value("Date", point.date),
                y: .value("Pounds", point.pounds)
            )
            .foregroundStyle(HubColor.sectionKids)
            PointMark(
                x: .value("Date", point.date),
                y: .value("Pounds", point.pounds)
            )
            .foregroundStyle(HubColor.sectionKids)
        }
        .chartYScale(domain: (low - padding)...(high + padding))
        .chartXAxis {
            AxisMarks(values: .automatic) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.month(.abbreviated).day(), centered: true)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading)
        }
        .accessibilityLabel("\(familyProfile.kidName)’s weight in pounds")
    }

    /// Only the selected kid's milestones. A milestone saved before
    /// multiple kids existed has no `Kid-ID` and is treated as the family's
    /// first kid's (see `MilestoneNote.entries(from:forKidID:firstKidID:)`).
    private var entries: [MilestoneEntry] {
        guard let kidID = familyProfile.selectedKid?.id else { return [] }
        return MilestoneNote.entries(from: reminders.milestoneItems, forKidID: kidID, firstKidID: familyProfile.profile?.kids.first?.id)
    }

    private var weightPoints: [WeightPoint] {
        MilestoneNote.weightPoints(from: entries)
    }

    private func createList() {
        do {
            let result = try reminders.provisionList(named: settings.milestonesListName)
            settings.setMilestonesList(id: result.id, name: result.name)
            infoMessage = result.info
            Task { await reminders.refresh() }
        } catch {
            reminders.report(error)
        }
    }

    private func remove(_ entry: MilestoneEntry) {
        Task {
            if let eventID = entry.eventID {
                schedule.deleteCalendarItem(id: eventID)
            }
            do {
                try await reminders.delete(id: entry.id)
            } catch {
                reminders.report(error)
            }
        }
    }
}

/// One stop on the milestones timeline: an icon circle with connecting
/// lines to the rows above and below, so a plain list reads as a vertical
/// timeline without needing a custom List implementation.
private struct MilestoneTimelineRow<Content: View>: View {
    var isFirst: Bool
    var isLast: Bool
    var systemName: String
    var tint: Color
    var dimmed: Bool
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(isFirst ? Color.clear : Color.secondary.opacity(0.25))
                    .frame(width: 2, height: 10)
                ZStack {
                    Circle()
                        .fill(dimmed ? Color.secondary.opacity(0.15) : tint.opacity(0.18))
                    Image(systemName: systemName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(dimmed ? Color.secondary : tint)
                }
                .frame(width: 32, height: 32)
                Rectangle()
                    .fill(isLast ? Color.clear : Color.secondary.opacity(0.25))
                    .frame(width: 2)
                    .frame(maxHeight: .infinity)
            }
            content
        }
    }
}

struct MilestoneEditorSheet: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dismiss) private var dismiss

    @State private var draft = MilestoneComposer.create()
    @State private var localError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Kind", selection: $draft.kind) {
                        ForEach(MilestoneKind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    TextField(draft.kind.valueLabel, text: $draft.value, prompt: Text(draft.kind.placeholder))
                    TextField("Note", text: $draft.note, axis: .vertical)
                        .lineLimit(2...4)
                } footer: {
                    if draft.kind == .weight {
                        Text("lb, oz, kg, or g.")
                    } else if draft.kind == .doctor {
                        Text("Also adds a calendar alert a day before.")
                    }
                }

                Section {
                    DatePicker(
                        draft.kind == .doctor ? "When" : "Date",
                        selection: $draft.date,
                        displayedComponents: draft.kind == .doctor ? [.date, .hourAndMinute] : [.date]
                    )
                }
            }
            .navigationTitle("Log Milestone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(draft.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert("Couldn’t save", isPresented: errorPresented) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(localError ?? "")
            }
        }
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { localError != nil },
            set: { if !$0 { localError = nil } }
        )
    }

    private func save() {
        let composer = draft
        Task {
            var eventID: String?
            var calendarWarning: String?
            if composer.kind == .doctor {
                do {
                    eventID = try schedule.addJackVisit(title: composer.value, start: composer.date, note: composer.note, childName: familyProfile.kidName)
                } catch {
                    calendarWarning = error.localizedDescription
                }
            }
            do {
                try await reminders.addMilestone(composer, eventID: eventID, kidID: familyProfile.selectedKid?.id)
                if let calendarWarning {
                    reminders.errorMessage = "Saved the milestone. The calendar event was not added. \(calendarWarning)"
                }
                dismiss()
            } catch {
                if let eventID {
                    schedule.deleteCalendarItem(id: eventID)
                }
                localError = error.localizedDescription
            }
        }
    }
}

/// Renders one milestone into a Sage-styled card with `ImageRenderer`, then
/// presents the system share sheet with the PNG — the same `ImageRenderer`
/// + `ShareLink` pattern `MonthlyRecapView` uses. The rendered content (not
/// this screen's own on-screen preview) is forced to light mode so the
/// shared image reads the same regardless of the device's appearance
/// setting.
struct MilestoneShareSheet: View {
    @Environment(JackStore.self) private var jack
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(MilestonePhotoStore.self) private var photos
    @Environment(\.dismiss) private var dismiss

    var entry: MilestoneEntry

    @State private var shareImage: Image?

    var body: some View {
        NavigationStack {
            ScrollView {
                MilestoneShareCardView(entry: entry, childName: familyProfile.kidName, ageLabel: ageLabel, photo: photos.thumbnail(for: entry.id))
                    .padding(20)
            }
            .hubCanvas()
            .navigationTitle("Share Milestone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let shareImage {
                        ShareLink(
                            item: shareImage,
                            preview: SharePreview("\(familyProfile.kidName) · \(entry.kind.title)", image: shareImage)
                        )
                    }
                }
            }
            .task {
                render()
            }
        }
    }

    private var ageLabel: String? {
        guard let birthdate = familyProfile.kidBirthday ?? jack.birthdate else { return nil }
        return MilestoneNote.ageLabel(from: birthdate, to: entry.date, calendar: jack.calendar)
    }

    private func render() {
        let card = MilestoneShareCardView(
            entry: entry,
            childName: familyProfile.kidName,
            ageLabel: ageLabel,
            photo: photos.thumbnail(for: entry.id)
        )
        .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        if let uiImage = renderer.uiImage {
            shareImage = Image(uiImage: uiImage)
        }
    }
}

/// The card itself: cream background, the BrightDoor wordmark, a serif
/// milestone title, the kid's name, age at the milestone, the date, and the
/// milestone's photo when one was logged.
struct MilestoneShareCardView: View {
    var entry: MilestoneEntry
    var childName: String
    var ageLabel: String?
    var photo: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SageBrandMark()
            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 220)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.value.nilIfBlank ?? entry.kind.title)
                    .font(.system(size: 26, weight: .bold, design: .serif))
                    .foregroundStyle(HubColor.ink)
                Text(childName)
                    .font(.headline)
                    .foregroundStyle(HubColor.sage)
                HStack(spacing: 6) {
                    if let ageLabel {
                        Text(ageLabel)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text("·")
                            .foregroundStyle(.secondary)
                    }
                    Text(entry.dateLabel)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let note = entry.note.nilIfBlank {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(HubColor.ink)
                        .padding(.top, 4)
                }
            }
        }
        .padding(24)
        .frame(width: 340, alignment: .leading)
        .background(HubColor.canvas)
    }
}

#Preview("Milestone Share") {
    MilestoneShareCardView(entry: MilestoneEntry(id: "1", kind: .first, date: Date(), includesTime: false, value: "First smile", note: "", eventID: nil, weightPounds: nil), childName: "Jack", ageLabel: "6 wks", photo: nil)
        .padding()
}
