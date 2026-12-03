import Foundation

/// Builds the Send Feedback mail: a fixed subject, a diagnostic footer,
/// and a `mailto:` fallback URL. The footer is only the app version, build,
/// device model identifier, and iOS version — no personal data and no
/// names.
enum FeedbackMail {
    static let subject = "BrightDoor feedback"
    static let supportEmail = LegalLinks.supportEmail

    /// Placed at the bottom of the draft, under a short divider, so the
    /// person can type above it.
    static func footer(
        version: String,
        build: String,
        deviceModel: String,
        systemVersion: String
    ) -> String {
        """
        ———
        App version: \(version)
        Build: \(build)
        Device: \(deviceModel)
        iOS: \(systemVersion)
        """
    }

    /// Blank lines first so the caret starts above the footer.
    static func messageBody(
        version: String,
        build: String,
        deviceModel: String,
        systemVersion: String
    ) -> String {
        "\n\n" + footer(
            version: version,
            build: build,
            deviceModel: deviceModel,
            systemVersion: systemVersion
        )
    }

    static func mailtoURL(
        version: String,
        build: String,
        deviceModel: String,
        systemVersion: String,
        email: String = supportEmail
    ) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = email
        components.queryItems = [
            URLQueryItem(name: "subject", value: subject),
            URLQueryItem(
                name: "body",
                value: messageBody(
                    version: version,
                    build: build,
                    deviceModel: deviceModel,
                    systemVersion: systemVersion
                )
            )
        ]
        return components.url
    }

    static func currentVersion(bundle: Bundle = .main) -> String {
        bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    static func currentBuild(bundle: Bundle = .main) -> String {
        bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    /// Hardware model identifier (for example "iPhone15,2"), not the
    /// user-assigned device name.
    static func currentDeviceModel() -> String {
        var system = utsname()
        uname(&system)
        return withUnsafePointer(to: &system.machine) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
    }

    static func currentSystemVersion(process: ProcessInfo = .processInfo) -> String {
        let version = process.operatingSystemVersion
        if version.patchVersion == 0 {
            return "\(version.majorVersion).\(version.minorVersion)"
        }
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }
}
