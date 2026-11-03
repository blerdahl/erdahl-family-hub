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
