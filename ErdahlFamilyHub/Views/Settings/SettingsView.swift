import SwiftUI

/// Top-level Settings menu: a Premium banner, then one row per settings
/// area, each pushing its own subpage instead of one long scroll. Every
/// control that used to live directly on this screen still exists — see
/// `SettingsFamilyView`, `SettingsSharingView`, `SettingsListsView`,
/// `SettingsKidsTrackingView`, `SettingsNotificationsView`,
/// `SettingsAppearanceHomeView`, `SettingsAboutView`, and
/// `SettingsAdvancedView`.
struct SettingsView: View {
    @Environment(HubSettings.self) private var settings
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(FamilyStore.self) private var family
    @Environment(FamilyProfileStore.self) private var familyProfileStore
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(MilestonePhotoStore.self) private var milestonePhotos
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(HubNavigation.self) private var navigation

    @State private var showPaywall = false
    @State private var showManageSubscriptions = false
    @State private var isRestoringPurchases = false
    @State private var restoreNotice: String?

    var body: some View {
        Form {
            familyHeroSection
            premiumSection
            Section {
                familyRow
                sharingRow
                listsRow
                kidsTrackingRow
                notificationsRow
                appearanceHomeRow
                aboutRow
                showTourRow
            }
            Section {
                advancedRow
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .hubCanvas()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView()
        }
        .manageSubscriptionsSheet(isPresented: $showManageSubscriptions)
        .alert("Couldn't restore purchases", isPresented: Binding(
            get: { entitlements.purchaseError != nil },
            set: { if !$0 { entitlements.clearPurchaseError() } }
        )) {
            Button("OK", role: .cancel) { entitlements.clearPurchaseError() }
        } message: {
            Text(entitlements.purchaseError ?? "")
        }
        .alert("Purchases", isPresented: Binding(
            get: { restoreNotice != nil },
            set: { if !$0 { restoreNotice = nil } }
        )) {
            Button("OK", role: .cancel) { restoreNotice = nil }
        } message: {
            Text(restoreNotice ?? "")
        }
        .task {
            if reminders.access == .granted {
                await reminders.refresh()
            }
            if schedule.access == .granted {
                schedule.reloadAnchor()
            }
            if family.access == .granted {
                family.refresh()
            }
            await familyProfileStore.fetch()
        }
    }

    @MainActor
    private func restorePurchases() async {
        isRestoringPurchases = true
        defer { isRestoringPurchases = false }
        await entitlements.restorePurchases()
        guard entitlements.purchaseError == nil else { return }
        restoreNotice = entitlements.isPremiumActive
            ? "Purchases restored."
            : "No purchases were found for this Apple ID."
    }

    /// Hills + sun family card at the top of Settings, in the same
    /// language as every other tab's hero — the family's real name (big
    /// serif title, like a family name in the mockup) plus a row of the real
    /// adults/kids: adults as colored initials circles (there's no adult
    /// photo field in `FamilyAdultProfile`, only a color swatch, so an
    /// initial is the real, non-placeholder option), kids as
    /// `SageKidAvatar`, which already falls back to an initial when no
    /// photo has been set in Settings > Family.
    private var familyHeroSection: some View {
        Section {
            NavigationLink {
                SettingsFamilyView()
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    SageHillsHeader(height: 104)
                    VStack(alignment: .leading, spacing: 14) {
                        Text(familyDisplayName)
                            .font(.title2.weight(.bold))
                            .fontDesign(.serif)
                            .foregroundStyle(HubColor.ink)
                        if !familyMembers.isEmpty {
                            HStack(alignment: .top, spacing: 16) {
                                ForEach(familyMembers) { member in
                                    familyMemberAvatar(member)
                                }
                            }
                        }
                        Text(familySubtitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(16)
                }
                .sageCard()
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            .listRowBackground(Color.clear)
        }
    }

    private enum FamilyMemberAvatar: Identifiable {
        case adult(FamilyAdultProfile)
        case kid(FamilyKidProfile)

        var id: String {
            switch self {
            case .adult(let adult): return "adult-\(adult.id)"
            case .kid(let kid): return "kid-\(kid.id)"
            }
        }
    }

    private var familyMembers: [FamilyMemberAvatar] {
        let adults = (familyProfileStore.profile?.adults ?? []).map(FamilyMemberAvatar.adult)
        let kids = (familyProfileStore.profile?.kids ?? []).map(FamilyMemberAvatar.kid)
        return adults + kids
    }

    @ViewBuilder
    private func familyMemberAvatar(_ member: FamilyMemberAvatar) -> some View {
        switch member {
        case .adult(let adult):
            VStack(spacing: 4) {
                Text(String(adult.name.prefix(1)).uppercased())
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(adult.color.color, in: Circle())
                Text(adult.name)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(HubColor.muted)
                    .lineLimit(1)
            }
        case .kid(let kid):
            VStack(spacing: 4) {
                SageKidAvatar(
                    thumbnail: milestonePhotos.thumbnail(for: FamilyKidPhotoKey.make(for: kid.id)),
                    name: kid.name,
                    size: 52
                )
                Text(kid.name.nilIfBlank ?? "Child")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(HubColor.muted)
                    .lineLimit(1)
            }
        }
    }

    private var familyDisplayName: String {
        familyProfileStore.profile?.familyName.nilIfBlank ?? "Our Family"
    }

    private var familySubtitle: String {
        let adults = familyProfileStore.profile?.adults.count ?? 0
        let kids = familyProfileStore.profile?.kids.count ?? 0
        return "\(adults) adult\(adults == 1 ? "" : "s") · \(kids) kid\(kids == 1 ? "" : "s")"
    }

    /// "Active" for this device's own purchase (or a debug/sandbox
    /// unlock); "Premium (shared by <name>)" or the generic "Premium via
    /// your household" when it's covered by a partner's purchase instead
    /// (`EntitlementStore.isPremiumViaHousehold`).
    private var premiumStatusValue: String {
        guard entitlements.isPremiumViaHousehold else { return "Active" }
        if let name = entitlements.householdPremiumOwnerName?.nilIfBlank {
            return "Premium (shared by \(name))"
        }
        return "Premium via your household"
    }

    private var premiumSection: some View {
        Section {
            if entitlements.isPremiumActive {
                LabeledContent("BrightDoor Premium", value: premiumStatusValue)
                // Covered only by a partner's purchase: there's no
                // subscription on this Apple ID, so Apple's sheet would be empty.
                if !entitlements.isPremiumViaHousehold {
                    Button("Manage Subscription") {
                        showManageSubscriptions = true
                    }
                }
            } else {
                Button {
                    showPaywall = true
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(Color.white.opacity(0.22), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Upgrade to BrightDoor Premium")
                                .font(.body.weight(.bold))
                                .foregroundStyle(.white)
                            Text("Looking ahead, recaps, the Tonight plan, and more")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .padding(16)
                    .background(
                        LinearGradient(
                            colors: [premiumCardAmber, premiumCardAmber.opacity(0.78)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: SageMetrics.cardRadius, style: .continuous)
                    )
                    .shadow(color: HubColor.amber.opacity(0.35), radius: 14, y: 7)
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                Button("Restore Purchases") {
                    Task { await restorePurchases() }
                }
                .disabled(isRestoringPurchases)
            }
            Button("Preview Premium paywall") {
                showPaywall = true
            }
            if entitlements.unlocksEverythingForTesting {
                Toggle("Preview free tier", isOn: debugForceFreeTierBinding)
            }
        } header: {
            SageSectionHeader("Premium")
        }
    }

    // Dark mode only — see `SagePrimaryButtonStyle`'s doc comment in
    // `SageKit.swift`: the muted dark-mode amber token is too light for
    // the card's white "Upgrade" text to clear ~4.5:1 at full strength.
    // Light mode's gradient is untouched.
    private var premiumCardAmber: Color {
        colorScheme == .dark ? HubColor.amber.deepened(by: 0.2, scheme: .dark) : HubColor.amber
    }

    /// Only ever shown when `unlocksEverythingForTesting` is true (sandbox
    /// or TestFlight), so testers can preview the free tier's gates
    /// without needing the hidden 7-tap toggle in Settings > About.
    private var debugForceFreeTierBinding: Binding<Bool> {
        Binding(
            get: { entitlements.debugForceFreeTier },
            set: { entitlements.debugForceFreeTier = $0 }
        )
    }

    // Row icon tints cycle sage/amber/mauve, per the Settings color rule —
    // was a mix of plum/dustyBlue/ochre/clay/terracotta/moss/muted, which
    // included the same terracotta the rest of the app was moving away
    // from (Notifications).
    private static let rowTints: [Color] = [HubColor.sage, HubColor.amber, HubColor.plum]

    private var familyRow: some View {
        let profile = familyProfileStore.profile
        let subtitle = "\(profile?.adults.count ?? 0) adults · \(profile?.kids.count ?? 0) kids"
        return NavigationLink {
            SettingsFamilyView()
        } label: {
            menuRow(icon: "person.2.fill", tint: Self.rowTints[0], title: "Family", subtitle: subtitle)
        }
        .accessibilityIdentifier("nav-family")
    }

    private var sharingRow: some View {
        NavigationLink {
            SettingsSharingView()
        } label: {
            menuRow(icon: "arrow.triangle.2.circlepath", tint: Self.rowTints[1], title: "Sharing", subtitle: "Invite a partner, Wi-Fi, and sync")
        }
        .accessibilityIdentifier("nav-sharing")
    }

    private var listsRow: some View {
        NavigationLink {
            SettingsListsView()
        } label: {
            menuRow(icon: "list.bullet", tint: Self.rowTints[2], title: "Lists", subtitle: "Groceries and household goods, to-dos, and calendar")
        }
        .accessibilityIdentifier("nav-lists")
    }

    private var kidsTrackingRow: some View {
        let subtitle = "Pediatrician and baby book PDF"
        return NavigationLink {
            SettingsKidsTrackingView()
        } label: {
            menuRow(icon: "figure.2.and.child.holdinghands", tint: Self.rowTints[0], title: "Kids & Tracking", subtitle: subtitle)
        }
        .accessibilityIdentifier("nav-kids-tracking")
    }

    private var notificationsRow: some View {
        let onCount = [
            settings.dueNotificationsEnabled,
            settings.digestNotificationsEnabled,
            settings.weeklySummaryNotificationsEnabled
        ].filter { $0 }.count
        return NavigationLink {
            SettingsNotificationsView()
        } label: {
            menuRow(icon: "bell.badge.fill", tint: Self.rowTints[1], title: "Notifications", subtitle: "\(onCount) of 3 on")
        }
        .accessibilityIdentifier("nav-notifications")
    }

    private var appearanceHomeRow: some View {
        NavigationLink {
            SettingsAppearanceHomeView()
        } label: {
            menuRow(icon: "paintbrush.fill", tint: Self.rowTints[2], title: "Appearance & Home", subtitle: settings.appearanceMode.title)
        }
        .accessibilityIdentifier("nav-appearance")
    }

    private var aboutRow: some View {
        NavigationLink {
            SettingsAboutView()
        } label: {
            menuRow(icon: "info.circle.fill", tint: Self.rowTints[0], title: "About", subtitle: versionText)
        }
        .accessibilityIdentifier("nav-about")
    }

    private var showTourRow: some View {
        Button {
            // Dismiss Settings first so the RootView fullScreenCover isn't
            // sitting under this sheet.
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                navigation.showAppTour = true
            }
        } label: {
            menuRow(icon: "sparkles", tint: Self.rowTints[2], title: "Show App Tour", subtitle: "Replay the how-to cards")
        }
        .accessibilityIdentifier("nav-show-app-tour")
    }

    private var advancedRow: some View {
        NavigationLink {
            SettingsAdvancedView()
        } label: {
            menuRow(icon: "wrench.and.screwdriver.fill", tint: Self.rowTints[1], title: "Advanced", subtitle: "Export, reset, and diagnostics")
        }
        .accessibilityIdentifier("nav-advanced")
    }

    private func menuRow(icon: String, tint: Color, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            SageRowIcon(systemImage: icon, tint: tint, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
    }
}

#Preview("Settings") {
    NavigationStack {
        SettingsView()
    }
    .hubPreview()
}
