import SwiftUI

/// Shared kid switcher — a row of tappable chips, one per kid — replacing
/// the plain segmented `Picker` that used to live on both Home's "<Name>
/// now" card (`HearthNowCard`) and the Kids tab's own header (`JackView`).
/// A segmented control divides its width evenly across every segment and
/// truncates whatever doesn't fit ("Maximilian..." for a four-kid family
/// with a long name); a horizontally scrolling row of chips never
/// truncates — a long name's chip just grows wider and the row scrolls to
/// it instead of clipping, and it keeps working the same way at any
/// Dynamic Type size.
struct SageKidSwitcher: View {
    @Environment(\.colorScheme) private var colorScheme
    var kids: [FamilyKidProfile]
    @Binding var selection: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(kids) { kid in
                    chip(for: kid)
                }
            }
        }
        .scrollClipDisabled()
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
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minHeight: 36)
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
