import SwiftUI

struct CalendarSelectionView: View {
    @Environment(CalendarStore.self) private var schedule

    var body: some View {
        List {
            if schedule.calendars.isEmpty {
                ContentUnavailableView(
                    "No calendars yet",
                    systemImage: "calendar",
                    description: Text("Add an account, then come back.")
                )
            } else {
                Section {
                    Button("Show every calendar") {
                        schedule.includeAllCalendars()
                    }
                    Button("Hide holidays and birthdays") {
                        schedule.hideHolidayAndBirthdayCalendars()
                    }
                } footer: {
                    Text("Saved on this phone.")
                }

                ForEach(schedule.calendarGroups) { group in
                    Section(group.title) {
                        ForEach(group.calendars) { calendar in
                            Toggle(isOn: includedBinding(calendar)) {
                                HStack(alignment: .center, spacing: 10) {
                                    Circle()
                                        .fill(calendar.tint)
                                        .frame(width: 12, height: 12)
                                        .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(calendar.title)
                                        if !ScheduleCalendarPolicy.includeByDefault(calendar.selectionSnapshot) {
                                            Text("Off until you turn it on.")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        } else if !calendar.allowsModifications {
                                            Text("Read-only")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .hubCanvas()
        .navigationTitle("Calendars")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func includedBinding(_ calendar: CalendarInfo) -> Binding<Bool> {
        Binding(
            get: { schedule.includedCalendars.contains(where: { $0.id == calendar.id }) },
            set: { schedule.setCalendar(calendar.id, included: $0) }
        )
    }
}
