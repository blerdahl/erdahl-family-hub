import PhotosUI
import SwiftUI
import UIKit

/// Schedule's smart-add: type one line of plain English ("Dentist tomorrow
/// at 3pm") and BrightDoor pulls out the title and the date/time with
/// `EventQuickEntryParser`, then hands off to the normal event editor so
/// the family confirms (and can adjust) before anything is actually added.
/// A photo of a flyer works the same way — `FlyerTextReader` reads the
/// text on this phone and `FlyerEventExtractor` finds the date(s) — the
/// family still reviews and edits before anything is added.
struct SmartEventEntrySheet: View {
    @Environment(\.dismiss) private var dismiss

    var calendarID: String
    var onContinue: (EventDraft) -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    @State private var showingCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var isScanning = false
    @State private var scanStatus: String?
    @State private var flyerCandidates: [FlyerEventExtractor.Candidate] = []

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
                        LabeledContent("When", value: previewDateText(entry.start, hasTime: entry.hasTime))
                    } header: {
                        SageSectionHeader("Preview", systemImage: "sparkles")
                    }
                }

                scanSection

                if isScanning {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Reading flyer…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if let scanStatus {
                    Section {
                        Text(scanStatus)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                if !flyerCandidates.isEmpty {
                    Section {
                        ForEach(flyerCandidates) { candidate in
                            Button {
                                useCandidate(candidate)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(candidate.title.isEmpty ? "Untitled" : candidate.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(HubColor.ink)
                                    Text(previewDateText(candidate.start, hasTime: candidate.hasTime))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if !candidate.location.isEmpty {
                                        Text(candidate.location)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    } header: {
                        SageSectionHeader(
                            flyerCandidates.count > 1 ? "Pick a date" : "Found on the flyer",
                            systemImage: "calendar"
                        )
                    } footer: {
                        Text("Tap one to review it before it’s added.")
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
        .presentationDetents([.medium, .large])
        .fullScreenCover(isPresented: $showingCamera) {
            CameraPicker(isPresented: $showingCamera) { image in
                Task { await scan(image) }
            }
            .ignoresSafeArea()
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task { await loadAndScan(item) }
        }
    }

    private var scanSection: some View {
        Section {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button {
                    showingCamera = true
                } label: {
                    Label("Take a Photo of a Flyer", systemImage: "camera")
                }
                .disabled(isScanning)
            }
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label("Choose a Flyer Photo", systemImage: "photo")
            }
            .disabled(isScanning)
        } header: {
            SageSectionHeader("Scan a Flyer", systemImage: "doc.text.viewfinder")
        } footer: {
            Text("Read on this phone. Nothing is saved until you choose a date below.")
        }
    }

    private var entry: EventQuickEntry? {
        EventQuickEntryParser.parse(text)
    }

    private func previewDateText(_ date: Date, hasTime: Bool) -> String {
        hasTime
            ? date.formatted(date: .abbreviated, time: .shortened)
            : date.formatted(date: .abbreviated, time: .omitted)
    }

    private func continueTapped() {
        guard let entry else { return }
        onContinue(makeDraft(title: entry.title, location: "", start: entry.start))
    }

    private func useCandidate(_ candidate: FlyerEventExtractor.Candidate) {
        onContinue(makeDraft(title: candidate.title, location: candidate.location, start: candidate.start))
    }

    private func makeDraft(title: String, location: String, start: Date) -> EventDraft {
        let end = Calendar.current.date(byAdding: .hour, value: 1, to: start) ?? start.addingTimeInterval(3600)
        return EventDraft(
            id: nil,
            occurrenceStart: start,
            title: title.isEmpty ? "Untitled" : title,
            location: location,
            notes: "",
            start: start,
            end: end,
            isAllDay: false,
            calendarID: calendarID,
            isRecurring: false
        )
    }

    private func loadAndScan(_ item: PhotosPickerItem) async {
        scanStatus = nil
        flyerCandidates = []
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            scanStatus = "That photo couldn’t be read. Try another one."
            return
        }
        await scan(image)
    }

    private func scan(_ image: UIImage) async {
        isScanning = true
        scanStatus = nil
        flyerCandidates = []
        defer { isScanning = false }
        guard let lines = try? FlyerTextReader.read(image) else {
            scanStatus = "That photo couldn’t be read. Try another one, or type it below."
            return
        }
        let candidates = FlyerEventExtractor.candidates(from: lines)
        guard !candidates.isEmpty else {
            let joined = lines.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            if joined.isEmpty {
                scanStatus = "Didn’t find any text in that photo. Try a clearer shot, or type it below."
            } else {
                text = joined
                scanStatus = "Didn’t find a date on that flyer. Edit the text below to add one."
            }
            return
        }
        flyerCandidates = candidates
    }
}

#Preview("Smart Add") {
    SmartEventEntrySheet(calendarID: "") { _ in }
        .hubPreview()
}
