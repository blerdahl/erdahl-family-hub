import Charts
import SwiftUI

/// Weight, length, and head-circumference entries for Jack, charted against
/// WHO percentile curves for boys. General guidance only, not medical
/// advice — see the info button for the full disclaimer.
struct GrowthSection: View {
    @Environment(JackGrowthStore.self) private var growth
    @Environment(JackStore.self) private var jack
    @Environment(ReminderStore.self) private var reminders
    @Environment(FamilyProfileStore.self) private var familyProfile

    @State private var metric: WHOGrowthMetric = .weight
    @State private var showingAdd = false

    private var birthdate: Date { familyProfile.kidBirthday ?? jack.birthdate ?? JackInsightsData.fallbackBirthdate }

    private var childName: String { familyProfile.kidName }

    /// Only the selected kid's measurements, so switching the Kids tab's
    /// child picker switches this chart and list too.
    private var kidEntries: [GrowthEntry] {
        guard let kidID = familyProfile.selectedKid?.id else { return [] }
        return growth.entries(forKidID: kidID)
    }

    var body: some View {
        Section {
            Picker("Measurement", selection: $metric) {
                ForEach(WHOGrowthMetric.allCases) { metric in
                    Text(metric.title).tag(metric)
                }
            }
            .pickerStyle(.segmented)
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
            .listRowBackground(Color.clear)

            chart(for: metric)
                .frame(height: 220)
                .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
                .listRowBackground(Color.clear)

            legend
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)

            if let percentileText = percentileText(for: metric) {
                Text(percentileText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            Button {
                showingAdd = true
            } label: {
                Label("Log a measurement", systemImage: "plus")
            }

            if kidEntries.isEmpty {
                Text("No measurements logged yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(kidEntries.reversed()) { entry in
                    entryRow(entry)
                        .swipeActions {
                            Button(role: .destructive) {
                                Task { await growth.delete(id: entry.id) }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                }
            }

            Color.clear
                .frame(width: 0, height: 0)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .accessibilityHidden(true)
                .sheet(isPresented: $showingAdd) {
                    GrowthEntryEditorSheet()
                }
                .task {
                    await growth.fetchAll()
                }
        } header: {
            HStack {
                Text("Growth charts")
                Spacer()
                InfoButton(
                    title: "Growth charts",
                    message: "General guidance, not medical advice. The shaded curves are the WHO Child Growth Standards for boys, 0–24 months, condensed to five percentiles. Talk to \(childName)’s pediatrician about questions on growth."
                )
            }
        }
    }

    @ViewBuilder
    private func chart(for metric: WHOGrowthMetric) -> some View {
        let table = metric.table
        let points = kidEntries.compactMap { $0.chartPoint(metric: metric, birthdate: birthdate) }
        Chart {
            ForEach(WHOBoysGrowthTable.percentiles.indices, id: \.self) { index in
                ForEach(0...24, id: \.self) { month in
                    LineMark(
                        x: .value("Age", Double(month)),
                        y: .value(metric.unitLabel, table[month][index])
                    )
                }
                .foregroundStyle(by: .value("Series", percentileLabel(WHOBoysGrowthTable.percentiles[index])))
                .lineStyle(percentileLineStyle(WHOBoysGrowthTable.percentiles[index]))
                .interpolationMethod(.catmullRom)
            }

            ForEach(points) { point in
                LineMark(
                    x: .value("Age", point.ageMonths),
                    y: .value(metric.unitLabel, point.value)
                )
                PointMark(
                    x: .value("Age", point.ageMonths),
                    y: .value(metric.unitLabel, point.value)
                )
            }
            .foregroundStyle(by: .value("Series", childName))
            .interpolationMethod(.catmullRom)
        }
        .chartForegroundStyleScale([
            "3rd": Color.secondary.opacity(0.3),
            "15th": Color.secondary.opacity(0.45),
            "50th": Color.secondary.opacity(0.85),
            "85th": Color.secondary.opacity(0.45),
            "97th": Color.secondary.opacity(0.3),
            childName: HubColor.sectionKids
        ])
        .chartLegend(.hidden)
        .chartXScale(domain: 0...WHOGrowthCurve.maxAgeMonths)
        .chartXAxis {
            AxisMarks(values: [0.0, 6.0, 12.0, 18.0, 24.0]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let month = value.as(Double.self) {
                        Text("\(Int(month))mo")
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading)
        }
        .accessibilityLabel("\(metric.title) chart with WHO percentile bands for boys, 0 to 24 months")
    }

    private func percentileLabel(_ percentile: Int) -> String {
        switch percentile {
        case 3: "3rd"
        case 15: "15th"
        case 50: "50th"
        case 85: "85th"
        case 97: "97th"
        default: "\(percentile)th"
        }
    }

    private func percentileLineStyle(_ percentile: Int) -> StrokeStyle {
        percentile == 50
            ? StrokeStyle(lineWidth: 2)
            : StrokeStyle(lineWidth: 1, dash: [4, 3])
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            legendRow(color: Color.secondary.opacity(0.45), label: "WHO 3rd–97th percentile (boys)")
            legendRow(color: HubColor.sectionKids, label: childName)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private func legendRow(color: Color, label: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label)
        }
    }

    private func percentileText(for metric: WHOGrowthMetric) -> String? {
        guard let latest = kidEntries.last(where: { metric.tableValue(for: $0) != nil }),
              let value = metric.tableValue(for: latest) else {
            return nil
        }
        let ageMonths = WHOGrowthCurve.ageInMonths(birthdate: birthdate, date: latest.date)
        guard let rank = WHOGrowthCurve.percentileRank(metric.table, ageMonths: ageMonths, value: value) else {
            return nil
        }
        let dateText = latest.date.formatted(date: .abbreviated, time: .omitted)
        return "\(childName) is tracking around the \(Self.ordinal(Int(rank.rounded()))) percentile for \(metric.title.lowercased()) (as of \(dateText))."
    }

    private static func ordinal(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)th"
    }

    private func entryRow(_ entry: GrowthEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                .font(.caption.weight(.semibold))
                .foregroundStyle(HubColor.sectionKids)
            if let ounces = entry.weightOunces {
                Text("Weight · \(GrowthUnits.weightText(ounces: ounces))")
                    .font(.subheadline)
            }
            if let inches = entry.lengthInches {
                Text("Length · \(GrowthUnits.lengthText(inches: inches))")
                    .font(.subheadline)
            }
            if let head = entry.headCircumferenceInches {
                Text("Head · \(GrowthUnits.headCircumferenceText(inches: head))")
                    .font(.subheadline)
            }
            if let linkedTitle = linkedVisitTitle(entry) {
                Text("Linked to \(linkedTitle)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let note = entry.note.nilIfBlank {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func linkedVisitTitle(_ entry: GrowthEntry) -> String? {
        guard let linkedID = entry.linkedMilestoneID, let kidID = familyProfile.selectedKid?.id else { return nil }
        return MilestoneNote.entries(from: reminders.milestoneItems, forKidID: kidID, firstKidID: familyProfile.profile?.kids.first?.id, calendar: jack.calendar)
            .first { $0.id == linkedID }?
            .value
            .nilIfBlank
    }
}

struct GrowthEntryEditorSheet: View {
    @Environment(JackGrowthStore.self) private var growth
    @Environment(JackStore.self) private var jack
    @Environment(ReminderStore.self) private var reminders
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dismiss) private var dismiss

    @State private var date = Date()
    @State private var pounds = ""
    @State private var ounces = ""
    @State private var lengthInches = ""
    @State private var headInches = ""
    @State private var note = ""
    @State private var linkedMilestoneID: String?
    @State private var isSaving = false

    private var matchingVisits: [MilestoneEntry] {
        guard let kidID = familyProfile.selectedKid?.id else { return [] }
        return MilestoneNote.entries(from: reminders.milestoneItems, forKidID: kidID, firstKidID: familyProfile.profile?.kids.first?.id, calendar: jack.calendar)
            .filter { $0.kind == .doctor && jack.calendar.isDate($0.date, inSameDayAs: date) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }

                Section {
                    HStack {
                        TextField("lb", text: $pounds)
                            .keyboardType(.numberPad)
                        TextField("oz", text: $ounces)
                            .keyboardType(.decimalPad)
                    }
                } header: {
                    Text("Weight")
                } footer: {
                    Text("Leave blank to skip. 1 lb = 16 oz.")
                }

                Section("Length (in)") {
                    TextField("Inches", text: $lengthInches)
                        .keyboardType(.decimalPad)
                }

                Section("Head circumference (in)") {
                    TextField("Inches", text: $headInches)
                        .keyboardType(.decimalPad)
                }

                if !matchingVisits.isEmpty {
                    Section("Doctor visit") {
                        Picker("Link to visit", selection: $linkedMilestoneID) {
                            Text("None").tag(String?.none)
                            ForEach(matchingVisits) { visit in
                                Text(visit.value.isEmpty ? "Doctor visit" : visit.value).tag(Optional(visit.id))
                            }
                        }
                    }
                }

                Section {
                    TextField("Note", text: $note, axis: .vertical)
                        .lineLimit(2...4)
                }
            }
            .hubCanvas()
            .navigationTitle("Log Measurement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!hasAnyValue || isSaving)
                }
            }
            .onChange(of: date) { _, _ in
                if let linkedMilestoneID, !matchingVisits.contains(where: { $0.id == linkedMilestoneID }) {
                    self.linkedMilestoneID = nil
                }
            }
        }
    }

    private var weightOunces: Double? {
        let lb = Double(pounds) ?? 0
        let oz = Double(ounces) ?? 0
        guard lb > 0 || oz > 0 else { return nil }
        return lb * 16 + oz
    }

    private var hasAnyValue: Bool {
        weightOunces != nil || Double(lengthInches) != nil || Double(headInches) != nil
    }

    private func save() {
        var entry = GrowthEntry.create(kidID: familyProfile.selectedKid?.id, date: date)
        entry.weightOunces = weightOunces
        entry.lengthInches = Double(lengthInches)
        entry.headCircumferenceInches = Double(headInches)
        entry.linkedMilestoneID = linkedMilestoneID
        entry.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        isSaving = true
        Task {
            await growth.save(entry)
            isSaving = false
            dismiss()
        }
    }
}
