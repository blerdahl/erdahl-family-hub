import AppIntents
import Foundation

/// Logs a feed without opening BrightDoor. Widget buttons, Siri, Shortcuts,
/// and the Action Button all run this same type: it only touches the app
/// group container (pending log + snapshot), which is the only write both
/// the app process and the widget extension can share. The app turns the
/// queue into a real Kids-tab entry the next time it is foregrounded — see
/// `JackNativeLogStore.drainPendingWidgetLogs()`.
///
/// Ounces defaults to 0, which repeats the last feed (amount, unit, and
/// type) the way the widget button does, including a 4 oz bottle the first
/// time. Any positive number logs a bottle of that many ounces instead.
/// Siri can say the number because the parameter has a default, which App
/// Shortcut phrases require.
struct LogFeedIntent: AppIntent {
    static var title: LocalizedStringResource = "Log a Feed"
    static var description = IntentDescription("Logs a feed for the selected child, or a chosen child. Leave ounces at 0 to repeat the last feed. Any other number logs a bottle of that many ounces.")
    static var openAppWhenRun = false

    /// Which kid to log for. A widget configured with `SelectChildIntent`
    /// passes its chosen `ChildEntity` in. Left nil, this uses the app's
    /// currently selected kid (`BrightDoorWidgetStore.defaultChildID()`).
    @Parameter(title: "Child", requestValueDialog: IntentDialog("Which child?"))
    var child: ChildEntity?

    /// Bottle size in ounces. 0 means "repeat the last feed".
    @Parameter(
        title: "Ounces",
        default: 0,
        requestValueDialog: IntentDialog("How many ounces?")
    )
    var amount: Double

    init() {
        amount = 0
    }

    init(child: ChildEntity?, amount: Double = 0) {
        self.child = child
        self.amount = amount
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$amount) ounces") {
            \.$child
        }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = BrightDoorFeedLogging.perform(child: child, ounces: amount)
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

enum BrightDoorFeedLogging {
    /// Positive finite ounces log a bottle of that many ounces. Anything else
    /// repeats the snapshot's last feed, or a 4 oz bottle when nothing has
    /// been logged yet.
    static func resolvedFields(snapshot: BrightDoorWidgetSnapshot, ounces: Double) -> PendingWidgetFeedFields {
        if ounces.isFinite, ounces > 0 {
            return PendingWidgetFeedFields(
                feedKindRaw: "bottle",
                bottleAmount: ounces,
                bottleUnitRaw: "oz",
                leftSeconds: nil,
                rightSeconds: nil
            )
        }
        let feedKindRaw = snapshot.lastFeedKindRaw ?? "bottle"
        let isDefaultBottle = snapshot.lastFeedKindRaw == nil
        return PendingWidgetFeedFields(
            feedKindRaw: feedKindRaw,
            bottleAmount: snapshot.lastFeedBottleAmount ?? (isDefaultBottle ? 4 : nil),
            bottleUnitRaw: snapshot.lastFeedBottleUnitRaw ?? (isDefaultBottle ? "oz" : nil),
            leftSeconds: snapshot.lastFeedLeftSeconds,
            rightSeconds: snapshot.lastFeedRightSeconds
        )
    }

    static func confirmation(fields: PendingWidgetFeedFields, childName: String, timeText: String) -> String {
        let name = BrightDoorSpokenName.inline(childName)
        let amountText = BrightDoorFeedText.amount(
            feedKindRaw: fields.feedKindRaw,
            bottleAmount: fields.bottleAmount,
            bottleUnitRaw: fields.bottleUnitRaw,
            leftSeconds: fields.leftSeconds,
            rightSeconds: fields.rightSeconds
        )
        let detail: String
        switch fields.feedKindRaw {
        case "bottle":
            detail = amountText.map { "a \($0) bottle" } ?? "a bottle"
        case "breast":
            detail = amountText.map { "nursing (\($0))" } ?? "nursing"
        default:
            detail = "solids"
        }
        return "Logged \(detail) for \(name) at \(timeText)."
    }

    /// Anything past this is a typo in Shortcuts, not a bottle — and a
    /// huge value would later trap formatting it (`String(Int(amount))`).
    static let maxOunces: Double = 200

    static func perform(child: ChildEntity?, ounces: Double, now: Date = Date()) -> String {
        guard let resolved = BrightDoorIntentChild.resolve(child) else {
            return BrightDoorIntentChild.unavailableMessage(for: child)
        }
        if ounces.isFinite, ounces > maxOunces {
            return "That's more than \(Int(maxOunces)) ounces, so nothing was logged. Try a smaller amount."
        }
        let fields = resolvedFields(snapshot: resolved.snapshot, ounces: ounces)
        let message = confirmation(
            fields: fields,
            childName: resolved.snapshot.childName,
            timeText: BrightDoorTimeText.short(now)
        )
        BrightDoorPendingLogStore.append(
            PendingWidgetLogEntry(id: UUID().uuidString, kidID: resolved.id, action: .feed, at: now, feed: fields)
        )
        var updated = resolved.snapshot
        updated.childID = updated.childID ?? resolved.id
        updated.lastFeedAt = now
        updated.lastFeedAmountText = BrightDoorFeedText.amount(
            feedKindRaw: fields.feedKindRaw,
            bottleAmount: fields.bottleAmount,
            bottleUnitRaw: fields.bottleUnitRaw,
            leftSeconds: fields.leftSeconds,
            rightSeconds: fields.rightSeconds
        )
        updated.lastFeedKindRaw = fields.feedKindRaw
        updated.lastFeedBottleAmount = fields.bottleAmount
        updated.lastFeedBottleUnitRaw = fields.bottleUnitRaw
        updated.lastFeedLeftSeconds = fields.leftSeconds
        updated.lastFeedRightSeconds = fields.rightSeconds
        updated.updatedAt = now
        updated.confirmationText = message
        BrightDoorWidgetStore.write(updated, forChildID: resolved.id)
        BrightDoorWidgetReload.reload([.status, .feed, .quickLog])
        return message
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
        .wet: DisplayRepresentation(title: "Wet", synonyms: ["Pee"]),
        .dirty: DisplayRepresentation(title: "Dirty", synonyms: ["Poo"]),
        .both: DisplayRepresentation(title: "Both", synonyms: ["Wet and dirty"])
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

    /// Lowercase, for spoken confirmation.
    var spokenLabel: String {
        switch self {
        case .wet: return "wet"
        case .dirty: return "dirty"
        case .both: return "wet and dirty"
        }
    }
}

/// Logs a diaper change without opening BrightDoor. The Quick Log widget
/// passes Wet or Dirty explicitly. Siri and the Action Button use the kind
/// parameter, which defaults to wet so a one-tap Action Button still logs
/// something when nobody says "dirty" or "both".
struct LogDiaperIntent: AppIntent {
    static var title: LocalizedStringResource = "Log a Diaper"
    static var description = IntentDescription("Logs a wet, dirty, or both diaper for the selected child, or a chosen child. Defaults to wet.")
    static var openAppWhenRun = false

    @Parameter(
        title: "Kind",
        default: .wet,
        requestValueDialog: IntentDialog("Wet, dirty, or both?")
    )
    var kind: BrightDoorDiaperKind

    /// Which kid to log for — same fallback as `LogFeedIntent.child`.
    @Parameter(title: "Child", requestValueDialog: IntentDialog("Which child?"))
    var child: ChildEntity?

    init() {
        kind = .wet
    }

    init(kind: BrightDoorDiaperKind, child: ChildEntity? = nil) {
        self.kind = kind
        self.child = child
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Log a \(\.$kind) diaper") {
            \.$child
        }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = BrightDoorDiaperLogging.perform(kind: kind, child: child)
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

enum BrightDoorDiaperLogging {
    static func confirmation(kind: BrightDoorDiaperKind, childName: String, timeText: String) -> String {
        let name = BrightDoorSpokenName.inline(childName)
        return "Logged a \(kind.spokenLabel) diaper for \(name) at \(timeText)."
    }

    static func perform(kind: BrightDoorDiaperKind, child: ChildEntity?, now: Date = Date()) -> String {
        guard let resolved = BrightDoorIntentChild.resolve(child) else {
            return BrightDoorIntentChild.unavailableMessage(for: child)
        }
        let message = confirmation(kind: kind, childName: resolved.snapshot.childName, timeText: BrightDoorTimeText.short(now))
        BrightDoorPendingLogStore.append(
            PendingWidgetLogEntry(
                id: UUID().uuidString,
                kidID: resolved.id,
                action: .diaper,
                at: now,
                diaperKindRaw: kind.nativeLogKindRaw
            )
        )
        var updated = resolved.snapshot
        updated.childID = updated.childID ?? resolved.id
        updated.lastDiaperAt = now
        updated.lastDiaperKind = kind.displayLabel
        updated.updatedAt = now
        updated.confirmationText = message
        BrightDoorWidgetStore.write(updated, forChildID: resolved.id)
        BrightDoorWidgetReload.reload([.status, .diaper, .quickLog])
        return message
    }
}
