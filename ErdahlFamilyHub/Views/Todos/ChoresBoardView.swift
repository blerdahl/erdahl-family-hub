import SwiftUI

/// Chores grouped by family member, shown when the To-Dos tab is on the
/// Chores pane. Alternating chores sit with whoever is up now. Adding a
/// chore from a section prefills that person.
struct ChoresBoardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(ReminderStore.self) private var reminders
    @Environment(FamilyProfileStore.self) private var familyProfile

    var search: String
    @Binding var choreEditor: ChoreDraft?

    @State private var expandedCompleted: Set<String> = []
    @State private var pendingUndo: QuickLogUndo?
    /// Ticks once a minute while the board is on screen so "due today"
    /// chores turn overdue at midnight without another change to redraw.
    @State private var clock = Date()

    private var adults: [FamilyAdultProfile] {
        familyProfile.profile?.adults ?? []
    }

    private var kids: [FamilyKidProfile] {
        familyProfile.profile?.kids ?? []
    }

    private var groups: [ChoreBoardGroup] {
        ChoreBoard.groups(
            items: reminders.houseItems,
            adults: adults,
            kids: kids,
            search: search,
            now: clock
        )
    }

    /// While searching, only people with a matching chore are shown,
    /// rather than every other section reading "Nothing assigned".
    private var shownGroups: [ChoreBoardGroup] {
        let all = groups
        guard !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return all }
        return all.filter { !$0.open.isEmpty || !$0.completed.isEmpty }
    }

    var body: some View {
        List {
            SageCompactHero(headline: "Chores by person")
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

            if shownGroups.isEmpty {
                Text("No chores match “\(search)”")
                    .font(.subheadline)
                    .foregroundStyle(HubColor.textSecondary)
                    .padding(.leading, 10)
                    .frame(minHeight: 44)
                    .sageListRow()
            }
            ForEach(shownGroups) { group in
                Section {
                    groupRows(group)
                } header: {
                    groupHeader(group)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(14)
        .hubIPadListInsets()
        .sageTabBarClearance()
        .hubCanvas()
        .hubReadableWidth()
        .accessibilityIdentifier("chores.board")
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                clock = Date()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let pendingUndo {
                SageUndoToast(undo: pendingUndo, onUndo: undoToggle)
                    .hubAnimation(Motion.standard, value: pendingUndo.id, fadeWhenReduced: true)
            }
        }
    }

    @ViewBuilder
    private func groupRows(_ group: ChoreBoardGroup) -> some View {
        if group.open.isEmpty && group.completed.isEmpty {
            HStack(spacing: 8) {
                Text("Nothing assigned")
                    .font(.subheadline)
                    .foregroundStyle(HubColor.textSecondary)
                Spacer(minLength: 8)
                Button {
                    addChore(in: group)
                } label: {
                    Label("Add chore", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(HubColor.sage)
                .accessibilityLabel("Add chore for \(group.name)")
            }
            .padding(.leading, 10)
            .sageListRow()
        } else {
            ForEach(group.open) { item in
                choreRow(item)
            }
            if !group.completed.isEmpty {
                completedToggle(group)
                if expandedCompleted.contains(group.id) {
                    ForEach(group.completed) { item in
                        choreRow(item)
                    }
                }
            }
        }
    }

    private func groupHeader(_ group: ChoreBoardGroup) -> some View {
        let icon: String
        if group.owner == .unassigned {
            icon = "person.2.fill"
        } else if isKid(group.owner) {
            icon = "star.fill"
        } else {
            icon = "person.fill"
        }
        let iconTint: Color = group.needsAttention ? HubColor.amber : HubColor.sage
        let statusTint: Color
        if group.needsAttention {
            statusTint = HubColor.amber
        } else if group.allCaughtUp {
            statusTint = HubColor.sage
        } else {
            statusTint = HubColor.muted
        }
        let openCount: Int? = group.openCount > 0 ? group.openCount : nil
        return SageListSectionHeader(
            systemImage: icon,
            title: group.name,
            count: openCount,
            tint: iconTint,
            subtitle: groupStatus(group),
            subtitleTint: statusTint
        ) {
            Button {
                addChore(in: group)
            } label: {
                SageCircleIconLabel(systemImage: "plus", tint: HubColor.sage)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add chore for \(group.name)")
        }
        .accessibilityIdentifier("chores.group.\(group.id)")
    }

    /// Overdue (amber) or caught up (sage); the open count is the badge.
    private func groupStatus(_ group: ChoreBoardGroup) -> String? {
        if group.needsAttention { return "\(group.overdueCount) overdue" }
        if group.allCaughtUp { return "All caught up" }
        return nil
    }

    private func completedToggle(_ group: ChoreBoardGroup) -> some View {
        let expanded = expandedCompleted.contains(group.id)
        return Button {
            hubWithAnimation(Motion.standard, reduceMotion: reduceMotion) {
                if expanded {
                    expandedCompleted.remove(group.id)
                } else {
                    expandedCompleted.insert(group.id)
                }
            }
        } label: {
            HStack(spacing: 10) {
                SageRowIcon(systemImage: "checkmark", tint: HubColor.sage, size: 26)
                Text("Completed")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HubColor.ink)
                Spacer()
                SageCountBadge(count: group.completed.count)
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HubColor.textTertiary)
            }
            .padding(.leading, 10)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        .sageListRow()
    }

    private func choreRow(_ item: ReminderItem) -> some View {
        HStack(alignment: .center, spacing: 6) {
            CheckCircle(
                isOn: item.isCompleted,
                accessibilityLabel: item.isCompleted ? "Mark \(item.displayTitle) not done" : "Mark \(item.displayTitle) done",
                tint: HubColor.sage
            ) {
                toggle(item)
            }

            Button {
                choreEditor = ChoreDraft(item: item)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.displayTitle)
                        .font(.body.weight(.semibold))
                        .strikethrough(item.isCompleted, color: .secondary)
                        .foregroundStyle(item.isCompleted ? HubColor.textSecondary : HubColor.ink)
                        .multilineTextAlignment(.leading)
                    meta(item)
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sageSeparatorAligned()

            assignMenu(item)
        }
        .sageListRow()
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                toggle(item)
            } label: {
                Label(item.isCompleted ? "Not Done" : "Done", systemImage: "checkmark")
            }
            .tint(HubColor.sage)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                remove(item)
            } label: {
                Label("Delete", systemImage: "trash")
            }
            Button {
                choreEditor = ChoreDraft(item: item)
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            .tint(Color("HubHoney"))
        }
        .contextMenu {
            Button("Edit", systemImage: "pencil") { choreEditor = ChoreDraft(item: item) }
            assignMenuButtons(item)
            Button("Delete", systemImage: "trash", role: .destructive) { remove(item) }
        }
        .transition(Motion.listItem(reduceMotion))
    }

    @ViewBuilder
    private func meta(_ item: ReminderItem) -> some View {
        HStack(spacing: 6) {
            if let summary = item.choreFrequency?.summary {
                Image(systemName: "repeat")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Repeats")
                Text(summary)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            if ChoreTag.alternates(in: item.notes) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Alternates")
            }
            if let due = item.dueDescription {
                dueChip(due, item: item)
            }
            if let kidID = item.kidID, let kid = kids.first(where: { $0.id == kidID }) {
                HStack(spacing: 3) {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(HubColor.amber)
                    if item.starValue > 1 {
                        Text("\(item.starValue)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(HubColor.amber)
                    }
                    // Only name the kid when an adult is also assigned, so
                    // the star credit is visible in the adult's section.
                    if item.assignee != nil {
                        Text(kid.name)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityLabel(item.starValue == 1 ? "Earns a star for \(kid.name)" : "Earns \(item.starValue) stars for \(kid.name)")
            }
        }
    }

    @ViewBuilder
    private func dueChip(_ text: String, item: ReminderItem) -> some View {
        if item.isOverdue || (item.dueDate.map { Calendar.current.isDateInToday($0) } == true) {
            Text(text)
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(dueColor(item).opacity(0.16), in: Capsule())
                .foregroundStyle(dueColor(item).readableOnLight(scheme: colorScheme))
        } else {
            Text(text)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    private func dueColor(_ item: ReminderItem) -> Color {
        if item.isOverdue { return HubColor.amber }
        if let due = item.dueDate, Calendar.current.isDateInToday(due) { return HubColor.sage }
        return .secondary
    }

    private func assignMenu(_ item: ReminderItem) -> some View {
        Menu {
            assignMenuButtons(item)
        } label: {
            SageCircleIconLabel(systemImage: "person.crop.circle", tint: HubColor.sage)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Assign \(item.displayTitle)")
    }

    @ViewBuilder
    private func assignMenuButtons(_ item: ReminderItem) -> some View {
        ForEach(adults) { adult in
            Button("Assign to \(adult.name)") {
                assign(item, to: .adult(HouseholdPerson(adultID: adult.id)))
            }
        }
        ForEach(kids) { kid in
            Button("Assign to \(kid.name)") {
                assign(item, to: .kid(id: kid.id))
            }
        }
        Button("Anyone") {
            assign(item, to: .unassigned)
        }
    }

    private func isKid(_ owner: ChoreBoardOwner) -> Bool {
        if case .kid = owner { return true }
        return false
    }

    private func addChore(in group: ChoreBoardGroup) {
        choreEditor = ChoreBoard.prefilledDraft(for: group.owner)
    }

    private func assign(_ item: ReminderItem, to target: ChoreResponsibility) {
        Task {
            do { try await reminders.setChoreResponsibility(target, id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func toggle(_ item: ReminderItem) {
        Haptics.tap()
        // Same as the To-Dos tab: completing a repeating chore always
        // records this occurrence (and awards stars when a kid is credited).
        // A completed occurrence can be unchecked to take the stars back.
        let newValue = item.isCompleted ? false : true
        Task {
            do {
                try await reminders.setCompleted(newValue, id: item.id)
            } catch {
                reminders.report(error)
            }
        }
        guard newValue, !item.isCompleted else { return }
        beginUndo(message: "Checked off \(item.displayTitle)") {
            do { try await reminders.setCompleted(false, id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func remove(_ item: ReminderItem) {
        Task {
            do { try await reminders.delete(id: item.id) }
            catch { reminders.report(error) }
        }
    }

    private func beginUndo(message: String, revert: @escaping () async -> Void) {
        let undo = QuickLogUndo(message: message, revert: revert)
        pendingUndo = undo
        Task {
            try? await Task.sleep(for: .seconds(4))
            if pendingUndo?.id == undo.id {
                pendingUndo = nil
            }
        }
    }

    private func undoToggle() {
        guard let pendingUndo else { return }
        self.pendingUndo = nil
        Task { await pendingUndo.revert() }
    }
}

/// To-Dos / Chores switch pinned at the top of the To-Dos tab. Chores is a
/// pane here rather than its own tab so the tab bar stays uncrowded.
struct TodosPanePicker: View {
    @Environment(\.hubIPadWide) private var iPadWide
    @Binding var showsChores: Bool
    var choresOpenCount: Int

    // A Sage segmented control rather than two loose system-blue pills
    // (TestFlight 29901 feedback).
    var body: some View {
        SageSegmentedControl(
            segments: [
                SageSegment(value: false, title: "To-Dos", accessibilityIdentifier: "todos.pane.todos"),
                SageSegment(value: true, title: "Chores", badge: choresOpenCount, accessibilityIdentifier: "todos.pane.chores")
            ],
            selection: $showsChores
        )
        .padding(.horizontal, iPadWide ? HubIPadMetrics.listPadding : 16)
        .padding(.top, 8)
        .padding(.bottom, showsChores ? 10 : 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("todos.pane")
        .accessibilityLabel("To-Dos or Chores")
    }
}

#Preview("Chores board") {
    ChoresBoardView(search: "", choreEditor: .constant(nil))
        .hubPreview()
}
