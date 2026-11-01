import Charts
import PhotosUI
import SwiftUI
import UIKit

struct MilestonesSection: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(HubSettings.self) private var settings
    @Environment(JackStore.self) private var jack
    @Environment(MilestonePhotoStore.self) private var photos

    @State private var showingAdd = false
    @State private var infoMessage: String?

    var body: some View {
        Section {
            milestoneRows
            Color.clear
                .frame(width: 0, height: 0)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .accessibilityHidden(true)
                .sheet(isPresented: $showingAdd) {
                    MilestoneEditorSheet()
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
            } else {
                weightChart(weightPoints)
                    .frame(height: 180)
                Text("Pounds")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Button {
                showingAdd = true
            } label: {
                Label("Log a milestone", systemImage: "plus")
            }
            .disabled(reminders.resolvedMilestones?.allowsModifications != true)
            if entries.isEmpty && upcomingItems.isEmpty {
                Text("Nothing logged yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    MilestoneTimelineRow(
                        isFirst: index == 0,
                        isLast: index == entries.count - 1 && upcomingItems.isEmpty,
                        systemName: entry.kind.symbolName,
                        tint: Color.accentColor,
                        dimmed: false
                    ) {
                        achievedContent(entry)
                    }
                    .listRowSeparator(.hidden)
                    .swipeActions {
                        Button(role: .destructive) {
                            remove(entry)
                        } label: {
                            Label("Delete", systemImage: "trash")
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
                }
            }
        }
    }

    private func achievedContent(_ entry: MilestoneEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(entry.kind.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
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
            MilestonePhotoControl(milestoneID: entry.id)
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
                Text(currentCheckpoint.ageLabel)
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
        guard let birthdate = jack.birthdate,
              let ageLabel = MilestoneNote.ageLabel(from: birthdate, to: entry.date, calendar: jack.calendar) else {
            return entry.dateLabel
        }
        return "\(entry.dateLabel) · \(ageLabel)"
    }

    private var currentCheckpoint: JackMilestoneGuide.Checkpoint {
        let birthdate = jack.birthdate ?? JackInsightsData.fallbackBirthdate
        let months = JackInsightsData.ageInMonths(birthdate: birthdate, now: jack.clock(), calendar: jack.calendar)
        return JackMilestoneGuide.upcoming(forAgeInMonths: months)
    }

    private var upcomingItems: [JackMilestoneGuideItem] {
        currentCheckpoint.items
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
            .foregroundStyle(Color.accentColor)
            PointMark(
                x: .value("Date", point.date),
                y: .value("Pounds", point.pounds)
            )
            .foregroundStyle(Color.accentColor)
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
        .accessibilityLabel("Jack’s weight in pounds")
    }

    private var entries: [MilestoneEntry] {
        MilestoneNote.entries(from: reminders.milestoneItems)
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

/// Thumbnail on a milestone row that doubles as the entry point for adding,
/// replacing, or removing that milestone's photo.
private struct MilestonePhotoControl: View {
    @Environment(MilestonePhotoStore.self) private var photos
    var milestoneID: String

    @State private var showingSourceChoice = false
    @State private var showingPhotosPicker = false
    @State private var showingCamera = false
    @State private var photoItem: PhotosPickerItem?

    var body: some View {
        Button {
            showingSourceChoice = true
        } label: {
            thumbnail
        }
        .buttonStyle(.plain)
        .confirmationDialog("Milestone Photo", isPresented: $showingSourceChoice) {
            Button("Choose Photo") { showingPhotosPicker = true }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take Photo") { showingCamera = true }
            }
            if photos.hasPhoto(for: milestoneID) {
                Button("Remove Photo", role: .destructive) {
                    photos.removePhoto(for: milestoneID)
                }
            }
        }
        .photosPicker(isPresented: $showingPhotosPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    await photos.savePhoto(image, for: milestoneID)
                }
                photoItem = nil
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraPicker(isPresented: $showingCamera) { image in
                Task { await photos.savePhoto(image, for: milestoneID) }
            }
            .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let image = photos.thumbnail(for: milestoneID) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.secondary.opacity(0.12))
                .frame(width: 44, height: 44)
                .overlay {
                    Image(systemName: "camera")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
        }
    }
}

struct MilestoneEditorSheet: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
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
                    eventID = try schedule.addJackVisit(title: composer.value, start: composer.date, note: composer.note)
                } catch {
                    calendarWarning = error.localizedDescription
                }
            }
            do {
                try await reminders.addMilestone(composer, eventID: eventID)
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
