import SwiftUI

/// Settings > About: version/build, legal links, and support.
struct SettingsAboutView: View {
    @Environment(EntitlementStore.self) private var entitlements

    @State private var versionTapCount = 0
    @State private var showDebugEntitlements = false

    var body: some View {
        Form {
            aboutSection
            legalSection
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
        .hubCanvas()
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("Version", value: versionText)
                .contentShape(Rectangle())
                .onTapGesture {
                    versionTapCount += 1
                    if versionTapCount >= 7 {
                        showDebugEntitlements = true
                        versionTapCount = 0
                    }
                }
            // Stays visible while it's on, so anyone who found the hidden
            // toggle can always see why Premium looks locked and undo it.
            if showDebugEntitlements || entitlements.debugForceFreeTier {
                Toggle("Preview free tier", isOn: debugForceFreeTierBinding)
            }
            Text("Groceries, pantry, to-dos, the calendar, family, Wi-Fi, kids, and Ask.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } header: {
            SageSectionHeader("About")
        }
    }

    private var legalSection: some View {
        Section {
            Link("Privacy Policy", destination: LegalLinks.privacyPolicyURL)
            Link("Terms of Service", destination: LegalLinks.termsOfServiceURL)
            Link("Contact Support", destination: LegalLinks.supportMailtoURL)
        } header: {
            SageSectionHeader("Legal & Support")
        }
    }

    private var debugForceFreeTierBinding: Binding<Bool> {
        Binding(
            get: { entitlements.debugForceFreeTier },
            set: { entitlements.debugForceFreeTier = $0 }
        )
    }

    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
    }
}

#Preview("Settings About") {
    NavigationStack {
        SettingsAboutView()
    }
    .hubPreview()
}
