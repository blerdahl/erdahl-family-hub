import AppIntents
import Foundation
import WidgetKit

/// Logs a feed with one tap, repeating the amount and type
/// `BrightDoorWidgetSnapshot` carries as "last used" (so if Ben logged a
/// 4 oz bottle last, tapping Feed again logs another 4 oz bottle) rather
/// than asking for an amount — a widget button can't present a form. Falls
/// back to a 4 oz bottle the first time, before anything has ever been
/// logged.
///
/// Runs in the widget extension's own process (the default for a plain
/// `AppIntent`): it only ever touches the app group container, so it never
/// needs the app running. See `BrightDoorWidgetShared.swift` for why that's
/// also the only thing `StartStopSleepIntent` can safely do outside the
/// parts that specifically require `LiveActivityIntent`.
struct LogFeedIntent: AppIntent {
    static var title: LocalizedStringResource = "Log a Feed"
    static var description = IntentDescription("Logs a feed using the same amount and type as last time.")
    static var openAppWhenRun = false

    /// Which kid to log for. A widget configured with `SelectChildIntent`
    /// passes its chosen `ChildEntity` in; left nil, this falls back to
    /// `BrightDoorWidgetStore.defaultChildID()` — the app's currently
    /// selected kid.
    @Parameter(title: "Child")
    var child: ChildEntity?

    init() {}

    init(child: ChildEntity?) {
        self.child = child
    }

    func perform() async throws -> some IntentResult {
        guard let childID = child?.id ?? BrightDoorWidgetStore.defaultChildID(),
              let snapshot = BrightDoorWidgetStore.read(childID: childID) else {
            return .result()
        }
        let now = Date()
        let feedKindRaw = snapshot.lastFeedKindRaw ?? "bottle"
        let isDefaultBottle = snapshot.lastFeedKindRaw == nil
        let fields = PendingWidgetFeedFields(
            feedKindRaw: feedKindRaw,
            bottleAmount: snapshot.lastFeedBottleAmount ?? (isDefaultBottle ? 4 : nil),
            bottleUnitRaw: snapshot.lastFeedBottleUnitRaw ?? (isDefaultBottle ? "oz" : nil),
            leftSeconds: snapshot.lastFeedLeftSeconds,
            rightSeconds: snapshot.lastFeedRightSeconds
        )

        BrightDoorPendingLogStore.append(
            PendingWidgetLogEntry(id: UUID().uuidString, kidID: childID, action: .feed, at: now, feed: fields)
        )

        let amountText = BrightDoorFeedText.amount(
            feedKindRaw: fields.feedKindRaw,
            bottleAmount: fields.bottleAmount,
            bottleUnitRaw: fields.bottleUnitRaw,
            leftSeconds: fields.leftSeconds,
            rightSeconds: fields.rightSeconds
        )
        let timeText = BrightDoorTimeText.short(now)
        let confirmation: String
        switch fields.feedKindRaw {
        case "bottle":
            confirmation = amountText.map { "Logged \($0) bottle \(timeText)" } ?? "Logged a bottle \(timeText)"
        case "breast":
            confirmation = amountText.map { "Logged \($0) breast \(timeText)" } ?? "Logged a feed \(timeText)"
        default:
            confirmation = "Logged solids \(timeText)"
        }

        var updated = snapshot
        updated.lastFeedAt = now
        updated.lastFeedAmountText = amountText
        updated.lastFeedKindRaw = fields.feedKindRaw
        updated.lastFeedBottleAmount = fields.bottleAmount
        updated.lastFeedBottleUnitRaw = fields.bottleUnitRaw
        updated.lastFeedLeftSeconds = fields.leftSeconds
        updated.lastFeedRightSeconds = fields.rightSeconds
        updated.updatedAt = now
        updated.confirmationText = confirmation
        BrightDoorWidgetStore.write(updated, forChildID: childID)
        BrightDoorWidgetReload.reload([.status, .feed, .quickLog])
        return .result()
    }
}

/// Widget-facing diaper kind, labeled the same way the Kids tab's quick
/// diaper picker is ("Wet"/"Dirty"/"Both") rather than `JackDiaperKind`'s
/// own `.title` ("Pee"/"Poo"), which the status widget shows instead —
/// `nativeLogKindRaw` is what actually gets decoded back into a
/// `JackDiaperKind` once the app drains this.
enum BrightDoorDiaperKind: String, AppEnum {
    case wet
    case dirty
    case both

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Diaper Kind"
    static var caseDisplayRepresentations: [BrightDoorDiaperKind: DisplayRepresentation] = [
        .wet: "Wet",
        .dirty: "Dirty",
        .both: "Both"
    ]

    /// `JackDiaperKind`'s rawValue ("pee"/"poo"/"both").
    var nativeLogKindRaw: String {
        switch self {
        case .wet: return "pee"
        case .dirty: return "poo"
        case .both: return "both"
        }
    }

    var displayLabel: String {
        switch self {
        case .wet: return "Wet"
        case .dirty: return "Dirty"
        case .both: return "Both"
        }
    }
}

/// Logs a diaper change with one tap — a fixed kind, not a form, since
/// that's all a widget button can offer. The Quick Log widget wires a
/// separate button for each of Wet and Dirty; `.both` exists for
/// completeness (and any future Shortcuts use) even though no button picks
/// it today.
struct LogDiaperIntent: AppIntent {
    static var title: LocalizedStringResource = "Log a Diaper"
    static var description = IntentDescription("Logs a wet, dirty, or both diaper change.")
    static var openAppWhenRun = false

    @Parameter(title: "Kind")
    var kind: BrightDoorDiaperKind

    /// Which kid to log for — same fallback as `LogFeedIntent.child`.
    @Parameter(title: "Child")
    var child: ChildEntity?

    init() {
        kind = .wet
    }

    init(kind: BrightDoorDiaperKind, child: ChildEntity? = nil) {
        self.kind = kind
        self.child = child
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Log a \(\.$kind) diaper")
    }

    func perform() async throws -> some IntentResult {
        guard let childID = child?.id ?? BrightDoorWidgetStore.defaultChildID(),
              let snapshot = BrightDoorWidgetStore.read(childID: childID) else {
            return .result()
        }
        let now = Date()
        BrightDoorPendingLogStore.append(
            PendingWidgetLogEntry(id: UUID().uuidString, kidID: childID, action: .diaper, at: now, diaperKindRaw: kind.nativeLogKindRaw)
        )

        var updated = snapshot
        updated.lastDiaperAt = now
        updated.lastDiaperKind = kind.displayLabel
        updated.updatedAt = now
        updated.confirmationText = "Logged \(kind.displayLabel) diaper \(BrightDoorTimeText.short(now))"
        BrightDoorWidgetStore.write(updated, forChildID: childID)
        BrightDoorWidgetReload.reload([.status, .diaper, .quickLog])
        return .result()
    }
}
