import SwiftUI
import UIKit

@MainActor
protocol HubErrorReporting: AnyObject {
    var errorMessage: String? { get set }
}

extension HubErrorReporting {
    func report(_ error: Error) {
        errorMessage = error.localizedDescription
    }
}

enum Haptics {
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

enum PhoneActions {
    @discardableResult
    static func call(_ number: String) -> Bool {
        open(scheme: "tel", number: number)
    }

    @discardableResult
    static func text(_ number: String) -> Bool {
        open(scheme: "sms", number: number)
    }

    private static func open(scheme: String, number: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "+0123456789*#")
        let cleaned = number.unicodeScalars.filter { allowed.contains($0) }.map(String.init).joined()
        guard !cleaned.isEmpty, let url = URL(string: "\(scheme):\(cleaned)") else { return false }
        guard UIApplication.shared.canOpenURL(url) else { return false }
        UIApplication.shared.open(url)
        return true
    }
}

func openSystemSettings() {
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
    UIApplication.shared.open(url)
}

struct LoadingState: View {
    var title: String

    var body: some View {
        VStack(spacing: 14) {
            ProgressView()
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }
}

struct AccessPrompt: View {
    var title: String
    var systemImage: String
    var message: String
    var access: HubAccess
    var request: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(message)
        } actions: {
            switch access {
            case .notDetermined:
                Button("Continue", action: request)
                    .buttonStyle(.borderedProminent)
            case .denied, .writeOnly:
                Button("Open Settings", action: openSystemSettings)
                    .buttonStyle(.borderedProminent)
            case .restricted:
                Text("Access is restricted on this iPhone, for example by Screen Time.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            case .granted:
                EmptyView()
            }
        }
        .background(Color(.systemGroupedBackground))
    }
}

struct FilterChip: View {
    @Environment(\.colorScheme) private var colorScheme

    var title: String
    var isSelected: Bool
    var badge: Int?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                if let badge, badge > 0 {
                    Text("\(badge)")
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(badgeBackground, in: Capsule())
                }
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(isSelected ? Color.accentColor : Color(.tertiarySystemFill), in: Capsule())
            .foregroundStyle(isSelected ? selectedText : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var selectedText: Color {
        colorScheme == .dark ? Color.black.opacity(0.88) : Color.white
    }

    private var badgeBackground: Color {
        if isSelected {
            return colorScheme == .dark ? Color.black.opacity(0.18) : Color.white.opacity(0.22)
        }
        return Color.red.opacity(0.16)
    }
}

struct Avatar: View {
    var contact: FamilyContact
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let data = contact.thumbnail, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Circle()
                    .fill(Color.accentColor.opacity(0.16))
                    .overlay {
                        Text(contact.initials)
                            .font(size >= 64 ? .title.weight(.semibold) : .headline)
                            .foregroundStyle(Color.accentColor)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

extension View {
    func infoAlert(_ message: Binding<String?>) -> some View {
        alert(
            "Reminders",
            isPresented: Binding(
                get: { message.wrappedValue != nil },
                set: { if !$0 { message.wrappedValue = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
