import Charts
import SwiftUI

/// Weight, length, and head-circumference entries for Jack, charted against
/// WHO percentile curves for his sex (set on the family profile). General
/// guidance only, not medical advice — see the info button for the full
/// disclaimer.
struct GrowthSection: View {
    @Environment(JackGrowthStore.self) private var growth
    @Environment(JackStore.self) private var jack
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(JackVaccineStore.self) private var jackVaccines
    @Environment(ReminderStore.self) private var reminders
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(EntitlementStore.self) private var entitlements

    @State private var metric: WHOGrowthMetric = .weight
    @State private var showingAdd = false
    @State private var showingPDFPaywall = false
    @State private var pdfTarget: PDFViewerTarget?

    private var birthdate: Date { familyProfile.kidBirthday ?? jack.birthdate ?? JackInsightsData.fallbackBirthdate }

    private var childName: String { familyProfile.kidName }

    private var sex: ChildSex? { familyProfile.selectedKid?.sex }

    /// Only the selected kid's measurements, so switching the Kids tab's
    /// child picker switches this chart and list too.
    private var kidEntries: [GrowthEntry] {
        guard let kidID = familyProfile.selectedKid?.id else { return [] }
        return growth.entries(forKidID: kidID)
    }

    /// Huckleberry only tracks one baby — see `HearthNowCard`'s identical
    /// split — so only that kid's feeds/diapers merge with Huckleberry for
    /// the pediatrician PDF's feeding/diaper summary; every other kid
    /// reads purely from the native log.
    private var usesHuckleberryData: Bool {
        guard let kidID = familyProfile.selectedKid?.id else { return false }
        return jack.isSignedIn && familyProfile.isHuckleberryKid(kidID)
    }

    private var kidFeedEvents: [JackFeedEvent] {
        guard let kidID = familyProfile.selectedKid?.id else { return [] }
        return usesHuckleberryData ? jack.feedEvents : nativeLog.feedEvents(forKidID: kidID)
    }

    private var kidDiaperEvents: [JackDiaperEvent] {
        guard let kidID = familyProfile.selectedKid?.id else { return [] }
        return usesHuckleberryData ? jack.diaperEvents : nativeLog.diaperEvents(forKidID: kidID)
    }

    /// Same quick export the Kids tab's overflow menu offers, reachable
    /// here too since a pediatrician visit is exactly when this screen is
    /// already open.
    private func exportPDF() {
        guard entitlements.isUnlocked(.pediatricianPDF) else {
            showingPDFPaywall = true
            return
        }
        guard let kidID = familyProfile.selectedKid?.id else { return }
        guard let url = DataExportService.quickPediatricianPDF(
            kidID: kidID,
            period: .last30Days,
            kidName: familyProfile.kidName,
            kidBirthday: familyProfile.kidBirthday,
            kidSex: familyProfile.selectedKid?.sex,
            calendar: jack.calendar,
            now: jack.clock(),
            feeds: kidFeedEvents,
            diapers: kidDiaperEvents,
            usesHuckleberryData: usesHuckleberryData,
            growthEntries: growth.entries(forKidID: kidID),
            vaccineDoses: DataExportService.exportedVaccineDoses(from: jackVaccines.records(forKidID: kidID)),
            milestoneItems: reminders.milestoneItems,
            firstKidID: familyProfile.profile?.kids.first?.id
        ) else { return }
        pdfTarget = PDFViewerTarget(url: url, title: "Pediatrician PDF")
    }

    var body: some View {
        Section {
            if !kidEntries.isEmpty {
                growthSummaryCard
            }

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

            if let percentileNote = percentileNote(for: metric) {
                HStack(spacing: 8) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(HubColor.sectionKids)
                    Text(percentileNote)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HubColor.ink)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(HubColor.sectionKids.opacity(0.12), in: RoundedRectangle(cornerRadius: SageMetrics.tileRadius, style: .continuous))
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
            }

            Button {
                showingAdd = true
            } label: {
                Label("Log a measurement", systemImage: "plus")
            }
            .accessibilityIdentifier("growth-add")
            .listRowBackground(Color.clear)

            if kidEntries.isEmpty {
                Text("No measurements logged yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(kidEntries.reversed()) { entry in
                    entryRow(entry)
                        .listRowBackground(Color.clear)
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
                .sheet(isPresented: $showingPDFPaywall) {
                    PaywallView()
                }
                .fullScreenCover(item: $pdfTarget) { target in
                    PDFViewerSheet(target: target)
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
                    message: sex == nil
                        ? "General guidance, not medical advice. Set \(childName)’s sex in Profile to see the WHO Child Growth Standards reference curves and percentiles. Talk to \(childName)’s pediatrician about questions on growth."
                        : "General guidance, not medical advice. The shaded curves are the WHO Child Growth Standards for \(sex == .female ? "girls" : "boys"), 0–24 months, condensed to five percentiles. Talk to \(childName)’s pediatrician about questions on growth."
                )
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: exportPDF) {
                    SageToolbarIcon(systemName: "doc.richtext")
                }
                .accessibilityLabel("Export pediatrician PDF")
            }
        }
    }

    /// One sample point on a WHO percentile reference curve, precomputed so
    /// the chart body is a flat `ForEach` the type checker can handle.
    private struct GrowthCurvePoint: Identifiable {
        let id: String
        let month: Double
        let value: Double
        let series: String
        let isMedian: Bool
    }

    /// Plain-loop precomputation of the WHO percentile curves for `metric`,
    /// one `GrowthCurvePoint` per whole month per percentile. Empty when
    /// `sex` is `nil` (no reference curves to show).
    private func curvePoints(sex: ChildSex?, metric: WHOGrowthMetric) -> [GrowthCurvePoint] {
        guard let sex else { return [] }
        let maxMonth: Int = Int(WHOGrowthStandards.maxAgeMonths)
        var result: [GrowthCurvePoint] = []
        for percentile in WHOGrowthStandards.chartPercentiles {
            let series: String = percentileLabel(percentile)
            let isMedian: Bool = percentile == 50
            for month in 0...maxMonth {
                let ageMonths: Double = Double(month)
                guard let value = WHOGrowthStandards.chartValue(sex: sex, metric: metric.whoMetric, ageMonths: ageMonths, percentile: percentile) else {
                    continue
                }
                let id: String = "\(percentile)-\(month)"
                let point = GrowthCurvePoint(id: id, month: ageMonths, value: value, series: series, isMedian: isMedian)
                result.append(point)
            }
        }
        return result
    }

    @ChartContentBuilder
    private func curveMarks(_ points: [GrowthCurvePoint], metric: WHOGrowthMetric) -> some ChartContent {
        ForEach(points) { point in
            LineMark(
                x: .value("Age", point.month),
                y: .value(metric.unitLabel, point.value),
                series: .value("Series", point.series)
            )
            .foregroundStyle(by: .value("Series", point.series))
            .lineStyle(percentileLineStyle(isMedian: point.isMedian))
            .interpolationMethod(.catmullRom)
        }
    }

    @ChartContentBuilder
    private func childMarks(_ points: [GrowthChartPoint], metric: WHOGrowthMetric) -> some ChartContent {
        ForEach(points) { point in
            LineMark(
                x: .value("Age", point.ageMonths),
                y: .value(metric.unitLabel, point.value),
                series: .value("Series", childName)
            )
            .foregroundStyle(by: .value("Series", childName))
            .interpolationMethod(.catmullRom)
            PointMark(
                x: .value("Age", point.ageMonths),
                y: .value(metric.unitLabel, point.value)
            )
            .foregroundStyle(by: .value("Series", childName))
        }
    }

    private var monthAxisTicks: [Double] { [0.0, 6.0, 12.0, 18.0, 24.0] }

    private func monthAxisLabel(for value: AxisValue) -> String {
        guard let month = value.as(Double.self) else { return "" }
        return "\(Int(month))mo"
    }

    private func monthAxisMarks() -> some AxisContent {
        AxisMarks(values: monthAxisTicks) { value in
            AxisGridLine()
            AxisValueLabel {
                Text(monthAxisLabel(for: value))
            }
        }
    }

    @ViewBuilder
    private func chart(for metric: WHOGrowthMetric) -> some View {
        let points: [GrowthChartPoint] = kidEntries.compactMap { $0.chartPoint(metric: metric, birthdate: birthdate) }
        let curves: [GrowthCurvePoint] = curvePoints(sex: sex, metric: metric)
        let domain: ClosedRange<Double> = 0...WHOGrowthStandards.maxAgeMonths
        let genderWord: String = sex == .female ? "girls" : "boys"
        let accessibilityText: String = "\(metric.title) chart with WHO percentile bands for \(genderWord), 0 to 24 months"
        Chart {
            curveMarks(curves, metric: metric)
            childMarks(points, metric: metric)
        }
        .chartForegroundStyleScale(domain: colorDomain, range: colorRange)
        .chartLegend(.hidden)
        .chartXScale(domain: domain)
        .chartXAxis {
            monthAxisMarks()
        }
        .chartYAxis {
            AxisMarks(position: .leading)
        }
        .accessibilityLabel(accessibilityText)
    }

    private var colorDomain: [String] {
        var domain: [String] = [childName]
        guard sex != nil else { return domain }
        domain.append(contentsOf: ["3rd", "15th", "50th", "85th", "97th"])
        return domain
    }

    private var colorRange: [Color] {
        var range: [Color] = [HubColor.sectionKids]
        guard sex != nil else { return range }
        range.append(contentsOf: [
            Color.secondary.opacity(0.3),
            Color.secondary.opacity(0.45),
            Color.secondary.opacity(0.85),
            Color.secondary.opacity(0.45),
            Color.secondary.opacity(0.3),
        ])
        return range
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

    private func percentileLineStyle(isMedian: Bool) -> StrokeStyle {
        if isMedian {
            return StrokeStyle(lineWidth: 2)
        }
        return StrokeStyle(lineWidth: 1, dash: [4, 3])
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let sex {
                legendRow(color: Color.secondary.opacity(0.45), label: "WHO 3rd–97th percentile (\(sex == .female ? "girls" : "boys"))")
            } else {
                legendRow(color: Color.secondary.opacity(0.45), label: "Set sex in profile to see WHO percentile curves")
            }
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

    /// A plain-language percentile sentence for the latest measurement of
    /// `metric`, or a note explaining why none is shown (no sex on file,
    /// or the entry falls outside the WHO table's 0–24 month range).
    private func percentileNote(for metric: WHOGrowthMetric) -> String? {
        guard let latest = kidEntries.last(where: { metric.tableValue(for: $0) != nil }) else { return nil }
        guard sex != nil else {
            return "Set \(childName)’s sex in Profile to see percentiles."
        }
        let ageMonths = WHOGrowthStandards.ageInMonths(birthdate: birthdate, date: latest.date)
        guard ageMonths <= WHOGrowthStandards.maxAgeMonths else {
            return "WHO growth percentiles cover 0–24 months."
        }
        guard let label = latest.percentileLabel(metric: metric, sex: sex, birthdate: birthdate) else { return nil }
        let dateText = latest.date.formatted(date: .abbreviated, time: .omitted)
        return "\(childName) is in the \(label) for \(metric.title.lowercased()) (as of \(dateText))."
    }

    /// Latest entry with a value for `metric` — the same "newest entry
    /// that actually has this measurement" rule `percentileNote` uses, so
    /// the summary card and the chart's own callout never disagree.
    private func latestGrowthEntry(for metric: WHOGrowthMetric) -> GrowthEntry? {
        kidEntries.last(where: { metric.tableValue(for: $0) != nil })
    }

    private func summaryValueText(_ metric: WHOGrowthMetric) -> String? {
        guard let entry = latestGrowthEntry(for: metric) else { return nil }
        switch metric {
        case .weight: return entry.weightOunces.map(GrowthUnits.weightText(ounces:))
        case .length: return entry.lengthInches.map(GrowthUnits.lengthText(inches:))
        case .headCircumference: return entry.headCircumferenceInches.map(GrowthUnits.headCircumferenceText(inches:))
        }
    }

    private func summaryIcon(_ metric: WHOGrowthMetric) -> String {
        switch metric {
        case .weight: "scalemass.fill"
        case .length: "ruler.fill"
        case .headCircumference: "circle.dashed"
        }
    }

    private func summaryTint(_ metric: WHOGrowthMetric) -> Color {
        switch metric {
        case .weight: HubColor.sectionKids
        case .length: HubColor.amber
        case .headCircumference: HubColor.plum
        }
    }

    /// Latest weight/length/head-circumference at a glance, with
    /// percentile chips when a sex is on file — the first thing this
    /// screen shows, same spirit as every other tab's hero card.
    private var growthSummaryCard: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(WHOGrowthMetric.allCases) { metric in
                growthSummaryStat(metric)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .sageCard()
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
        .listRowBackground(Color.clear)
    }

    private func growthSummaryStat(_ metric: WHOGrowthMetric) -> some View {
        let tint = summaryTint(metric)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: summaryIcon(metric))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(tint)
                Text(metric.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HubColor.muted)
            }
            if let value = summaryValueText(metric) {
                Text(value)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(HubColor.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let percentile = latestGrowthEntry(for: metric)?.percentileLabel(metric: metric, sex: sex, birthdate: birthdate) {
                    Text(percentile)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(tint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(tint.opacity(0.14), in: Capsule())
                }
            } else {
                Text("No data")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HubColor.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func entryRow(_ entry: GrowthEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                .font(.caption.weight(.semibold))
                .foregroundStyle(HubColor.sectionKids)
            if let ounces = entry.weightOunces {
                measurementRow("Weight · \(GrowthUnits.weightText(ounces: ounces))", percentile: entry.percentileLabel(metric: .weight, sex: sex, birthdate: birthdate))
            }
            if let inches = entry.lengthInches {
                measurementRow("Length · \(GrowthUnits.lengthText(inches: inches))", percentile: entry.percentileLabel(metric: .length, sex: sex, birthdate: birthdate))
            }
            if let head = entry.headCircumferenceInches {
                measurementRow("Head · \(GrowthUnits.headCircumferenceText(inches: head))", percentile: entry.percentileLabel(metric: .headCircumference, sex: sex, birthdate: birthdate))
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
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HubColor.sectionKids.opacity(0.08), in: RoundedRectangle(cornerRadius: SageMetrics.tileRadius, style: .continuous))
    }

    private func measurementRow(_ text: String, percentile: String?) -> some View {
        HStack(spacing: 6) {
            Text(text)
                .font(.subheadline)
            if let percentile {
                Text("· \(percentile)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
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
