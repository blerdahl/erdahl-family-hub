import Foundation
import Observation

@MainActor
@Observable
final class WiFiCredentialStore: HubErrorReporting {
    private(set) var networks: [WiFiNetwork] = []
    var errorMessage: String?

    private static let account = "networks"

    init() {
        do {
            guard let data = try KeychainStore.read(account: Self.account) else { return }
            networks = try JSONDecoder().decode([WiFiNetwork].self, from: data)
                .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        } catch {
            // Missing keychain entitlement (unsigned CI simulator, or a
            // fresh device with nothing stored) is not a user-facing
            // failure — start empty and only report errors from Save.
            networks = []
        }
    }

    func save(_ network: WiFiNetwork) throws {
        let trimmedName = network.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw HubError(message: "Add the network name first.")
        }
        var stored = network
        stored.name = trimmedName
        stored.note = network.note.trimmingCharacters(in: .whitespacesAndNewlines)

        var updated = networks
        if let index = updated.firstIndex(where: { $0.id == stored.id }) {
            updated[index] = stored
        } else {
            updated.append(stored)
        }
        try persist(updated)
        networks = sort(updated)
    }

    func delete(id: UUID) throws {
        var updated = networks
        updated.removeAll { $0.id == id }
        try persist(updated)
        networks = updated
    }

    /// Called from Settings' "Delete all my data": drops every saved
    /// network from the Keychain and this phone's in-memory list.
    func deleteAllLocalData() {
        networks = []
        try? KeychainStore.delete(account: Self.account)
    }

    private func persist(_ networks: [WiFiNetwork]) throws {
        let data = try JSONEncoder().encode(networks)
        try KeychainStore.write(data, account: Self.account)
    }

    private func sort(_ networks: [WiFiNetwork]) -> [WiFiNetwork] {
        networks.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }
}
