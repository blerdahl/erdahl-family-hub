import SwiftUI
import UIKit

struct WiFiView: View {
    @Environment(WiFiCredentialStore.self) private var wifi

    @State private var revealed: Set<UUID> = []
    @State private var copiedID: UUID?
    @State private var editor: WiFiNetwork?
    @State private var showingAdd = false
    @State private var pendingDelete: WiFiNetwork?

    var body: some View {
        NavigationStack {
            Group {
                if wifi.networks.isEmpty {
                    ContentUnavailableView {
                        Label("No Wi-Fi Saved", systemImage: "wifi")
                    } description: {
                        Text("Save the home network name and password in this iPhone’s Keychain. Use Share when someone in the house needs it.")
                    } actions: {
                        Button("Add Network") { showingAdd = true }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            ForEach(wifi.networks) { network in
                                networkCard(network)
                            }
                            Text("Passwords stay in this iPhone’s Keychain. They are not part of the shared Reminders lists. Use Share to send one to another phone.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(16)
                    }
                    .background(Color(.systemGroupedBackground))
                }
            }
            .navigationTitle("Wi-Fi")
            .navigationBarTitleDisplayMode(.large)
            .hubSettings()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingAdd = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add Wi-Fi network")
                }
            }
            .sheet(isPresented: $showingAdd) {
                WiFiEditorSheet(network: nil)
            }
            .sheet(item: $editor) { network in
                WiFiEditorSheet(network: network)
            }
            .confirmationDialog(
                "Delete \(pendingDelete?.displayName ?? "this network")?",
                isPresented: deletePresented,
                titleVisibility: .visible
            ) {
                if let network = pendingDelete {
                    Button("Delete", role: .destructive) {
                        delete(network)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the password from this iPhone’s Keychain.")
            }
        }
    }

    private func networkCard(_ network: WiFiNetwork) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "wifi")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 44, height: 44)
                    .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(network.displayName)
                        .font(.title3.weight(.semibold))
                    if let note = network.note.nilIfBlank {
                        Text(note)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Menu {
                    Button("Edit", systemImage: "pencil") { editor = network }
                    Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = network }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("More actions for \(network.displayName)")
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Password")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(passwordText(network))
                    .font(.system(.title3, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(revealed.contains(network.id) ? "Password \(network.password)" : "Password hidden")
            }
            .padding(12)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 8) {
                Button {
                    toggleReveal(network)
                } label: {
                    Label(revealed.contains(network.id) ? "Hide" : "Show", systemImage: revealed.contains(network.id) ? "eye.slash" : "eye")
                }
                .buttonStyle(.bordered)

                Button {
                    copyPassword(network)
                } label: {
                    Label(copiedID == network.id ? "Copied" : "Copy", systemImage: copiedID == network.id ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .disabled(network.password.isEmpty)

                ShareLink(item: network.shareText) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Share \(network.displayName)")
            }
            .font(.subheadline.weight(.semibold))
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func passwordText(_ network: WiFiNetwork) -> String {
        if network.password.isEmpty { return "No password" }
        if revealed.contains(network.id) { return network.password }
        return String(repeating: "•", count: 10)
    }

    private func toggleReveal(_ network: WiFiNetwork) {
        if revealed.contains(network.id) {
            revealed.remove(network.id)
        } else {
            revealed.insert(network.id)
        }
    }

    private func copyPassword(_ network: WiFiNetwork) {
        guard !network.password.isEmpty else { return }
        UIPasteboard.general.string = network.password
        copiedID = network.id
        Haptics.tap()
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if copiedID == network.id {
                copiedID = nil
            }
        }
    }

    private var deletePresented: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )
    }

    private func delete(_ network: WiFiNetwork) {
        do {
            try wifi.delete(id: network.id)
            revealed.remove(network.id)
        } catch {
            wifi.report(error)
        }
    }
}

struct WiFiEditorSheet: View {
    @Environment(WiFiCredentialStore.self) private var wifi
    @Environment(\.dismiss) private var dismiss

    @State private var draft: WiFiNetwork
    @State private var revealPassword = false
    @State private var localError: String?
    private let isNew: Bool

    init(network: WiFiNetwork?) {
        let value = network ?? WiFiNetwork(id: UUID(), name: "", password: "", note: "")
        _draft = State(initialValue: value)
        isNew = network == nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Network name", text: $draft.name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    HStack {
                        Group {
                            if revealPassword {
                                TextField("Password", text: $draft.password)
                            } else {
                                SecureField("Password", text: $draft.password)
                            }
                        }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.password)
                        Button {
                            revealPassword.toggle()
                        } label: {
                            Image(systemName: revealPassword ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(revealPassword ? "Hide password" : "Show password")
                    }
                    TextField("Note, such as Guest", text: $draft.note)
                } footer: {
                    Text("Spaces in the password are kept. The password is saved in the Keychain on this iPhone only.")
                }
            }
            .navigationTitle(isNew ? "Add Wi-Fi" : "Edit Wi-Fi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert("Couldn’t save", isPresented: errorPresented) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(localError ?? "")
            }
        }
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { localError != nil },
            set: { if !$0 { localError = nil } }
        )
    }

    private func save() {
        do {
            try wifi.save(draft)
            dismiss()
        } catch {
            localError = error.localizedDescription
        }
    }
}
