import SwiftUI
import UIKit

enum HubColor {
    static let canvas = Color("HubCanvas")
    static let card = Color("HubCard")
    static let ben = Color("HubBen")
    static let jordyn = Color("HubJordyn")
}

enum HubAppearance {
    static func install() {
        let canvas = UIColor(named: "HubCanvas")
        let card = UIColor(named: "HubCard")
        if let canvas {
            UITableView.appearance().backgroundColor = canvas
            UICollectionView.appearance().backgroundColor = canvas
        }
        if let card {
            UITableViewCell.appearance().backgroundColor = card
        }
    }
}

extension HouseholdPerson {
    var color: Color {
        switch self {
        case .ben:
            return HubColor.ben
        case .jordyn:
            return HubColor.jordyn
        }
    }
}

extension EventCalendarBadge {
    /// Ben’s and Jordyn’s calendars keep their person color. Everything else keeps the calendar color.
    var personColor: Color {
        if let person = HouseholdAppearance.person(namedIn: title) {
            return person.color
        }
        return tint
    }
}

extension CalendarEventItem {
    var personMarker: Color? {
        let titles = badges.isEmpty ? [calendarTitle] : badges.map(\.title)
        guard let person = HouseholdAppearance.owner(in: titles) else { return nil }
        return person.color
    }
}

struct AssigneeChip: View {
    var person: HouseholdPerson

    var body: some View {
        Text(person.rawValue)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(person.color.opacity(0.18), in: Capsule())
            .foregroundStyle(person.color)
    }
}

extension View {
    func hubCanvas() -> some View {
        scrollContentBackground(.hidden)
            .background(HubColor.canvas)
    }
}

@MainActor
protocol HubErrorReporting: AnyObject {
    var errorMessage: String? { get set }
}

extension HubErrorReporting {
    func report(_ error: Error) {
        errorMessage = error.localizedDescription
    }
}

enum HouseholdAppearance {
    /// A calendar whose name is Ben or Jordyn, as a whole word.
    /// “Benjamin” and “Birthday” do not count. Both names in one title is unknown.
    static func person(namedIn text: String) -> HouseholdPerson? {
        let folded = text.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        let words = folded.split { !$0.isLetter }.map(String.init)
        let hasJordyn = words.contains("jordyn")
        let hasBen = words.contains("ben")
        if hasJordyn && hasBen {
            return nil
        }
        if hasJordyn {
            return .jordyn
        }
        if hasBen {
            return .ben
        }
        return nil
    }

    static func owner(in titles: [String]) -> HouseholdPerson? {
        var found: HouseholdPerson?
        for title in titles {
            guard let person = person(namedIn: title) else { continue }
            if let found, found != person {
                return nil
            }
            found = person
        }
        return found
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
        .background(HubColor.canvas)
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
        .background(HubColor.canvas)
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
