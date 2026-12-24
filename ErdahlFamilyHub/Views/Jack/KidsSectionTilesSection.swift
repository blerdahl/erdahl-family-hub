import SwiftUI

/// Tile grid for a child's growth, sleep, solids, vaccine, medicine, teeth, and
/// memories sections. Each tile links to that section's full content
/// instead of showing it inline, so the Kids tab stays short as more
/// tracking features get added.
///
/// Tiles are ordered by recent activity (`JackKidsSectionPlanner`): sections
/// logged in the last 7 days lead, most recent first; sections untouched
/// for 14+ days collapse into "More" underneath, unless they're currently
/// age-relevant (solids/teeth once a child is 4+ months); a manual pin always
/// wins and is synced through `FamilySyncStore` via `JackSectionOrderStore`.
struct KidsSectionTilesSection: View {
    @Environment(JackStore.self) private var jack
    @Environment(JackSectionOrderStore.self) private var order
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(JackNativeLogStore.self) private var nativeLog

    @State private var showingMore = false

    @Environment(\.hubIPadWide) private var iPadWide

    /// Two tiles per row on iPhone; iPad fits three per row.
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: iPadWide ? 3 : 2)
    }

    private var birthdate: Date? { familyProfile.kidBirthday ?? jack.birthdate }

    /// Only used for this grid's tile-ordering heuristic (is solids/teeth
    /// currently age-relevant enough to stay pinned above the "More"
    /// disclosure) — never shown to the user, so `0` (not age-relevant) is
    /// a safe, non-guessing default when the birthday is unknown.
    private var ageInMonths: Double {
        birthdate.map { WHOGrowthStandards.ageInMonths(birthdate: $0, date: jack.clock()) } ?? 0
    }

    private var lastActivity: [JackSectionKind: Date?] {
        [
            .growth: kidUpdate("growth:"),
            .sleep: sleepLastActivity,
            .solids: kidUpdate("solidfood:"),
            .vaccines: kidKeyedUpdate("vaccine:"),
            .medicine: [
                kidUpdate("medicinedose:"),
                kidUpdate("temperature:")
            ].compactMap { $0 }.max(),
            .teeth: kidKeyedUpdate("tooth:"),
            .memories: kidUpdate("memory:")
        ]
    }

    private var selectedKidID: String? { familyProfile.selectedKid?.id }

    /// Latest record for the selected kid, read from each payload's `kidID`.
    private func kidUpdate(_ prefix: String) -> Date? {
        order.latestUpdate(keyPrefix: prefix, kidID: selectedKidID, isFirstKid: familyProfile.isFirstKid(selectedKidID))
    }

    /// Vaccine and tooth keys already embed the kid: `vaccine:<kidID>:…`.
    private func kidKeyedUpdate(_ prefix: String) -> Date? {
        guard let selectedKidID else { return order.latestUpdate(keyPrefix: prefix) }
        return order.latestUpdate(keyPrefix: "\(prefix)\(selectedKidID):")
    }

    /// `jack` only tracks the first kid, so every other kid's Sleep tile
    /// reads that kid's own latest sleep log instead.
    private var sleepLastActivity: Date? {
        let kidID = familyProfile.selectedKid?.id
        if kidID == nil || familyProfile.isFirstKid(kidID) {
            return (jack.sleepPattern?.hasData == true) ? jack.clock() : nil
        }
        guard let kidID else { return nil }
        return nativeLog.sleepEvents(forKidID: kidID).map(\.end).max()
    }

    private var plan: JackKidsSectionPlan {
        JackKidsSectionPlanner.plan(
            lastActivity: lastActivity,
            pinned: order.pinned,
            ageInMonths: ageInMonths,
            now: jack.clock(),
            calendar: jack.calendar
        )
    }

    var body: some View {
        Section {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(plan.top) { kind in
                    tile(for: kind)
                }
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            .listRowBackground(Color.clear)

            if !plan.more.isEmpty {
                DisclosureGroup("More", isExpanded: $showingMore) {
                    ForEach(plan.more) { kind in
                        NavigationLink {
                            destination(for: kind)
                        } label: {
                            Label(kind.title, systemImage: kind.symbolName)
                        }
                        .contextMenu { pinMenu(for: kind) }
                    }
                }
            }
        } header: {
            Text("\(familyProfile.kidName)’s log")
        }
    }

    private func tile(for kind: JackSectionKind) -> some View {
        NavigationLink {
            destination(for: kind)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SymbolBadge(systemName: kind.symbolName, tint: kind.tint, size: 32)
                    Spacer()
                    if order.isPinned(kind) {
                        Image(systemName: "pin.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Text(kind.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(activityLabel(for: kind))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .hubCard(radius: 18)
        }
        .buttonStyle(.plain)
        .contextMenu { pinMenu(for: kind) }
    }

    @ViewBuilder
    private func pinMenu(for kind: JackSectionKind) -> some View {
        Button {
            Task { await order.togglePin(kind) }
        } label: {
            if order.isPinned(kind) {
                Label("Unpin", systemImage: "pin.slash")
            } else {
                Label("Pin to top", systemImage: "pin")
            }
        }
    }

    private func activityLabel(for kind: JackSectionKind) -> String {
        if let date = lastActivity[kind] ?? nil {
            return "Updated \(date.formatted(.relative(presentation: .named)))"
        }
        return "No logs yet"
    }

    @ViewBuilder
    private func destination(for kind: JackSectionKind) -> some View {
        List {
            switch kind {
            case .growth: GrowthSection()
            case .sleep: SleepSection()
            case .solids: SolidsSection()
            case .vaccines: VaccineSection()
            case .medicine: HealthSection()
            case .teeth: TeethSection()
            case .memories: MemoriesSection()
            }
            SageBottomSpacer()
        }
        .listStyle(.insetGrouped)
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .hubCanvas()
    }
}

private extension JackSectionKind {
    var symbolName: String {
        switch self {
        case .growth: "chart.line.uptrend.xyaxis"
        case .sleep: "moon.zzz.fill"
        case .solids: "fork.knife"
        case .vaccines: "syringe.fill"
        case .medicine: "pills.fill"
        case .teeth: "mouth.fill"
        case .memories: "photo.on.rectangle.angled"
        }
    }

    var tint: Color {
        switch self {
        case .growth: HubColor.sectionKids
        case .sleep: HubColor.accentSleep
        case .solids: Color("HubHoney")
        case .vaccines: HubColor.jordyn
        case .medicine: HubColor.ben
        case .teeth: HubColor.ochre
        case .memories: HubColor.plum
        }
    }
}
