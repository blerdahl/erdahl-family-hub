import Foundation
import Security

struct KeychainError: LocalizedError {
    var status: OSStatus
    var purpose: String

    var errorDescription: String? {
        if let message = SecCopyErrorMessageString(status, nil) as String?, !message.isEmpty {
            return "The Keychain couldn’t store this \(purpose). \(message)"
        }
        return "The Keychain couldn’t store this \(purpose) (error \(status))."
    }
}

enum KeychainStore {
    static let service = "com.erdahl.familyhub.wifi"
    static let huckleberryService = "com.erdahl.familyhub.huckleberry"

    private static let huckleberryCleanupDoneKey = "huckleberryKeychainCleanupDone"

    /// One-time best-effort removal of the old Huckleberry credential now
    /// that the integration has been removed entirely. Gated by a
    /// UserDefaults flag so it only ever runs once per install; failures are
    /// silently ignored (there's nothing useful to show the user for a
    /// leftover keychain item from a feature that no longer exists).
    static nonisolated func cleanupHuckleberryCredentialIfNeeded(defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: huckleberryCleanupDoneKey) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: huckleberryService
        ]
        SecItemDelete(query as CFDictionary)
        defaults.set(true, forKey: huckleberryCleanupDoneKey)
    }

    static func write(
        _ data: Data,
        account: String,
        service: String = service,
        purpose: String = "Wi-Fi password"
    ) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)

        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError(status: status, purpose: purpose)
        }
    }

    static func read(
        account: String,
        service: String = service,
        purpose: String = "Wi-Fi password"
    ) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainError(status: status, purpose: purpose)
        }
        return result as? Data
    }

    static func delete(account: String, service: String = service) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status == errSecSuccess || status == errSecItemNotFound {
            return
        }
        throw KeychainError(status: status, purpose: "saved item")
    }
}
