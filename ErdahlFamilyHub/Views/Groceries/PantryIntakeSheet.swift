import PhotosUI
import SwiftUI
import UIKit

private struct IntakeItem: Identifiable, Equatable {
    var id = UUID()
    var name: String
    var include = true
}

/// Barcode and shelf photos become pantry candidates only after this checklist is saved.
struct PantryIntakeSheet: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(\.dismiss) private var dismiss

    @State private var items: [IntakeItem] = []
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showingCamera = false
    @State private var showingScanner = false
    @State private var isWorking = false
    @State private var status: String?
    @State private var newName = ""
    @State private var hasAttempted = false

    var body: some View {
        NavigationStack {
            intakeList
                .hubCanvas()
                .navigationTitle("Add to pantry")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
        .interactiveDismissDisabled(isWorking)
        .fullScreenCover(isPresented: $showingCamera) {
            CameraPicker(isPresented: $showingCamera) { image in
                Task { await process(image) }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showingScanner) {
            scannerSheet
        }
    }


    private var debugForceCameraControls: Bool {
        #if DEBUG
        UITestHooks.forceCameraControls
        #else
        false
        #endif
    }
    private var intakeList: some View {
        List {
            Section {
                Button {
                    Task { await startScan() }
                } label: {
                    Label("Scan barcode", systemImage: "barcode.viewfinder")
                }
                .disabled(isWorking || !BarcodeScanGate.isSupported)
                if UIImagePickerController.isSourceTypeAvailable(.camera) || debugForceCameraControls {
                    Button {
                        Task {
                            if await BarcodeScanGate.requestCamera() {
                                showingCamera = true
                            } else {
                                status = "Camera access is off. Turn it on in Settings, or choose photos instead."
                            }
                        }
                    } label: {
                        Label("Take photo", systemImage: "camera")
                    }
                    .disabled(isWorking)
                    .accessibilityIdentifier("pantry-take-photo")
                }
                PhotosPicker(selection: $photoItems, maxSelectionCount: 8, matching: .images) {
                    Label("Choose photos", systemImage: "photo")
                }
                .disabled(isWorking)
                .onChange(of: photoItems) { _, picked in
                    guard !picked.isEmpty else { return }
                    let batch = picked
                    photoItems = []
                    Task { await process(batch) }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nothing is added until you confirm it.")
                    Text("Photos are sent to an online service to identify food. They aren’t saved.")
                }
            }

            if isWorking {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Reading…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let status {
                Section {
                    Text(status)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if !items.isEmpty || hasAttempted {
                reviewSection
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !items.isEmpty {
                saveBar
            }
        }
    }

    private var reviewSection: some View {
        Section {
            ForEach($items) { $item in
                IntakeCheckRow(item: $item)
            }
            .onDelete { offsets in
                items.remove(atOffsets: offsets)
            }
            HStack(spacing: 12) {
                TextField("Add an item", text: $newName)
                    .textFieldStyle(.plain)
                    .submitLabel(.done)
                    .onSubmit(addTyped)
                Button(action: addTyped) {
                    Image(systemName: "plus.circle.fill")
                        .symbolRenderingMode(.hierarchical)
                }
                .buttonStyle(.borderless)
                .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Add item")
            }
        } header: {
            Text("Review")
        } footer: {
            if items.isEmpty {
                Text("Nothing was recognized automatically. Type items in above, or try another photo.")
            }
        }
    }

    private var saveBar: some View {
        Button(saveTitle) {
            Task { await save() }
        }
        .buttonStyle(.borderedProminent)
        .disabled(includedCount == 0 || isWorking)
        .padding()
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
    }

    private var scannerSheet: some View {
        NavigationStack {
            BarcodeScannerView { code in
                Task { await lookup(code) }
            }
            .ignoresSafeArea()
            .navigationTitle("Scan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { showingScanner = false }
                }
            }
        }
    }

    private var includedCount: Int {
        items.filter { $0.include && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    private var saveTitle: String {
        if isWorking { return "Saving…" }
        if includedCount == 1 { return "Save 1 item" }
        return "Save \(includedCount) items"
    }

    private func startScan() async {
        status = nil
        guard BarcodeScanGate.isSupported else {
            status = "Scanning isn’t supported here."
            return
        }
        let allowed = await BarcodeScanGate.requestCamera()
        guard allowed, BarcodeScanGate.isAvailable else {
            status = "Camera access is needed to scan."
            return
        }
        showingScanner = true
    }

    private func lookup(_ code: String) async {
        isWorking = true
        hasAttempted = true
        defer { isWorking = false }
        do {
            guard let product = try await OpenFoodFactsClient.lookup(code: code) else {
                status = "No name for that code. Add it below instead."
                return
            }
            append(names: [product.name], status: product.name)
        } catch {
            status = error.localizedDescription
        }
    }

    private func process(_ image: UIImage) async {
        isWorking = true
        defer { isWorking = false }
        await absorb(images: [image])
    }

    private func process(_ picked: [PhotosPickerItem]) async {
        isWorking = true
        hasAttempted = true
        defer { isWorking = false }
        var images: [UIImage] = []
        for item in picked {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                images.append(image)
            }
        }
        guard !images.isEmpty else {
            status = "Those photos couldn’t be read. Add items below instead."
            return
        }
        await absorb(images: images)
    }

    private func absorb(images: [UIImage]) async {
        hasAttempted = true
        var lines: [String] = []
        var codes: [String] = []
        var labels: [(identifier: String, confidence: Float)] = []
        for image in images {
            guard let raw = try? ShelfPhotoReader.read(image) else { continue }
            lines.append(contentsOf: raw.lines)
            codes.append(contentsOf: raw.barcodes)
            labels.append(contentsOf: raw.labels)
        }
        var barcodeNames: [String] = []
        for code in codes {
            if let product = try? await OpenFoodFactsClient.lookup(code: code) {
                barcodeNames.append(product.name)
            }
        }
        // The online relay does the real recognition. If it can't be used,
        // fall back to what the phone found on its own.
        var relayNotice: String?
        var relayCandidates: [PhotoCandidate]? = []
        for image in images {
            do {
                let result = try await PantryPhotoRelay.identify(image)
                relayCandidates?.append(contentsOf: PantryPhotoRelay.candidates(from: result))
            } catch {
                relayNotice = PantryPhotoRelay.fallbackMessage(for: error)
                relayCandidates = nil
                break
            }
        }

        let candidates: [PhotoCandidate]
        if let relayCandidates {
            candidates = PhotoCandidates.combine(barcodeNames: barcodeNames, relay: relayCandidates)
        } else {
            let modelNames = await PantryTextCleanup.names(from: lines)
            candidates = PhotoCandidates.assemble(
                barcodeNames: barcodeNames,
                modelNames: modelNames,
                ocrLines: lines,
                labels: labels
            )
        }

        if candidates.isEmpty {
            status = relayNotice ?? "Didn’t recognize anything in that photo. Add items below instead."
            return
        }
        append(names: candidates.map(\.name), status: relayNotice)
    }

    private func append(names: [String], status nextStatus: String?) {
        var seen = Set(items.map { PantryName.matchKey($0.name) })
        var added = 0
        for name in names {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = PantryName.matchKey(trimmed)
            guard !trimmed.isEmpty, !key.isEmpty, seen.insert(key).inserted else { continue }
            items.append(IntakeItem(name: trimmed))
            added += 1
        }
        if let nextStatus {
            status = nextStatus
        } else if added == 0 {
            status = "Those are already in the review."
        } else {
            status = nil
        }
    }

    private func addTyped() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        append(names: [name], status: nil)
        newName = ""
    }

    private func save() async {
        let titles = items.compactMap { item -> String? in
            guard item.include else { return nil }
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : name
        }
        guard !titles.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            _ = try await reminders.addPantryItems(titles)
            dismiss()
        } catch {
            status = error.localizedDescription
        }
    }
}

private struct IntakeCheckRow: View {
    @Binding var item: IntakeItem

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                item.include.toggle()
            } label: {
                Image(systemName: item.include ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.include ? HubColor.sectionPantry : Color.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(item.include ? "Don’t save \(item.name)" : "Save \(item.name)")
            TextField("Item", text: $item.name, axis: .vertical)
                .lineLimit(1...3)
        }
    }
}
