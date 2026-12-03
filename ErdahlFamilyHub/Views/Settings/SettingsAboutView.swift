import SwiftUI
import MessageUI
import UIKit

/// Settings > About: version/build, legal links, and support.
struct SettingsAboutView: View {
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(\.openURL) private var openURL

    @State private var versionTapCount = 0
    @State private var showDebugEntitlements = false
    @State private var showingMailComposer = false
    @State private var showingFeedbackAddress = false

    var body: some View {
        Form {
            aboutSection
            legalSection
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
        .hubCanvas()
        .sheet(isPresented: $showingMailComposer) {
            FeedbackMailComposer(
                recipient: FeedbackMail.supportEmail,
                subject: FeedbackMail.subject,
                body: feedbackBody
            )
            .ignoresSafeArea()
        }
        .alert("Mail isn't available", isPresented: $showingFeedbackAddress) {
            Button("Copy Address") {
                UIPasteboard.general.string = FeedbackMail.supportEmail
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(FeedbackMail.supportEmail)
        }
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
            Button("Send feedback") {
                startFeedback()
            }
            .accessibilityIdentifier("settings-send-feedback")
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

    private var feedbackBody: String {
        FeedbackMail.messageBody(
            version: FeedbackMail.currentVersion(),
            build: FeedbackMail.currentBuild(),
            deviceModel: FeedbackMail.currentDeviceModel(),
            systemVersion: FeedbackMail.currentSystemVersion()
        )
    }

    /// In-app Mail compose when an account is set up; otherwise a `mailto:`
    /// URL; if that can't be opened, show the address with a copy button.
    private func startFeedback() {
        if FeedbackMailComposer.canSendMail {
            showingMailComposer = true
            return
        }
        if let url = FeedbackMail.mailtoURL(
            version: FeedbackMail.currentVersion(),
            build: FeedbackMail.currentBuild(),
            deviceModel: FeedbackMail.currentDeviceModel(),
            systemVersion: FeedbackMail.currentSystemVersion()
        ) {
            openURL(url) { accepted in
                if !accepted { showingFeedbackAddress = true }
            }
        } else {
            showingFeedbackAddress = true
        }
    }
}

/// Thin wrapper around `MFMailComposeViewController`.
private struct FeedbackMailComposer: UIViewControllerRepresentable {
    var recipient: String
    var subject: String
    var body: String

    static var canSendMail: Bool { MFMailComposeViewController.canSendMail() }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.setToRecipients([recipient])
        controller.setSubject(subject)
        controller.setMessageBody(body, isHTML: false)
        controller.mailComposeDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        func mailComposeController(
            _ controller: MFMailComposeViewController,
            didFinishWith result: MFMailComposeResult,
            error: Error?
        ) {
            controller.dismiss(animated: true)
        }
    }
}

#Preview("Settings About") {
    NavigationStack {
        SettingsAboutView()
    }
    .hubPreview()
}
