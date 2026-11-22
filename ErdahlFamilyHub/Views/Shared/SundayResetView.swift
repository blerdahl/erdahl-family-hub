import SwiftUI

/// Guided weekly planning flow behind Settings > Notifications > Engagement
/// "Sunday reset": three short steps — look back at the week, plan
/// groceries, plan to-dos — then "Done" records the reset so Home stops
/// offering it for the rest of the day. Opened from the Sunday reset
/// notification, the Home prompt on Sundays, or Settings.
struct SundayResetView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(JackStore.self) private var jack
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(HubSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var step = 0
    @State private var summary: WeeklySummaryData?
    @State private var groceryText = ""
    @State private var todoText = ""
    @State private var addedGroceries: [String] = []
    @State private var addedTodos: [String] = []
    @State private var isSaving = false

    private static let stepTitles = ["Review the week", "Plan groceries", "Plan to-dos"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                progressHeader
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                ScrollView {
                    stepContent
                        .padding(16)
                        .hubReadableWidth()
                        .id(step)
                        .transition(.opacity)
                }
                footerButtons
                    .padding(16)
            }
            .hubCanvas()
            .navigationTitle("Sunday reset")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .task {
            await reminders.prepare()
            await schedule.prepare()
            summary = await WeeklySummary.load(
                reminders: reminders,
                schedule: schedule,
                jack: jack,
                adults: familyProfile.profile?.adults ?? []
            )
        }
    }

    // MARK: - Header and footer

    private var progressHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(0..<Self.stepTitles.count, id: \.self) { index in
                    Capsule()
                        .fill(index <= step ? HubColor.sage : HubColor.sage.opacity(0.2))
                        .frame(height: 5)
                }
            }
            .accessibilityHidden(true)
            Text("Step \(step + 1) of \(Self.stepTitles.count) · \(Self.stepTitles[step])")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    private var footerButtons: some View {
        HStack(spacing: 12) {
            if step > 0 {
                Button("Back") { go(to: step - 1) }
                    .buttonStyle(.sageSecondary)
            }
            if step < Self.stepTitles.count - 1 {
                Button("Next") { go(to: step + 1) }
                    .buttonStyle(.sagePrimary)
            } else {
                Button("Done") { finish() }
                    .buttonStyle(.sagePrimary)
            }
        }
    }

    private func go(to newStep: Int) {
        let clamped = min(max(newStep, 0), Self.stepTitles.count - 1)
        if reduceMotion {
            step = clamped
        } else {
            withAnimation(.easeInOut(duration: 0.2)) { step = clamped }
        }
    }

    private func finish() {
        settings.markSundayResetCompleted(Date())
        dismiss()
    }

    // MARK: - Steps

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case 0:
            reviewStep
        case 1:
            groceriesStep
        default:
            todosStep
        }
    }

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let summary {
                Text(summary.weekRangeText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 8) {
                    SageSectionHeader("This week", systemImage: "checkmark.circle")
                    reviewLine("To-dos done", value: summary.todosCompletedTotal)
                    reviewLine("Groceries checked off", value: summary.groceriesCompletedCount)
                    if let feedCount = summary.feedCountText {
                        reviewTextLine(feedCount)
                    }
                    if let sleep = summary.sleepTotalText {
                        reviewTextLine(sleep)
                    }
                    if let diapers = summary.diaperCountText {
                        reviewTextLine(diapers)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .sageCard()

                WeeklyWinsCard()

                VStack(alignment: .leading, spacing: 8) {
                    SageSectionHeader("Coming up", systemImage: "calendar")
                    if summary.upcomingEvents.isEmpty {
                        Text("Nothing on the calendar for next week yet.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(summary.upcomingEvents.prefix(6)) { event in
                            HStack {
                                Text(event.title)
                                    .font(.subheadline.weight(.semibold))
                                Spacer(minLength: 8)
                                Text(event.dayLabel)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    if summary.dueNextWeekCount > 0 {
                        Text(AskDailyBrief.pluralize(summary.dueNextWeekCount, "to-do") + " due next week")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .sageCard()
            } else {
                LoadingState(title: "Adding up the week")
            }
        }
    }

    private func reviewLine(_ title: String, value: Int) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
            Spacer()
            Text("\(value)")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(HubColor.sage)
        }
    }

    private func reviewTextLine(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.primary)
    }

    private var openGroceries: [ReminderItem] {
        reminders.groceryItems.filter { !$0.isCompleted }
    }

    private var groceriesStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                SageSectionHeader("Add for the week", systemImage: "cart.badge.plus")
                HStack(spacing: 8) {
                    TextField("Milk, eggs, diapers…", text: $groceryText)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.done)
                        .onSubmit { addGrocery() }
                    Button("Add") { addGrocery() }
                        .buttonStyle(.borderedProminent)
                        .tint(HubColor.sage)
                        .disabled(isSaving || groceryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ForEach(addedGroceries, id: \.self) { title in
                    Label("Added \(title)", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HubColor.sage)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sageCard()

            VStack(alignment: .leading, spacing: 8) {
                SageSectionHeader("Already on the list", systemImage: "list.bullet")
                if openGroceries.isEmpty {
                    Text("The Groceries list is empty.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(openGroceries.prefix(12)) { item in
                        Text(item.displayTitle)
                            .font(.subheadline)
                    }
                    if openGroceries.count > 12 {
                        Text("and \(openGroceries.count - 12) more")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sageCard()
        }
    }

    private var todosStep: some View {
        let groups = SundayReset.planningTodos(reminders.todos, now: Date(), calendar: .current)
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                SageSectionHeader("Add a to-do", systemImage: "plus.circle")
                HStack(spacing: 8) {
                    TextField("Something for this week", text: $todoText)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.done)
                        .onSubmit { addTodo() }
                    Button("Add") { addTodo() }
                        .buttonStyle(.borderedProminent)
                        .tint(HubColor.sage)
                        .disabled(isSaving || todoText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ForEach(addedTodos, id: \.self) { title in
                    Label("Added \(title)", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HubColor.sage)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sageCard()

            if !groups.overdue.isEmpty {
                todoGroup(title: "Still open", systemImage: "exclamationmark.circle", items: groups.overdue, tint: HubColor.amber)
            }
            todoGroup(title: "Due in the next week", systemImage: "calendar", items: groups.upcoming, tint: HubColor.sage)
        }
    }

    private func todoGroup(title: String, systemImage: String, items: [ReminderItem], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SageSectionHeader(title, systemImage: systemImage)
            if items.isEmpty {
                Text("Nothing due yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(items.prefix(10)) { item in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(tint)
                            .frame(width: 6, height: 6)
                        Text(item.displayTitle)
                            .font(.subheadline)
                        Spacer(minLength: 8)
                        if let due = item.dueDate {
                            Text(due.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sageCard()
    }

    // MARK: - Actions

    private func addGrocery() {
        let title = groceryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !isSaving else { return }
        isSaving = true
        Task {
            do {
                try await reminders.addGrocery(title: title)
                addedGroceries.append(title)
                groceryText = ""
            } catch {
                reminders.report(error)
            }
            isSaving = false
        }
    }

    private func addTodo() {
        let title = todoText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !isSaving else { return }
        isSaving = true
        var draft = TodoDraft.create(bucket: .house)
        draft.title = title
        Task {
            do {
                _ = try await reminders.saveTodo(draft)
                addedTodos.append(title)
                todoText = ""
            } catch {
                reminders.report(error)
            }
            isSaving = false
        }
    }
}

#Preview("Sunday reset") {
    SundayResetView()
        .hubPreview()
}
