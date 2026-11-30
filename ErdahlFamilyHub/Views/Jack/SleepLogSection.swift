import SwiftUI

/// Entry point for native sleep logging in the Kids tab, so a nap or night
/// sleep can be timed or logged manually in BrightDoor — see
/// docs/differentiation.md ("Household and baby in one app", "3 taps or
/// fewer from the Home tab"). See `FeedLogSection` for feeds and
/// `DiaperLogSection` for diapers.
struct SleepLogSection: View {
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(JackStore.self) private var jack
    @Environment(FamilyProfileStore.self) private var familyProfile
    @State private var showingManualEntry = false
    @State private var isSaving = false

    private var activeSleep: NativeLogEntry? {
        guard let kidID = familyProfile.selectedKid?.id else { return nil }
        return nativeLog.activeSleep(forKidID: kidID)
    }

    var body: some View {
        Section {
            if let activeSleep {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Button {
                        stop(activeSleep)
                    } label: {
                        HStack {
                            Label("Stop sleep", systemImage: "stop.circle.fill")
                            Spacer()
                            Text(Self.timeText(context.date.timeIntervalSince(activeSleep.start)))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(isSaving)
            } else {
                Button {
                    start()
                } label: {
                    Label("Start sleep", systemImage: "moon.zzz.fill")
                }
                .disabled(isSaving)
            }
            Button {
                showingManualEntry = true
            } label: {
                Label("Log sleep manually", systemImage: "plus")
            }
        }
        .sheet(isPresented: $showingManualEntry) {
            SleepLogEditorSheet()
        }
    }

    private func start() {
        guard let kidID = familyProfile.selectedKid?.id else { return }
        let entry = NativeLogEntry.sleep(kidID: kidID, start: Date())
        isSaving = true
        Task {
            await nativeLog.save(entry)
            isSaving = false
        }
    }

    private func stop(_ entry: NativeLogEntry) {
        var updated = entry
        updated.sleep?.end = Date()
        isSaving = true
        Task {
            await nativeLog.save(updated)
            jack.recomputeFromCache()
            isSaving = false
        }
    }

    private static func timeText(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds).rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        guard hours > 0 else { return String(format: "%d:%02d", minutes, secs) }
        return String(format: "%d:%02d:%02d", hours, minutes, secs)
    }
}

struct SleepLogEditorSheet: View {
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(JackStore.self) private var jack
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dismiss) private var dismiss

    /// The entry being edited, if this sheet was opened on an existing log
    /// rather than to create a new one. Saving keeps its id so the edit
    /// replaces it in place; a Delete button becomes available. A still-
    /// running sleep (no end yet) defaults its end field to now, so saving
    /// also stops it.
    var existing: NativeLogEntry?

    @State private var start: Date
    @State private var end: Date
    @State private var isSaving = false

    init(existing: NativeLogEntry? = nil) {
        self.existing = existing
        _start = State(initialValue: existing?.start ?? Date().addingTimeInterval(-30 * 60))
        _end = State(initialValue: existing?.sleep?.end ?? Date())
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Start", selection: $start)
                DatePicker("End", selection: $end)
            }
            .hubCanvas()
            .navigationTitle(existing == nil ? "Log Sleep" : "Edit Sleep")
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
                        .disabled(!canSave || isSaving)
                }
            }
        }
    }

    private var canSave: Bool {
        end > start
    }

    private func save() {
        // An edit stays on the entry's own kid, whoever is selected now.
        guard let kidID = existing?.kidID ?? familyProfile.selectedKid?.id else { return }
        let entry = NativeLogEntry.sleep(id: existing?.id ?? UUID().uuidString, kidID: kidID, start: start, end: end)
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

#Preview("Log Sleep") {
    SleepLogEditorSheet()
        .hubPreview()
}
