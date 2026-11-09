import SwiftUI

/// Schedule's smart-add: type one line of plain English ("Dentist tomorrow
/// at 3pm") and BrightDoor pulls out the title and the date/time with
/// `EventQuickEntryParser`, then hands off to the normal event editor so
/// the family confirms (and can adjust) before anything is actually added.
struct SmartEventEntrySheet: View {
    @Environment(\.dismiss) private var dismiss

    var calendarID: String
    var onContinue: (EventDraft) -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("e.g. Dentist tomorrow at 3pm", text: $text, axis: .vertical)
                        .lineLimit(1...3)
                        .focused($focused)
                        .submitLabel(.continue)
                        .onSubmit(continueTapped)
                } footer: {
                    Text("Say what and when — BrightDoor finds the date and time. You’ll confirm before it’s added.")
                }
                if let entry {
                    Section {
                        LabeledContent("Title", value: entry.title.isEmpty ? "Untitled" : entry.title)
                        LabeledContent("When", value: previewDateText(entry))
                    } header: {
                        SageSectionHeader("Preview", systemImage: "sparkles")
                    }
                }
            }
            .hubCanvas()
            .navigationTitle("Smart Add")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Continue", action: continueTapped)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium])
    }

    private var entry: EventQuickEntry? {
        EventQuickEntryParser.parse(text)
    }

    private func previewDateText(_ entry: EventQuickEntry) -> String {
        entry.hasTime
            ? entry.start.formatted(date: .abbreviated, time: .shortened)
            : entry.start.formatted(date: .abbreviated, time: .omitted)
    }

    private func continueTapped() {
        guard let entry else { return }
        let start = entry.start
        let end = Calendar.current.date(byAdding: .hour, value: 1, to: start) ?? start.addingTimeInterval(3600)
        let draft = EventDraft(
            id: nil,
            occurrenceStart: start,
            title: entry.title.isEmpty ? "Untitled" : entry.title,
            location: "",
            notes: "",
            start: start,
            end: end,
            isAllDay: false,
            calendarID: calendarID,
            isRecurring: false
        )
        onContinue(draft)
    }
}

#Preview("Smart Add") {
    SmartEventEntrySheet(calendarID: "") { _ in }
        .hubPreview()
}
