import PhotosUI
import SwiftUI
import UIKit

/// Thumbnail that doubles as the entry point for adding, replacing, or
/// removing the photo stored under `photoKey` in `MilestonePhotoStore`.
/// Shared by `MilestonesSection` (keyed by the milestone's Reminders id)
/// and `MemoriesSection` (keyed by `JackMemoryPhotoKey.make(for:)`), since
/// both just need "one optional photo per id" backed by the same
/// `MilestonePhoto` CloudKit record type.
struct JackPhotoControl: View {
    @Environment(MilestonePhotoStore.self) private var photos
    var photoKey: String

    @State private var showingSourceChoice = false
    @State private var showingPhotosPicker = false
    @State private var showingCamera = false
    @State private var photoItem: PhotosPickerItem?

    var body: some View {
        Button {
            showingSourceChoice = true
        } label: {
            thumbnail
        }
        .buttonStyle(.plain)
        .accessibilityLabel(photos.hasPhoto(for: photoKey) ? "Change photo" : "Add photo")
        .confirmationDialog("Photo", isPresented: $showingSourceChoice) {
            Button("Choose Photo") { showingPhotosPicker = true }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take Photo") { showingCamera = true }
            }
            if photos.hasPhoto(for: photoKey) {
                Button("Remove Photo", role: .destructive) {
                    photos.removePhoto(for: photoKey)
                }
            }
        }
        .photosPicker(isPresented: $showingPhotosPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    await photos.savePhoto(image, for: photoKey)
                }
                photoItem = nil
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraPicker(isPresented: $showingCamera) { image in
                Task { await photos.savePhoto(image, for: photoKey) }
            }
            .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let image = photos.thumbnail(for: photoKey) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.secondary.opacity(0.12))
                .frame(width: 44, height: 44)
                .overlay {
                    Image(systemName: "camera")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
        }
    }
}
