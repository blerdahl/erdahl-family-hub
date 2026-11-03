import SwiftUI

/// Entry point for native diaper logging in the Kids tab, so a diaper
/// change can be logged in BrightDoor instead of needing Huckleberry — see
/// docs/differentiation.md ("Household and baby in one app", "3 taps or
/// fewer from the Home tab"). See `FeedLogSection` for feeds and
/// `SleepLogSection` for sleep.
struct DiaperLogSection: View {
    @State private var showingAdd = false

    var body: some View {
        Section {
            Button {
                showingAdd = true
            } label: {
                Label("Log a diaper", systemImage: "plus")
            }
        }
        .sheet(isPresented: $showingAdd) {
            DiaperLogEditorSheet()
        }
    }
}

struct DiaperLogEditorSheet: View {
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(JackStore.self) private var jack
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dismiss) private var dismiss

    /// The entry being edited, if this sheet was opened on an existing log
    /// rather than to create a new one. Saving keeps its id so the edit
    /// replaces it in place; a Delete button becomes available.
    var existing: NativeLogEntry?

    @State private var kind: JackDiaperKind
    @State private var start: Date
    @State private var isSaving = false

    init(existing: NativeLogEntry? = nil) {
        self.existing = existing
        _kind = State(initialValue: existing?.diaper?.kind ?? .pee)
        _start = State(initialValue: existing?.start ?? Date())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Kind", selection: $kind) {
                        Text("Wet").tag(JackDiaperKind.pee)
                        Text("Dirty").tag(JackDiaperKind.poo)
                        Text("Both").tag(JackDiaperKind.both)
                    }
                    .pickerStyle(.segmented)
                    DatePicker("Time", selection: $start)
                }
            }
            .hubCanvas()
            .navigationTitle(existing == nil ? "Log a Diaper" : "Edit Diaper")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if existing != nil {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Delete", role: .destructive) { delete() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(isSaving)
                }
            }
        }
    }

    private func save() {
        guard let kidID = familyProfile.selectedKid?.id else { return }
        let entry = NativeLogEntry.diaper(id: existing?.id ?? UUID().uuidString, kidID: kidID, start: start, kind: kind)
        isSaving = true
        Task {
            await nativeLog.save(entry)
            jack.recomputeFromCache()
            isSaving = false
            dismiss()
        }
    }

    private func delete() {
        guard let existing else { return }
        isSaving = true
        Task {
            await nativeLog.delete(id: existing.id)
            jack.recomputeFromCache()
            isSaving = false
            dismiss()
        }
    }
}

#Preview("Log a Diaper") {
    DiaperLogEditorSheet()
        .hubPreview()
}
