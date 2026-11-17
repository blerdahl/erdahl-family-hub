import Foundation

/// Settings' Privacy Policy, Terms, and support links — the one place each
/// lives. The pages are hosted free on Cloudflare Pages from site/ in this repo.
enum LegalLinks {
    static let siteURL = url("https://brightdoorapp.pages.dev")
    static let privacyPolicyURL = url("https://brightdoorapp.pages.dev/privacy")
    static let termsOfServiceURL = url("https://brightdoorapp.pages.dev/terms")
    static let supportURL = url("https://brightdoorapp.pages.dev/support")

    static let supportEmail = "brightdoorapp@gmail.com"

    static var supportMailtoURL: URL {
        URL(string: "mailto:\(supportEmail)") ?? supportURL
    }

    /// The strings above are fixed and valid; the fallback only keeps this
    /// free of force unwraps.
    private static func url(_ string: String) -> URL {
        URL(string: string) ?? URL(fileURLWithPath: "/")
    }
}
