import AppIntents
import Foundation

/// A family kid, as the system (Shortcuts, widget configuration, Siri) sees
/// it — just enough to let someone pick which child a widget or intent acts
/// on. Backed by the roster the app keeps in the `group.com.erdahl.familyhub`
/// app group container (see `BrightDoorWidgetStore.writeChildren`), since
/// the widget extension can't reach `FamilyProfileStore` directly. Carries
/// dual target membership (app + `BrightDoorWidgets`, see project.pbxproj)
/// the same way `StartStopSleepIntent` does, since both targets reference it.
struct ChildEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Child"
    static var defaultQuery = ChildEntityQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct ChildEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [ChildEntity] {
        BrightDoorWidgetStore.readChildren()
            .filter { identifiers.contains($0.id) }
            .map { ChildEntity(id: $0.id, name: $0.name) }
    }

    func suggestedEntities() async throws -> [ChildEntity] {
        BrightDoorWidgetStore.readChildren().map { ChildEntity(id: $0.id, name: $0.name) }
    }
}

extension ChildEntityQuery: EntityStringQuery {
    /// Lets Siri and Shortcuts match a spoken or typed name to a kid from
    /// the roster the app wrote into the app group. Exact names win; a
    /// partial match is the fallback so "Ada" still resolves inside a
    /// longer phrase.
    func entities(matching string: String) async throws -> [ChildEntity] {
        let query = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        let children = BrightDoorWidgetStore.readChildren()
        let exact = children.filter {
            $0.name.compare(query, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        let matches = exact.isEmpty
            ? children.filter {
                $0.name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                    || query.range(of: $0.name, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
            : exact
        return matches.map { ChildEntity(id: $0.id, name: $0.name) }
    }
}

/// Spoken child name for intent dialogs. Never substitutes a particular
/// kid's name — an empty snapshot name becomes a generic fallback.
enum BrightDoorSpokenName {
    static func inline(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "your child" : trimmed
    }

    static func leading(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Your child" : trimmed
    }
}

/// Resolves which kid an intent should log for, and the snapshot that
/// holds that kid's last feed, diaper, and sleep. An explicit child only
/// matches that child's own snapshot, so one kid's last bottle is never
/// copied onto another.
enum BrightDoorIntentChild {
    static let missingMessage = "Open BrightDoor once so it knows which child to log."

    /// When the user named a specific child who is no longer in the family
    /// (or whose snapshot was pruned), "Open BrightDoor once so it knows
    /// which child" is misleading — they already chose one.
    static func unavailableMessage(for child: ChildEntity?) -> String {
        guard let child else { return missingMessage }
        let name = child.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "That child isn't in the family anymore." }
        return "\(name) isn't in the family anymore."
    }

    struct Resolved {
        var id: String
        var snapshot: BrightDoorWidgetSnapshot
        var inlineName: String
        var leadingName: String
    }

    static func resolve(_ child: ChildEntity?) -> Resolved? {
        if let requested = child?.id {
            guard let snapshot = BrightDoorWidgetStore.readExact(childID: requested) else { return nil }
            return make(id: requested, snapshot: snapshot)
        }
        if let defaultID = BrightDoorWidgetStore.defaultChildID(),
           let snapshot = BrightDoorWidgetStore.readExact(childID: defaultID) {
            return make(id: defaultID, snapshot: snapshot)
        }
        guard let snapshot = BrightDoorWidgetStore.read(childID: nil),
              let id = snapshot.childID, !id.isEmpty else { return nil }
        return make(id: id, snapshot: snapshot)
    }

    private static func make(id: String, snapshot: BrightDoorWidgetSnapshot) -> Resolved {
        Resolved(
            id: id,
            snapshot: snapshot,
            inlineName: BrightDoorSpokenName.inline(snapshot.childName),
            leadingName: BrightDoorSpokenName.leading(snapshot.childName)
        )
    }
}
