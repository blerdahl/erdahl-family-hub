import Foundation

/// Email, password, and the latest Firebase tokens for the Huckleberry sign-in.
/// Stored in the Keychain only. The Firebase Auth SDK also keeps its own
/// session token in the Keychain. None of this is written beside the Wi-Fi passwords.
final class HuckleberryCredentialStore: HuckleberryCredentialStoring {
    private static let account = "account"
    private static let purpose = "Huckleberry sign-in"

    func load() throws -> HuckleberrySecret? {
        guard let data = try KeychainStore.read(
            account: Self.account,
            service: KeychainStore.huckleberryService,
            purpose: Self.purpose
        ) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(HuckleberrySecret.self, from: data)
    }

    func save(_ secret: HuckleberrySecret) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = try encoder.encode(secret)
        try KeychainStore.write(
            data,
            account: Self.account,
            service: KeychainStore.huckleberryService,
            purpose: Self.purpose
        )
    }

    func clear() throws {
        try KeychainStore.delete(account: Self.account, service: KeychainStore.huckleberryService)
    }
}
