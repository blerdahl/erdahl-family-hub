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
            if entries.isEmpty {
                Text("Nothing logged yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(entries) { entry in
                    HStack(alignment: .top, spacing: 10) {
                        SymbolBadge(systemName: entry.kind.symbolName, tint: Color.accentColor, size: 32)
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
                                    .lineLimit(2)
                            }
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
