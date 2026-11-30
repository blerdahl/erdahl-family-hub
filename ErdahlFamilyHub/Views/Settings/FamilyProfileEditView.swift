import PhotosUI
import SwiftUI
import UIKit

/// Editable family name, adults, and kids, backed by `FamilyProfileStore`
/// (and `MilestonePhotoStore` for a kid's optional photo). Opened from the
/// Family section in Settings; every field saves as it changes, the same as
/// the rest of Settings.
struct FamilyProfileEditView: View {
    @Environment(FamilyProfileStore.self) private var familyProfileStore
    @Environment(MilestonePhotoStore.self) private var photos
    @Environment(FamilyCloud.self) private var familyCloud
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(JackNativeLogStore.self) private var jackNativeLog

    @State private var familyName: String
    @State private var adults: [FamilyAdultProfile]
    @State private var kids: [FamilyKidProfile]
    @State private var expectedBaby: FamilyPregnancy?
    @State private var photoItem: PhotosPickerItem?
    @State private var photoTargetKidID: String?
    @State private var shareSetupError: String?
    @State private var showPaywall = false
    /// Flips to true the instant "Invite Partner" is tapped, before `Task`
    /// even starts running, so the spinner always shows immediately rather
    /// than waiting on `familyCloud.isSettingUp` to catch up.
    @State private var isInviting = false
    @State private var fallbackShareURL: URL?
    @State private var pendingFocusKidID: String?
    @FocusState private var focusedKidID: String?

    /// `startsWithNewChild` is for the Kids tab's "Add Child" menu item:
    /// appends a blank kid up front (same as tapping "Add child" below)
    /// and focuses its name field, so the sheet opens straight into
    /// adding rather than requiring a second tap once it's open.
    init(profile: FamilyProfile, startsWithNewChild: Bool = false) {
        _familyName = State(initialValue: profile.familyName)
        _adults = State(initialValue: profile.adults)
        if startsWithNewChild {
            let newKid = FamilyKidProfile.create(name: "", birthday: nil)
            _kids = State(initialValue: profile.kids + [newKid])
            _pendingFocusKidID = State(initialValue: newKid.id)
        } else {
            _kids = State(initialValue: profile.kids)
            _pendingFocusKidID = State(initialValue: nil)
        }
        _expectedBaby = State(initialValue: profile.expectedBaby)
    }

    var body: some View {
        Form {
            familyNameSection
            adultsSection
            kidsSection
            expectingSection
            partnerSection
        }
        .hubCanvas()
        .navigationTitle("Family")
        .navigationBarTitleDisplayMode(.inline)
        .photosPicker(isPresented: showingPhotosPicker, selection: $photoItem, matching: .images)
        .onChange(of: familyName) { _, _ in save() }
        .onChange(of: adults) { _, _ in save() }
        .onChange(of: kids) { _, _ in save() }
        .onChange(of: expectedBaby) { _, _ in save() }
        .onChange(of: photoItem) { _, item in loadPickedPhoto(item) }
        .onAppear {
            if let pendingFocusKidID {
                focusedKidID = pendingFocusKidID
                self.pendingFocusKidID = nil
            }
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView()
        }
        .alert("Couldn’t invite a partner", isPresented: shareErrorPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(shareSetupError ?? "")
        }
    }

    private var shareErrorPresented: Binding<Bool> {
        Binding(
            get: { shareSetupError != nil },
            set: { if !$0 { shareSetupError = nil } }
        )
    }

    private var familyNameSection: some View {
        Section("Family name") {
            TextField("Family name", text: $familyName)
                .textInputAutocapitalization(.words)
        }
    }

    private var adultsSection: some View {
        Section {
            ForEach($adults) { $adult in
                adultRow($adult)
            }
            Button {
                addAdult()
            } label: {
                Label("Add adult", systemImage: "plus.circle.fill")
            }
        } header: {
            Text("Adults")
        } footer: {
            if adults.count >= Entitlements.freeAdultLimit && !entitlements.isUnlocked(.extraCaregivers) {
                Text("BrightDoor Premium adds caregivers beyond \(Entitlements.freeAdultLimit).")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var kidsSection: some View {
        Section {
            ForEach($kids) { $kid in
                kidRow($kid)
            }
            Button {
                kids.append(FamilyKidProfile.create(name: "", birthday: nil))
            } label: {
                Label("Add child", systemImage: "plus.circle.fill")
            }
        } header: {
            Text("Kids")
        } footer: {
            if kids.count > 1 {
                Text("Tap the circle next to a child's name to choose who Home and the Kids tab show.")
            }
        }
    }

    private var expectingSection: some View {
        Section {
            if let baby = expectedBaby {
                TextField("Name or nickname", text: nameBinding(for: baby))
                    .textInputAutocapitalization(.words)
                DatePicker("Due date", selection: dueDateBinding(for: baby), displayedComponents: .date)
                Button("Remove", role: .destructive) {
                    expectedBaby = nil
                }
            } else {
                Button {
                    expectedBaby = FamilyPregnancy.create(dueDate: Date())
                } label: {
                    Label("Add expected baby", systemImage: "plus.circle.fill")
                }
            }
        } header: {
            Text("Expecting")
        } footer: {
            Text("Shows a week-by-week card on the Kids tab until you mark \"Baby's here.\"")
        }
    }

    private func nameBinding(for baby: FamilyPregnancy) -> Binding<String> {
        Binding(
            get: { expectedBaby?.name ?? baby.name },
            set: { expectedBaby?.name = $0 }
        )
    }

    private func dueDateBinding(for baby: FamilyPregnancy) -> Binding<Date> {
        Binding(
            get: { expectedBaby?.dueDate ?? baby.dueDate },
            set: { expectedBaby?.dueDate = $0 }
        )
    }

    private func addAdult() {
        guard adults.count < Entitlements.freeAdultLimit || entitlements.isUnlocked(.extraCaregivers) else {
            showPaywall = true
            return
        }
        adults.append(FamilyAdultProfile.create(name: "", color: nextColor()))
    }

    private var partnerSection: some View {
        Section {
            if EFHCloudKit.isAvailable {
                Button {
                    isInviting = true
                    Task { await invitePartner() }
                } label: {
                    if isInviting || familyCloud.isSettingUp {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Setting Up…")
                        }
                    } else {
                        Label("Invite Partner", systemImage: "person.badge.plus")
                    }
                }
                .disabled(isInviting || familyCloud.isSettingUp)

                if let fallbackShareURL {
                    ShareLink(item: fallbackShareURL) {
                        Label("Share Invite Link", systemImage: "square.and.arrow.up")
                    }
                }
            } else {
                Text("Turn on iCloud for this phone to invite a partner.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Partner Access")
        } footer: {
            Text("Invites your partner to this family through their own Apple ID. Nobody shares a login.")
        }
    }

    private func invitePartner() async {
        defer { isInviting = false }
        switch await familyCloud.createOrFetchShare() {
        case .success(let share):
            guard let container = familyCloud.sharingContainer else {
                shareSetupError = FamilyCloud.ShareError.entitlementDisabled.alertMessage
                return
            }
            CloudSharingPresenter.present(share: share, container: container) { error in
                shareSetupError = FamilyCloud.ShareError.message(for: error)
                // The share itself was already created/fetched successfully;
                // only presenting the system sheet failed, so a direct link
                // to the same share still lets a partner join.
                fallbackShareURL = share.url
            }
        case .failure(let error):
            shareSetupError = error.alertMessage
        }
    }

    private func adultRow(_ adult: Binding<FamilyAdultProfile>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Name", text: adult.name)
                    .textInputAutocapitalization(.words)
                Button {
                    adults.removeAll { $0.id == adult.wrappedValue.id }
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(adult.wrappedValue.name)")
            }
            FamilyColorPicker(selection: adult.color)
        }
    }

    private func kidRow(_ kid: Binding<FamilyKidProfile>) -> some View {
        let kidID = kid.wrappedValue.id
        let photoKey = FamilyKidPhotoKey.make(for: kidID)
        let isSelected = familyProfileStore.selectedKid?.id == kidID
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                if kids.count > 1 {
                    Button {
                        familyProfileStore.selectKid(kidID)
                    } label: {
                        Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(isSelected ? HubColor.terracotta : .secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isSelected ? "Shown everywhere" : "Show this child everywhere")
                }
                TextField("Name", text: kid.name)
                    .textInputAutocapitalization(.words)
                    .focused($focusedKidID, equals: kidID)
                Button {
                    kids.removeAll { $0.id == kidID }
                    photos.removePhoto(for: photoKey)
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(kid.wrappedValue.name)")
            }
            if kid.wrappedValue.birthday != nil {
                DatePicker("Birthday", selection: birthdayBinding(kid), in: ...Date(), displayedComponents: .date)
                Button("Remove Birthday", role: .destructive) {
                    kid.wrappedValue.birthday = nil
                }
                .font(.footnote)
            } else {
                Button("Add Birthday") {
                    kid.wrappedValue.birthday = Date()
                }
            }
            Picker("Sex", selection: kid.sex) {
                Text("Not set").tag(ChildSex?.none)
                ForEach(ChildSex.allCases) { sex in
                    Text(sex.label).tag(Optional(sex))
                }
            }
            HStack {
                if let thumbnail = photos.thumbnail(for: photoKey) {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 44)
                        .clipShape(Circle())
                }
                Button(photos.hasPhoto(for: photoKey) ? "Change Photo" : "Add Photo") {
                    photoTargetKidID = kidID
                }
                if photos.hasPhoto(for: photoKey) {
                    Button("Remove", role: .destructive) {
                        photos.removePhoto(for: photoKey)
                    }
                }
            }
            .font(.footnote)
        }
    }

    private func birthdayBinding(_ kid: Binding<FamilyKidProfile>) -> Binding<Date> {
        Binding(
            get: { kid.wrappedValue.birthday ?? Date() },
            set: { kid.wrappedValue.birthday = $0 }
        )
    }

    private var showingPhotosPicker: Binding<Bool> {
        Binding(
            get: { photoTargetKidID != nil },
            set: { if !$0 { photoTargetKidID = nil } }
        )
    }

    private func loadPickedPhoto(_ item: PhotosPickerItem?) {
        guard let item, let kidID = photoTargetKidID else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                await photos.savePhoto(image, for: FamilyKidPhotoKey.make(for: kidID))
            }
            photoItem = nil
            photoTargetKidID = nil
        }
    }

    private func nextColor() -> FamilyMemberColor {
        let used = Set(adults.map(\.color))
        return FamilyMemberColor.allCases.first { !used.contains($0) } ?? .blue
    }

    private func save() {
        Task {
            await familyProfileStore.save(
                FamilyProfile(familyName: familyName, adults: adults, kids: kids, expectedBaby: expectedBaby)
            )
            jackNativeLog.refreshWidgetSnapshots()
        }
    }
}

#Preview("Family Profile") {
    NavigationStack {
        FamilyProfileEditView(profile: .seededForExistingInstall)
    }
    .hubPreview()
}
