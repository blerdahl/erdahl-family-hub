import Foundation

enum HuckleberryError: LocalizedError, Equatable {
    case invalidLogin
    case network
    case noChild
    case notSignedIn
    case configuration
    case unavailable
    case unreadable

    var errorDescription: String? {
        switch self {
        case .invalidLogin:
            "That Huckleberry email or password didn’t work."
        case .network:
            "Couldn’t reach Huckleberry. The rest of the Hub still works."
        case .noChild:
            "This Huckleberry account doesn’t list a child yet."
        case .notSignedIn:
            "Sign in to Huckleberry to see diapers and feeds."
        case .configuration:
            "Huckleberry couldn’t be configured on this iPhone."
        case .unavailable:
            "Huckleberry refused the connection. The unofficial link may have changed, and the rest of the Hub still works."
        case .unreadable:
            "Huckleberry’s data didn’t match what this app expects. It may have changed. The rest of the Hub still works."
        }
    }
}

struct HuckleberrySession: Equatable, Sendable {
    var userID: String
    var email: String
    var refreshToken: String?
    var idToken: String?
    var idTokenExpiration: Date?
}

struct HuckleberrySecret: Codable, Equatable, Sendable {
    var email: String
    var password: String
    var userID: String
    var refreshToken: String?
    var idToken: String?
    var idTokenExpiresAt: Date?
}

struct HuckleberryRawSnapshot {
    var childID: String
    var childName: String
    var birthdate: Date?
    var preferredUnits: String?
    var feedDocuments: [HuckleberryRawDocument]
    var diaperDocuments: [HuckleberryRawDocument]
    var pumpDocuments: [HuckleberryRawDocument]
    var sleepDocuments: [HuckleberryRawDocument] = []
}

protocol HuckleberryObservation: AnyObject {
    func cancel()
}

/// Read-only access to Huckleberry. Implementations must not create, update,
/// or delete anything in Huckleberry. Logging stays in the Huckleberry app.
protocol HuckleberryClient: AnyObject {
    var isSignedIn: Bool { get }
    /// Profile kid name used to choose which Huckleberry child to read.
    var preferredChildName: String? { get set }

    func signIn(email: String, password: String) async throws -> HuckleberrySession
    func restorePersistedUser() async throws -> HuckleberrySession?
    func signOut() async
    func loadSnapshot(window: DateInterval, calendar: Calendar) async throws -> HuckleberryRawSnapshot
    func observeSnapshots(
        context: HuckleberryChildContext,
        window: DateInterval,
        onUpdate: @escaping (Result<HuckleberryRawSnapshot, Error>) -> Void
    ) -> HuckleberryObservation
}

struct HuckleberryChildContext: Equatable, Sendable {
    var id: String
    var name: String
    var birthdate: Date?
    var preferredUnits: String?
}

protocol HuckleberryCredentialStoring: AnyObject {
    func load() throws -> HuckleberrySecret?
    func save(_ secret: HuckleberrySecret) throws
    func clear() throws
}
