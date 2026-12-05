import SwiftUI

/// Shared kid switcher — a row of tappable chips, one per kid — replacing
/// the plain segmented `Picker` that used to live on both Home's "<Name>
/// now" card (`HearthNowCard`) and the Kids tab's own header (`JackView`).
/// Chips scroll horizontally so every kid stays reachable; the row clips
/// to its container so a long name can never spill past a card border
/// (TestFlight 10701 four-kid Home: "Maximiliana Alexandra"). A long
/// label shrinks with `minimumScaleFactor` before it would overflow the
/// chip itself.
struct SageKidSwitcher: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var kids: [FamilyKidProfile]
    @Binding var selection: String

    /// Default chip height. Accessibility sizes get a little more room
    /// so a scaled-down name stays readable, without letting the row
    /// grow enough to blow out the Home card.
    private var chipHeight: CGFloat { dynamicTypeSize.isAccessibilitySize ? 44 : 36 }

    @Environment(\.hubSectionStyle) private var sectionStyle

    var body: some View {
        switch sectionStyle {
        case .card: chipBody
        case .editorial, .glass: textTabBody
        }
    }

    /// Editorial Home (round 4): names as text tabs — the selected one in
    /// ink with a short accent underline — instead of filled capsules.
    private var textTabBody: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: HubSpace.l) {
                ForEach(kids) { kid in
                    let isSelected = kid.id == selection
                    Button {
                        selection = kid.id
                    } label: {
                        VStack(alignment: .leading, spacing: HubSpace.xs) {
                            Text(displayName(kid))
                                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? HubColor.ink : HubColor.textSecondary)
                                .lineLimit(1)
                            Rectangle()
                                .fill(isSelected ? HubColor.homeAccent : Color.clear)
                                .frame(height: 1.5)
                        }
                        .fixedSize()
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .accessibilityIdentifier("kid-switcher")
    }

    private var chipBody: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(kids) { kid in
                    chip(for: kid)
                }
            }
            // Leading/trailing air so a chip isn't sheared mid-letter
            // against the card's own border at either end of the row.
            .padding(.horizontal, 4)
        }
        .frame(height: chipHeight)
        // The screenshot UI test finds this switcher by identifier, then
        // taps each of its own `buttons` in turn — the chips below have to
        // stay individual `Button`s (not a single `Picker`/segmented
        // control) for that to keep working.
        .accessibilityIdentifier("kid-switcher")
    }

    private func chip(for kid: FamilyKidProfile) -> some View {
        let isSelected = kid.id == selection
        return Button {
            selection = kid.id
        } label: {
            Text(displayName(kid))
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 14)
                .frame(height: chipHeight)
                .foregroundStyle(isSelected ? .white : HubColor.ink)
                .background(fill(isSelected: isSelected), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func displayName(_ kid: FamilyKidProfile) -> String {
        kid.name.nilIfBlank ?? "Child"
    }

    // Dark mode only — same `deepened` bump `SagePrimaryButtonStyle` uses
    // for its own white-on-sage fill; the muted dark-mode sage token is too
    // light on its own for a white label to clear ~4.5:1. Unselected chips
    // use the system's own adaptive fill, same as `FilterChip`.
    private func fill(isSelected: Bool) -> Color {
        guard isSelected else { return Color(.tertiarySystemFill) }
        return colorScheme == .dark ? HubColor.sage.deepened(by: 0.2, scheme: .dark) : HubColor.sage
    }
}
