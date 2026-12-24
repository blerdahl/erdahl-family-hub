import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Minimal Share Extension host for "Share to BrightDoor".
/// Reads a shared URL or recipe text from Safari, Pinterest, TikTok, or Notes,
/// saves it to the shared App Group container, and hands off to the main app
/// on its next foreground.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        let rootView = ShareRecipeExtensionView(
            loadSharedItem: { [weak self] in
                await self?.extractSharedRecipe()
            },
            onSave: { pending in
                BrightDoorSharedRecipeStore.save(pending)
            },
            onComplete: { [weak self] in
                self?.extensionContext?.completeRequest(returningItems: nil)
            },
            onCancel: { [weak self] in
                let error = NSError(domain: "BrightDoorShareExtension", code: NSUserCancelledError)
                self?.extensionContext?.cancelRequest(withError: error)
            }
        )

        let host = UIHostingController(rootView: rootView)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        host.didMove(toParent: self)
    }

    @MainActor
    private func extractSharedRecipe() async -> PendingSharedRecipe? {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
            return nil
        }

        // 1. Prefer a shared web URL first.
        for item in items {
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let urlString = await loadURLString(from: provider) {
                    return PendingSharedRecipe(kind: .url, value: urlString, createdAt: Date())
                }
            }
        }

        // 2. Fall back to shared plain text (extracting an embedded link if present,
        //    which is how TikTok and Pinterest often share).
        for item in items {
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                   let text = await loadPlainText(from: provider) {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { continue }
                    if let urlString = BrightDoorSharedRecipeStore.firstHTTPURLString(in: trimmed) {
                        return PendingSharedRecipe(kind: .url, value: urlString, createdAt: Date())
                    }
                    return PendingSharedRecipe(kind: .text, value: trimmed, createdAt: Date())
                }
            }
        }

        return nil
    }

    private func loadURLString(from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                if let url = item as? URL {
                    let scheme = url.scheme?.lowercased() ?? ""
                    if scheme == "http" || scheme == "https" {
                        continuation.resume(returning: url.absoluteString)
                        return
                    }
                } else if let str = item as? String,
                          let found = BrightDoorSharedRecipeStore.firstHTTPURLString(in: str) {
                    continuation.resume(returning: found)
                    return
                } else if let data = item as? Data,
                          let str = String(data: data, encoding: .utf8),
                          let found = BrightDoorSharedRecipeStore.firstHTTPURLString(in: str) {
                    continuation.resume(returning: found)
                    return
                }
                continuation.resume(returning: nil)
            }
        }
    }

    private func loadPlainText(from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                if let str = item as? String {
                    continuation.resume(returning: str)
                    return
                }
                if let data = item as? Data, let str = String(data: data, encoding: .utf8) {
                    continuation.resume(returning: str)
                    return
                }
                continuation.resume(returning: nil)
            }
        }
    }
}

private struct ShareRecipeExtensionView: View {
    enum Phase {
        case loading
        case ready(PendingSharedRecipe)
        case saved
        case empty
    }

    let loadSharedItem: () async -> PendingSharedRecipe?
    let onSave: (PendingSharedRecipe) -> Void
    let onComplete: () -> Void
    let onCancel: () -> Void

    @State private var phase: Phase = .loading

    private let sage = Color(red: 0.36, green: 0.48, blue: 0.41)
    private let cream = Color(red: 0.97, green: 0.96, blue: 0.93)

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                switch phase {
                case .loading:
                    ProgressView("Reading recipe…")
                        .padding(.top, 32)
                case .ready(let pending):
                    VStack(alignment: .leading, spacing: 12) {
                        Label(
                            pending.kind == .url ? "Recipe link" : "Recipe text",
                            systemImage: pending.kind == .url ? "link" : "text.alignleft"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(sage)

                        Text(pending.value)
                            .font(.callout)
                            .lineLimit(4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

                        Text("BrightDoor will find the ingredients and let you review them before adding to Groceries.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)

                    Button {
                        onSave(pending)
                        phase = .saved
                    } label: {
                        Text("Send to BrightDoor")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(sage)

                case .saved:
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(sage)
                        Text("Ready in BrightDoor")
                            .font(.headline)
                        Text("Open BrightDoor to review the ingredients and add them to Groceries.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 20)

                    Button {
                        onComplete()
                    } label: {
                        Text("Done")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(sage)

                case .empty:
                    VStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 36))
                            .foregroundStyle(.secondary)
                        Text("Nothing to import")
                            .font(.headline)
                        Text("Share a recipe link or ingredient text to add items to BrightDoor.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 20)

                    Button("Close", action: onCancel)
                        .buttonStyle(.bordered)
                }

                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(cream.ignoresSafeArea())
            .navigationTitle("BrightDoor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if case .saved = phase {
                        EmptyView()
                    } else {
                        Button("Cancel", action: onCancel)
                    }
                }
            }
        }
        .task {
            if let pending = await loadSharedItem() {
                phase = .ready(pending)
            } else {
                phase = .empty
            }
        }
    }
}
