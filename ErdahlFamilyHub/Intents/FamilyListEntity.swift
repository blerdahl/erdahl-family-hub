import AppIntents
import Foundation

/// One of Ben and Jordyn's custom lists, as Siri/Shortcuts sees it — just
/// enough to let "Add to Costco in BrightDoor" target it by name (Siri then
/// asks for the item). Follows the
/// `ChildEntity`/`ChildEntityQuery` pattern in `BrightDoorChildEntity.swift`,
/// but reads through a fresh `FamilySyncStore`/`HouseholdListStore` pair
/// (`ShortcutActions.currentCustomLists()`) rather than the widget app-group
/// cache, since custom lists live in the household's CloudKit share, not
/// the widget snapshot. App-target only — nothing here is used by the
/// widget extension.
struct FamilyListEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "List"
    static var defaultQuery = FamilyListEntityQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct FamilyListEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [FamilyListEntity] {
        let lists = await ShortcutActions.currentCustomLists()
        return lists.filter { identifiers.contains($0.id) }.map { FamilyListEntity(id: $0.id, name: $0.name) }
    }

    func suggestedEntities() async throws -> [FamilyListEntity] {
        await ShortcutActions.currentCustomLists().map { FamilyListEntity(id: $0.id, name: $0.name) }
    }
}

extension FamilyListEntityQuery: EntityStringQuery {
    /// Exact names win; a partial match is the fallback, matching
    /// `ChildEntityQuery.entities(matching:)`.
    func entities(matching string: String) async throws -> [FamilyListEntity] {
        let query = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        let lists = await ShortcutActions.currentCustomLists()
        let exact = lists.filter {
            $0.name.compare(query, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        let matches = exact.isEmpty
            ? lists.filter {
                $0.name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                    || query.range(of: $0.name, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
            : exact
        return matches.map { FamilyListEntity(id: $0.id, name: $0.name) }
    }
}
