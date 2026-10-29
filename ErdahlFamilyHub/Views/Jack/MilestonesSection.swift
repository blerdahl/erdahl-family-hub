import Charts
import SwiftUI

struct MilestonesSection: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(HubSettings.self) private var settings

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
                }
        } header: {
            Text("Milestones")
        } footer: {
            Text(footerText)
        }
    }

    @ViewBuilder
    private var milestoneRows: some View {
        if reminders.access != .granted {
            Text("Milestones are saved in Reminders so both phones can see them. Allow Reminders access to log one.")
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
                Text("Pounds. A weight in kilograms or grams is converted. 8 lb 6 oz counts as 8.375 lb.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button {
                showingAdd = true
            } label: {
                Label("Log a milestone", systemImage: "plus")
            }
            .disabled(reminders.resolvedMilestones?.allowsModifications != true)
            if entries.isEmpty {
                Text("Nothing logged yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(entry.kind.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                            Spacer()
                            Text(entry.dateLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(entry.value.isEmpty ? entry.kind.title : entry.value)
                            .font(.body.weight(.semibold))
                        if let note = entry.note.nilIfBlank {
                            Text(note)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                    .swipeActions {
                        Button(role: .destructive) {
                            remove(entry)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    private var footerText: String {
        if reminders.resolvedMilestones == nil {
            return "Weight, length, head size, vaccines, firsts, and doctor visits are completed reminders on a list named \(settings.milestonesListName). Share that list in the Reminders app. A doctor visit is also added to the calendar with an alert 24 hours before."
        }
        let name = reminders.resolvedMilestones?.title ?? settings.milestonesListName
        return "Saved on “\(name)” as completed reminders. Share that list in Reminders so it shows up on the other phone. Doctor visits also go on the calendar, with an alert 24 hours before, on the calendar chosen for new events."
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
                        Text("Use lb, oz, kg, or g. 8 lb 6 oz and 3.8 kg both work. A number by itself is pounds.")
                    } else if draft.kind == .doctor {
                        Text("This also adds a calendar event with an alert 24 hours before the visit.")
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
