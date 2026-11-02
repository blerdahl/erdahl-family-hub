import Foundation

/// Settings' Privacy Policy, Terms, and support links — the one place each
/// lives, so a real domain or support inbox only needs to replace the
/// placeholder here before submission.
enum LegalLinks {
    static let privacyPolicyURL = URL(string: "https://www.famwiseapp.com/privacy")!
    static let termsOfServiceURL = URL(string: "https://www.famwiseapp.com/terms")!

    /// Placeholder support address — replace with the real inbox before shipping.
    static let supportEmail = "support@famwiseapp.com"

    static var supportMailtoURL: URL {
        URL(string: "mailto:\(supportEmail)")!
    }
}
