import SwiftUI
import UIKit

/// Hearth theme semantic colors. `canvas`/`card` are the warm cream (light)
/// and espresso (dark) surfaces; `terracotta`/`sage` are the two accent
/// colors; `ink`/`muted` are the primary and secondary text colors. Each has
/// a light and dark variant defined in Assets.xcassets.
enum HubColor {
    static let canvas = Color("HubCanvas")
    static let card = Color("HubCard")
    static let ben = Color("HubBen")
    static let jordyn = Color("HubJordyn")
    static let terracotta = Color("HubTerracotta")
    static let sage = Color("HubSage")
    static let ink = Color("HubInk")
    static let muted = Color("HubMuted")
}

/// Hearth typography: New York serif for headlines/display text, SF Rounded
/// for body text. Both use `Font.system(_:design:)` so Dynamic Type scaling
/// is preserved.
enum HearthFont {
    static func headline(_ style: Font.TextStyle = .headline) -> Font {
        .system(style, design: .serif)
    }

    static func body(_ style: Font.TextStyle = .body) -> Font {
        .system(style, design: .rounded)
    }
}

extension View {
    /// Applies the Hearth headline typeface (New York serif) to this view's text.
    func hearthHeadlineFont() -> some View {
        fontDesign(.serif)
    }

    /// Applies the Hearth body typeface (SF Rounded) to this view's text.
    func hearthBodyFont() -> some View {
        fontDesign(.rounded)
    }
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
    func color(in adults: [FamilyAdultProfile]) -> Color {
        adults.first(where: { $0.id == rawValue })?.color.color ?? Color.secondary
    }
}

extension FamilyMemberColor {
    var color: Color {
        switch self {
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .teal: return .teal
        case .blue: return .blue
        case .indigo: return .indigo
        case .purple: return .purple
        case .pink: return .pink
        }
    }
}

/// A row of color swatches for picking a `FamilyAdultProfile`'s color,
/// shared by onboarding and the Family section in Settings.
struct FamilyColorPicker: View {
    @Binding var selection: FamilyMemberColor

    var body: some View {
        HStack(spacing: 10) {
            ForEach(FamilyMemberColor.allCases) { option in
                Button {
                    selection = option
                } label: {
                    Circle()
                        .fill(option.color)
                        .frame(width: 28, height: 28)
                        .overlay {
                            if selection == option {
                                Circle().strokeBorder(Color.primary, lineWidth: 2)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(selection == option ? .isSelected : [])
            }
        }
    }
}

extension EventCalendarBadge {
    /// A calendar named after one of the family's adults keeps that adult's
    /// color. Everything else keeps the calendar color.
    func personColor(adults: [FamilyAdultProfile]) -> Color {
        if let person = HouseholdAppearance.person(namedIn: title, adults: adults) {
            return person.color(in: adults)
        }
        return tint
    }
}

extension CalendarEventItem {
    func personMarker(adults: [FamilyAdultProfile]) -> Color? {
        let titles = badges.isEmpty ? [calendarTitle] : badges.map(\.title)
        guard let person = HouseholdAppearance.owner(in: titles, adults: adults) else { return nil }
        return person.color(in: adults)
    }
}

struct AssigneeChip: View {
    var person: HouseholdPerson
    var adults: [FamilyAdultProfile]

    var body: some View {
        Text(person.name(in: adults))
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(person.color(in: adults).opacity(0.18), in: Capsule())
            .foregroundStyle(person.color(in: adults))
    }
}

/// The Hearth app-wide background: a warm cream (or espresso, in dark mode)
/// canvas with a subtle terracotta/sage wash, like a sheet of paper rather
/// than a flat fill.
struct HubBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    private var gradientColors: [Color] {
        [HubColor.terracotta.opacity(colorScheme == .dark ? 0.10 : 0.07), .clear, HubColor.sage.opacity(colorScheme == .dark ? 0.08 : 0.05)]
    }

    var body: some View {
        ZStack {
            HubColor.canvas
            LinearGradient(
                colors: gradientColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .ignoresSafeArea()
    }
}

extension View {
    func hubCanvas() -> some View {
        scrollContentBackground(.hidden)
            .background(HubBackground())
    }
}

/// Centers content and caps its width on iPad/regular-width layouts so text and
/// cards stay a comfortable reading width instead of stretching edge to edge.
struct HubReadableWidthModifier: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    var maxWidth: CGFloat

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: horizontalSizeClass == .regular ? maxWidth : .infinity)
            .frame(maxWidth: .infinity)
    }
}

extension View {
    func hubReadableWidth(_ maxWidth: CGFloat = 700) -> some View {
        modifier(HubReadableWidthModifier(maxWidth: maxWidth))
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
    /// A calendar whose name matches one of the family's adults, as a whole
    /// word (so “Benjamin” and “Birthday” do not count as “Ben”). More than
    /// one adult's name in one title is unknown.
    static func person(namedIn text: String, adults: [FamilyAdultProfile]) -> HouseholdPerson? {
        let folded = text.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        let words = Set(folded.split { !$0.isLetter }.map(String.init))
        let matches = adults.filter { adult in
            let foldedName = adult.name.folding(
                options: [.caseInsensitive, .diacriticInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
            return !foldedName.isEmpty && words.contains(foldedName)
        }
        guard matches.count == 1, let match = matches.first else { return nil }
        return HouseholdPerson(adultID: match.id)
    }

    static func owner(in titles: [String], adults: [FamilyAdultProfile]) -> HouseholdPerson? {
        var found: HouseholdPerson?
        for title in titles {
            guard let person = person(namedIn: title, adults: adults) else { continue }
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
        .background(HubBackground())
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
                Text("Access is restricted on this device.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            case .granted:
                EmptyView()
            }
        }
        .background(HubBackground())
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

struct HubCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var radius: CGFloat = 22

    func body(content: Content) -> some View {
        content
            .background(HubColor.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.32 : 0.07),
                radius: 12,
                y: 5
            )
    }
}

extension View {
    func hubCard(radius: CGFloat = 22) -> some View {
        modifier(HubCardModifier(radius: radius))
    }
}

/// The Hearth card treatment: a warm card fill, a soft shadow, and a dashed
/// "stitched" inset border for the heirloom-journal feel.
struct HearthCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var radius: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .background(HubColor.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius - 3, style: .continuous)
                    .strokeBorder(
                        HubColor.ink.opacity(colorScheme == .dark ? 0.22 : 0.14),
                        style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                    )
                    .padding(4)
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.35 : 0.08),
                radius: 14,
                y: 6
            )
    }
}

extension View {
    func hearthCard(radius: CGFloat = 20) -> some View {
        modifier(HearthCardModifier(radius: radius))
    }
}

/// A Hearth-styled card container: content laid out in a `VStack`, then
/// given the `hearthCard` treatment.
struct HearthCard<Content: View>: View {
    var radius: CGFloat = 20
    var spacing: CGFloat = 12
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hearthCard(radius: radius)
    }
}

/// A section header in the Hearth voice: a serif title, an optional terracotta
/// icon, and an optional muted subtitle.
struct HearthSectionHeader: View {
    var title: String
    var subtitle: String?
    var icon: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let icon {
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HubColor.terracotta)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(HearthFont.headline(.title3).weight(.semibold))
                    .foregroundStyle(HubColor.ink)
                if let subtitle {
                    Text(subtitle)
                        .font(HearthFont.body(.caption))
                        .foregroundStyle(HubColor.muted)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

struct HubSectionCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme

    var icon: String
    var title: String
    var tint: Color
    var trailing: (() -> AnyView)?
    @ViewBuilder var content: () -> Content

    init(icon: String, title: String, tint: Color, @ViewBuilder content: @escaping () -> Content) {
        self.icon = icon
        self.title = title
        self.tint = tint
        self.trailing = nil
        self.content = content
    }

    init<Trailing: View>(
        icon: String,
        title: String,
        tint: Color,
        @ViewBuilder trailing: @escaping () -> Trailing,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.icon = icon
        self.title = title
        self.tint = tint
        self.trailing = { AnyView(trailing()) }
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                if let trailing {
                    trailing()
                }
            }
            content()
        }
        .padding(16)
        .padding(.leading, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HubColor.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(tint)
                .frame(width: 5)
                .padding(.vertical, 12)
                .padding(.leading, 6)
        }
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.32 : 0.06), radius: 10, y: 4)
    }
}

struct SymbolBadge: View {
    var systemName: String
    var tint: Color
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.16), in: Circle())
            .accessibilityHidden(true)
    }
}

struct PersonMark: View {
    @Environment(FamilyProfileStore.self) private var familyProfile
    var person: HouseholdPerson
    var size: CGFloat = 26

    var body: some View {
        let adults = familyProfile.profile?.adults ?? []
        let name = person.name(in: adults)
        let color = person.color(in: adults)
        Text(String(name.prefix(1)))
            .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.18), in: Circle())
            .accessibilityLabel(name)
    }
}

struct HeroStat: View {
    var value: String
    var label: String
    var tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct ProgressRing: View {
    var progress: Double
    var tint: Color
    var lineWidth: CGFloat = 6

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.82), value: progress)
        .accessibilityHidden(true)
    }
}

struct CheckCircle: View {
    var isOn: Bool
    var accessibilityLabel: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: isOn)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(accessibilityLabel)
    }
}

struct HouseholdFilterBar: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Binding var filter: AssigneeFilter

    private var adults: [FamilyAdultProfile] {
        familyProfile.profile?.adults ?? []
    }

    private var segments: [AssigneeFilter] {
        [.all] + adults.map { AssigneeFilter.person(HouseholdPerson(adultID: $0.id)) } + [.unassigned]
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(segments) { item in
                segmentButton(item)
            }
        }
        .padding(3)
        .background(Color(.tertiarySystemFill), in: Capsule())
        .animation(.easeInOut(duration: 0.18), value: filter)
    }

    private func segmentButton(_ item: AssigneeFilter) -> some View {
        let selected = filter == item
        return Button {
            filter = item
        } label: {
            Text(title(for: item))
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(selected ? tint(for: item) : Color.clear, in: Capsule())
                .foregroundStyle(selected ? selectedText : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func title(for item: AssigneeFilter) -> String {
        switch item {
        case .all: return "All"
        case .unassigned: return "Unassigned"
        case .person(let person): return person.name(in: adults)
        }
    }

    private func tint(for item: AssigneeFilter) -> Color {
        switch item {
        case .person(let person):
            return person.color(in: adults)
        case .all, .unassigned:
            return Color.accentColor
        }
    }

    private var selectedText: Color {
        colorScheme == .dark ? Color.black.opacity(0.88) : Color.white
    }
}

struct HubEmptyState: View {
    var systemImage: String
    var message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 14) {
            SymbolBadge(systemName: systemImage, tint: Color.accentColor, size: 56)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}

struct AskFloatingButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "sparkles")
                .font(.system(size: 22, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.white)
                .frame(width: 58, height: 58)
                .background(
                    LinearGradient(
                        colors: [Color.accentColor, HubColor.jordyn],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: Circle()
                )
                .shadow(color: Color.accentColor.opacity(0.4), radius: 12, y: 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ask")
    }
}

struct InfoButton: View {
    var title: String
    var message: String
    @State private var show = false

    var body: some View {
        Button {
            show = true
        } label: {
            Image(systemName: "info.circle")
                .font(.body)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
        .sheet(isPresented: $show) {
            NavigationStack {
                ScrollView {
                    Text(message)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                }
                .background(HubBackground())
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { show = false }
                    }
                }
            }
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
    }
}

@MainActor
private struct HubPreviewModifier: ViewModifier {
    private let graph: AppGraph

    init() {
        graph = AppGraph(defaults: UserDefaults(suiteName: "ErdahlFamilyHubPreview") ?? .standard)
    }

    func body(content: Content) -> some View {
        content
            .environment(graph.settings)
            .environment(graph.reminders)
            .environment(graph.schedule)
            .environment(graph.family)
            .environment(graph.wifi)
            .environment(graph.jack)
            .environment(graph.navigation)
            .environment(graph.notifications)
            .environment(graph.weather)
            .environment(graph.jackGrowth)
            .environment(graph.jackSolids)
            .environment(graph.jackNativeLog)
            .environment(graph.jackVaccines)
            .environment(graph.jackHealth)
            .environment(graph.jackTeeth)
            .environment(graph.jackMemories)
            .environment(graph.jackSectionOrder)
            .environment(graph.milestonePhotos)
            .environment(graph.familyProfile)
            .environment(graph.familyCloud)
            .environment(graph.entitlements)
            .environment(graph.askUsage)
            .environmentObject(graph.familySync)
            .tint(.accentColor)
    }
}

extension View {
    func hubPreview() -> some View {
        modifier(HubPreviewModifier())
    }
}
