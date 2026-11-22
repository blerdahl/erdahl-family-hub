import PhotosUI
import SwiftUI
import UIKit

/// A child's "firsts and memories" photo journal: moments worth keeping that
/// aren't tracked as milestones (no reminders list backing them). Shown as
/// a photo grid with age labels, newest first. Synced through
/// `JackMemoryStore`/`FamilySyncStore` so both phones see the same journal;
/// photos reuse `MilestonePhotoStore`.
struct MemoriesSection: View {
    @Environment(JackMemoryStore.self) private var memories
    @Environment(JackStore.self) private var jack
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(MilestonePhotoStore.self) private var photos
    @Environment(ReminderStore.self) private var reminders
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(HubSettings.self) private var settings

    @State private var showingAdd = false
    @State private var editingEntry: MemoryEntry?
    @State private var showingPDFPaywall = false
    @State private var showingEmptyBabyBookAlert = false
    @State private var pdfTarget: PDFViewerTarget?

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    private var birthdate: Date? { familyProfile.kidBirthday ?? jack.birthdate }

    private var monthlyBirthdayNotificationKey: String {
        "\(familyProfile.selectedKid?.id ?? "")-\(birthdate?.timeIntervalSince1970 ?? 0)-\(settings.memoryPromptsEnabled)"
    }

    /// Only the selected kid's memories, so switching the Kids tab's child
    /// picker switches this journal too.
    private var kidEntries: [MemoryEntry] {
        guard let kidID = familyProfile.selectedKid?.id else { return [] }
        return memories.entries(forKidID: kidID)
    }

    var body: some View {
        Section {
            MemoryPromptsCard()
            if !kidEntries.isEmpty {
                memoriesSummaryCard
            }
            if kidEntries.isEmpty {
                Text("Nothing logged yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            } else {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(kidEntries) { entry in
                        memoryTile(entry)
                    }
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
                .listRowBackground(Color.clear)
            }
            if birthdate == nil {
                MissingBirthdayPrompt(kidName: familyProfile.kidName)
                    .listRowBackground(Color.clear)
            }
            Button {
                showingAdd = true
            } label: {
                Label("Log a first", systemImage: "plus")
            }
            .listRowBackground(Color.clear)
            babyBookRow
        } header: {
            HStack {
                Text("Firsts & memories")
                Spacer()
                InfoButton(
                    title: "Firsts & memories",
                    message: "A photo journal of firsts, beyond the milestones tracker. Saved to both phones. Tap a tile to edit, or swipe it for more options."
                )
            }
        }
        .sheet(isPresented: $showingAdd) {
            MemoryEditorSheet(entry: nil)
        }
        .sheet(item: $editingEntry) { entry in
            MemoryEditorSheet(entry: entry)
        }
        .sheet(isPresented: $showingPDFPaywall) {
            PaywallView()
        }
        .fullScreenCover(item: $pdfTarget) { target in
            PDFViewerSheet(target: target)
        }
        .alert("Baby book is empty", isPresented: $showingEmptyBabyBookAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your baby book is empty for now — add a milestone or memory and it will appear here.")
        }
        .task {
            await memories.fetchAll()
            await photos.fetchAll()
            await reminders.prepare()
        }
        .task(id: monthlyBirthdayNotificationKey) {
            await MonthlyBirthdayNotifier.reschedule(
                birthDate: birthdate,
                childName: MonthlyBirthdayNotifier.childName(familyProfile.selectedKid?.name),
                enabled: settings.memoryPromptsEnabled
            )
        }
    }

    /// A modest row to the same keepsake PDF `SettingsKidsTrackingView`'s
    /// "Baby Book PDF" row builds, reachable here too since this is the
    /// memories a baby book is made from.
    private var babyBookRow: some View {
        Button {
            exportBabyBookPDF()
        } label: {
            if entitlements.isUnlocked(.babyBookPDF) {
                SageLabel("Baby Book PDF", systemImage: "book.closed.fill", tint: HubColor.clay)
            } else {
                SageLabel("Baby Book PDF", systemImage: "lock.fill", tint: HubColor.amber)
            }
        }
        .accessibilityIdentifier("memories-babybook-pdf")
        .listRowBackground(Color.clear)
    }

    private func exportBabyBookPDF() {
        guard entitlements.isUnlocked(.babyBookPDF) else {
            showingPDFPaywall = true
            return
        }
        guard let kidID = familyProfile.selectedKid?.id else { return }
        let milestones = MilestoneNote.entries(
            from: reminders.milestoneItems,
            forKidID: kidID,
            firstKidID: familyProfile.profile?.kids.first?.id
        )
        let book = BabyBookBuilder.make(
            kidName: familyProfile.kidName,
            birthday: familyProfile.kidBirthday,
            milestones: milestones,
            memories: kidEntries,
            hasPhoto: photos.hasPhoto,
            now: jack.clock(),
            calendar: jack.calendar
        )
        guard !book.isEmpty else {
            showingEmptyBabyBookAlert = true
            return
        }
        guard let url = DataExportService.writeBabyBookPDF(book: book, thumbnail: photos.thumbnail) else { return }
        pdfTarget = PDFViewerTarget(url: url, title: "Baby Book PDF")
    }

    /// Count + most recent (with its photo if it has one), so the screen
    /// opens with a glanceable summary instead of jumping straight to the
    /// grid.
    private var memoriesSummaryCard: some View {
        HStack(spacing: 12) {
            latestMemoryThumbnail
            VStack(alignment: .leading, spacing: 2) {
                Text(memoriesCountLabel)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(HubColor.ink)
                if let latest = kidEntries.max(by: { $0.date < $1.date }) {
                    Text("Latest: \(latest.title) · \(ageLabel(for: latest))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .sageCard()
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .listRowBackground(Color.clear)
    }

    private var memoriesCountLabel: String {
        kidEntries.count == 1 ? "1 memory" : "\(kidEntries.count) memories"
    }

    @ViewBuilder
    private var latestMemoryThumbnail: some View {
        if let latest = kidEntries.max(by: { $0.date < $1.date }),
           let image = photos.thumbnail(for: JackMemoryPhotoKey.make(for: latest.id)) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        } else {
            SymbolBadge(systemName: "star.fill", tint: HubColor.plum, size: 44)
        }
    }

    private func memoryTile(_ entry: MemoryEntry) -> some View {
        let photoKey = JackMemoryPhotoKey.make(for: entry.id)
        return Button {
            editingEntry = entry
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                ZStack {
                    if let image = photos.thumbnail(for: photoKey) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Rectangle()
                            .fill(HubColor.plum.opacity(0.14))
                        Image(systemName: "star.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(HubColor.plum)
                    }
                }
                .frame(height: 100)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                Text(entry.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(ageLabel(for: entry))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .swipeActions {
            Button(role: .destructive) {
                remove(entry)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func ageLabel(for entry: MemoryEntry) -> String {
        guard let birthdate else { return entry.dateLabel }
        return MilestoneNote.ageLabel(from: birthdate, to: entry.date, calendar: jack.calendar) ?? entry.dateLabel
    }

    private func remove(_ entry: MemoryEntry) {
        Task {
            await memories.delete(id: entry.id)
            photos.removePhoto(for: JackMemoryPhotoKey.make(for: entry.id))
        }
    }
}

struct MemoryEditorSheet: View {
    @Environment(JackMemoryStore.self) private var memories
    @Environment(MilestonePhotoStore.self) private var photos
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(\.dismiss) private var dismiss

    /// Non-nil when editing an existing memory rather than logging a new one.
    var entry: MemoryEntry?

    @State private var title: String
    @State private var date: Date
    @State private var note: String
    @State private var photoImage: UIImage?
    @State private var showingPhotosPicker = false
    @State private var showingCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var isSaving = false

    init(entry: MemoryEntry?) {
        self.entry = entry
        _title = State(initialValue: entry?.title ?? "")
        _date = State(initialValue: entry?.date ?? Date())
        _note = State(initialValue: entry?.note ?? "")
    }

    private var photoKey: String? {
        entry.map { JackMemoryPhotoKey.make(for: $0.id) }
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSaving
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("First smile", text: $title)
                    TextField("Note", text: $note, axis: .vertical)
                        .lineLimit(2...4)
                    DatePicker("Date", selection: $date, displayedComponents: [.date])
                }

                Section("Photo") {
                    photoRow
                    Button("Choose Photo") { showingPhotosPicker = true }
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button("Take Photo") { showingCamera = true }
                    }
                    if photoImage != nil {
                        Button("Remove Photo", role: .destructive) { photoImage = nil }
                    }
                }
            }
            .hubCanvas()
            .navigationTitle(entry == nil ? "Log a First" : "Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!canSave)
                }
            }
            .photosPicker(isPresented: $showingPhotosPicker, selection: $photoItem, matching: .images)
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        photoImage = image
                    }
                    photoItem = nil
                }
            }
            .fullScreenCover(isPresented: $showingCamera) {
                CameraPicker(isPresented: $showingCamera) { image in
                    photoImage = image
                }
                .ignoresSafeArea()
            }
            .task {
                if let photoKey, let cached = photos.thumbnail(for: photoKey) {
                    photoImage = cached
                }
            }
        }
    }

    @ViewBuilder
    private var photoRow: some View {
        if let photoImage {
            Image(uiImage: photoImage)
                .resizable()
                .scaledToFit()
                .frame(height: 160)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .frame(maxWidth: .infinity)
        }
    }

    private func save() {
        let saved = entry ?? MemoryEntry.create(
            kidID: familyProfile.selectedKid?.id,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            date: date,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let updated = MemoryEntry(
            id: saved.id,
            kidID: saved.kidID ?? familyProfile.selectedKid?.id,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            date: date,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        isSaving = true
        Task {
            await memories.save(updated)
            let key = JackMemoryPhotoKey.make(for: updated.id)
            if let photoImage {
                await photos.savePhoto(photoImage, for: key)
            } else if photos.hasPhoto(for: key) {
                photos.removePhoto(for: key)
            }
            isSaving = false
            dismiss()
        }
    }
}
