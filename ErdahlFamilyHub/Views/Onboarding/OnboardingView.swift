import SwiftUI

/// First-launch setup: family name, the adults in the house, and any kids —
/// three short screens plus an optional "invite your partner" screen at the
/// end, all skippable. Shown from `RootView` whenever
/// `FamilyProfileStore.needsOnboarding` is true, which only happens once per
/// install (see `FamilyProfileStore.prepareForLaunch`).
///
/// This deliberately never touches Reminders, Calendar, or notification
/// permissions — those are requested just in time, the first time each
/// feature is actually used.
struct OnboardingView: View {
    @Environment(FamilyProfileStore.self) private var familyProfile

    @State private var step: Step = .welcome
    @State private var familyName = ""
    @State private var yourName = ""
    @State private var yourColor: FamilyMemberColor = .blue
    @State private var includesPartner = false
    @State private var partnerName = ""
    @State private var partnerColor: FamilyMemberColor = .pink
    @State private var kids: [DraftKid] = [DraftKid()]
    @State private var isSaving = false

    private enum Step: Int, CaseIterable, Hashable {
        case welcome, adults, kids, invite

        var title: String {
            switch self {
            case .welcome: return "Welcome"
            case .adults: return "Who's in charge?"
            case .kids: return "Any kids?"
            case .invite: return "Invite your partner"
            }
        }
    }

    private struct DraftKid: Identifiable {
        let id = UUID()
        var name = ""
        var birthday = Date()
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if step != .invite {
                    stepDots
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        content
                    }
                    .padding(20)
                }
                footer
            }
            .background(HubBackground())
            .navigationTitle(step.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Skip for now") {
                        Task { await finishNow() }
                    }
                    .disabled(isSaving)
                    .accessibilityIdentifier("onboarding-skip")
                }
            }
        }
    }

    private var stepDots: some View {
        HStack(spacing: 6) {
            ForEach([Step.welcome, .adults, .kids], id: \.self) { dot in
                Capsule()
                    .fill(dot.rawValue <= step.rawValue ? Color.accentColor : Color(.tertiarySystemFill))
                    .frame(height: 4)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .welcome: welcomeStep
        case .adults: adultsStep
        case .kids: kidsStep
        case .invite: inviteStep
        }
    }

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Welcome to BrightDoor")
                .font(.largeTitle.weight(.bold))
                .fontDesign(.serif)
            Text("Let's set up your family. This takes under a minute, and you can change anything later in Settings.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            TextField("Family name, e.g. \"The Smiths\"", text: $familyName)
                .accessibilityIdentifier("onboarding-family-name")
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.words)
        }
    }

    private var adultsStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Add yourself, and your partner if they're joining you on this app.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                Text("You").font(.headline)
                TextField("Your name", text: $yourName)
                    .accessibilityIdentifier("onboarding-your-name")
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.words)
                FamilyColorPicker(selection: $yourColor)
            }

            Toggle("Add a partner", isOn: $includesPartner.animation())

            if includesPartner {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Partner").font(.headline)
                    TextField("Partner's name", text: $partnerName)
                        .accessibilityIdentifier("onboarding-partner-name")
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.words)
                    FamilyColorPicker(selection: $partnerColor)
                }
            }
        }
    }

    private var kidsStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add any kids now, or skip and add them later in Settings.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            ForEach($kids) { $kid in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        TextField("Child's name", text: $kid.name)
                            .accessibilityIdentifier("onboarding-kid-name")
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.words)
                        if kids.count > 1 {
                            Button {
                                kids.removeAll { $0.id == kid.id }
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(kid.name)")
                        }
                    }
                    DatePicker("Birthday", selection: $kid.birthday, in: ...Date(), displayedComponents: .date)
                }
                .padding(14)
                .hubCard(radius: 16)
            }

            Button {
                kids.append(DraftKid())
            } label: {
                Label("Add another child", systemImage: "plus.circle.fill")
            }
        }
    }

    private var inviteStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Invite your partner")
                .font(.largeTitle.weight(.bold))
                .fontDesign(.serif)
            Text("BrightDoor works best when both of you are on it. Send them a quick nudge to install it and set up their side.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            ShareLink(item: inviteMessage) {
                Label("Share an invite", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("onboarding-share-invite")
        }
    }

    private var inviteMessage: String {
        "Join me on BrightDoor so we can keep our family's groceries, to-dos, schedule, and kids' info in sync."
    }

    private var footer: some View {
        HStack {
            if step != .welcome {
                Button("Back") { back() }
            }
            Spacer()
            Button(primaryButtonTitle) {
                Task { await advance() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isSaving)
            .accessibilityIdentifier(step == .invite ? "onboarding-done" : "onboarding-continue")
        }
        .padding(20)
    }

    private var primaryButtonTitle: String {
        step == .invite ? "Done" : "Continue"
    }

    private func back() {
        guard let previous = Step(rawValue: step.rawValue - 1) else { return }
        step = previous
    }

    private func advance() async {
        guard let next = Step(rawValue: step.rawValue + 1) else {
            await finishNow()
            return
        }
        step = next
    }

    private func finishNow() async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        await familyProfile.finishOnboarding(with: buildProfile())
    }

    private func buildProfile() -> FamilyProfile {
        var adults: [FamilyAdultProfile] = []
        let trimmedYourName = yourName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedYourName.isEmpty {
            adults.append(FamilyAdultProfile.create(name: trimmedYourName, color: yourColor))
        }
        let trimmedPartnerName = partnerName.trimmingCharacters(in: .whitespacesAndNewlines)
        if includesPartner, !trimmedPartnerName.isEmpty {
            adults.append(FamilyAdultProfile.create(name: trimmedPartnerName, color: partnerColor))
        }

        let resolvedKids: [FamilyKidProfile] = kids.compactMap { draft in
            let trimmedName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty else { return nil }
            return FamilyKidProfile.create(name: trimmedName, birthday: draft.birthday)
        }

        return FamilyProfile(
            familyName: familyName.trimmingCharacters(in: .whitespacesAndNewlines),
            adults: adults,
            kids: resolvedKids
        )
    }
}

#Preview("Onboarding") {
    OnboardingView()
        .hubPreview()
}
