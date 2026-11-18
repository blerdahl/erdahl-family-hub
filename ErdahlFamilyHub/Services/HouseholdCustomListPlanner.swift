import Foundation

/// SF Symbols a custom list's icon can be set to — a small fixed set rather
/// than a free-form symbol name field, so every icon this app writes is
/// guaranteed to render. `sanitized(_:)` is also what
/// `HouseholdListDefinition.init(from:)` runs an incoming payload's icon
/// string through, so a record written by some other build (or a future
/// one with a bigger set) still falls back to something valid here instead
/// of rendering nothing.
enum HouseholdCustomListIcon: String, CaseIterable {
    case cart = "cart.fill"
    case bag = "bag.fill"
    case basket = "basket.fill"
    case suitcase = "suitcase.fill"
    case shippingBox = "shippingbox.fill"
    case listBullet = "list.bullet"
    case star = "star.fill"
    case heart = "heart.fill"
    case gift = "gift.fill"
    case leaf = "leaf.fill"
    case car = "car.fill"
    case book = "book.fill"
    case tag = "tag.fill"
    case flag = "flag.fill"
    case mapPin = "mappin.circle.fill"
    /// Defaults for the two built-in lists (`BuiltInListDefaults`) — listed
    /// here, not just hardcoded strings, so the icon picker and `sanitized`
    /// both accept them like any other option.
    case house = "house"
    case checklist = "checklist"

    static let defaultSymbolName = HouseholdCustomListIcon.listBullet.rawValue

    static var allSymbolNames: [String] { allCases.map(\.rawValue) }

    static func isAllowed(_ symbolName: String) -> Bool {
        HouseholdCustomListIcon(rawValue: symbolName) != nil
    }

    /// `symbolName`, or `defaultSymbolName` when it's missing or not one of
    /// the allowed symbols.
    static func sanitized(_ symbolName: String?) -> String {
        guard let symbolName, isAllowed(symbolName) else { return defaultSymbolName }
        return symbolName
    }
}

/// Pure, synchronous planning for user-created lists — name validation/
/// dedupe, sorting, and which rows a delete should tombstone. No CloudKit/
/// EventKit/SwiftUI types, so it's directly unit-testable, mirroring
/// `HouseholdListMigration`/`RemindersMirrorPlanner`. `ReminderStore` and
/// `ShortcutActions` are the only callers that touch `HouseholdListStore`
/// or speak dialog back to the user.
enum HouseholdCustomListPlanner {
    /// A name that can't be used — either blank, already taken by another
    /// custom list, or one of BrightDoor's built-in list names (so a Siri
    /// "add to <list>" phrase is never ambiguous between a custom list and
    /// a built-in bucket). `message` is written to be shown to the user
    /// directly.
    struct NameConflict: Error, Equatable {
        var message: String
    }

    /// Every name (and its common variants) BrightDoor's five built-in
    /// buckets already answer to — kept here, not `ListDefaults`, since
    /// these are just names to reject, not actual list identities.
    static let reservedNames: [String] = [
        "Groceries", "Grocery", "Grocery List",
        "Groceries and household goods", "Groceries & Home", "Groceries+",
        "Pantry",
        "House", "House To-Dos", "To-Dos", "Todos",
        "Tasks",
        "Milestones"
    ]

    /// Case- and diacritic-insensitive comparison key, matching the fold
    /// `HouseholdListMigration`/`ListDefaults` already use for the same
    /// purpose elsewhere in this app.
    static func normalizedKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    /// `rawName`, trimmed, if it's usable as a list name — not blank, not a
    /// built-in list name, and not already used by another custom list
    /// (`excludingListID` lets a rename keep its own current name).
    static func validateName(
        _ rawName: String,
        excludingListID: String? = nil,
        existing: [HouseholdListDefinition]
    ) -> Result<String, NameConflict> {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(NameConflict(message: "Give the list a name."))
        }
        let key = normalizedKey(trimmed)
        if reservedNames.contains(where: { normalizedKey($0) == key }) {
            return .failure(NameConflict(message: "“\(trimmed)” is already one of BrightDoor’s built-in lists."))
        }
        if let conflict = existing.first(where: { $0.id != excludingListID && normalizedKey($0.name) == key }) {
            return .failure(NameConflict(message: "A list named “\(conflict.name)” already exists."))
        }
        return .success(trimmed)
    }

    /// Name conflict check for renaming a built-in list (House/Tasks) —
    /// same idea as `validateName`, but against the *other* built-in
    /// list's current name and every custom list, rather than the fixed
    /// `reservedNames` list, since a built-in list already owns one of
    /// those names and renaming it back to its own current or default name
    /// must stay allowed.
    static func validateBuiltInName(
        _ rawName: String,
        otherListNames: [String],
        existing: [HouseholdListDefinition]
    ) -> Result<String, NameConflict> {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(NameConflict(message: "Give the list a name."))
        }
        let key = normalizedKey(trimmed)
        if let conflictName = otherListNames.first(where: { normalizedKey($0) == key }) {
            return .failure(NameConflict(message: "“\(conflictName)” is already one of BrightDoor’s lists."))
        }
        if let conflict = existing.first(where: { normalizedKey($0.name) == key }) {
            return .failure(NameConflict(message: "A list named “\(conflict.name)” already exists."))
        }
        return .success(trimmed)
    }

    static func create(
        name: String,
        icon: String?,
        existing: [HouseholdListDefinition],
        now: Date = Date()
    ) -> Result<HouseholdListDefinition, NameConflict> {
        validateName(name, existing: existing).map { trimmed in
            HouseholdListDefinition(
                name: trimmed,
                icon: HouseholdCustomListIcon.sanitized(icon),
                createdAt: now,
                updatedAt: now
            )
        }
    }

    /// `icon` of `nil` keeps the list's current icon.
    static func rename(
        _ definition: HouseholdListDefinition,
        to newName: String,
        icon: String?,
        existing: [HouseholdListDefinition],
        now: Date = Date()
    ) -> Result<HouseholdListDefinition, NameConflict> {
        validateName(newName, excludingListID: definition.id, existing: existing).map { trimmed in
            var updated = definition
            updated.name = trimmed
            if let icon {
                updated.icon = HouseholdCustomListIcon.sanitized(icon)
            }
            updated.updatedAt = now
            return updated
        }
    }

    /// Every custom-list item id that belongs to `listID` — what a delete
    /// should also tombstone alongside the definition itself, so deleting a
    /// list never leaves its items behind as orphans.
    static func itemIDsToDelete(forListID listID: String, items: [HouseholdCustomListItem]) -> [String] {
        items.filter { $0.listID == listID }.map(\.id)
    }

    static func sortedLists(_ lists: [HouseholdListDefinition]) -> [HouseholdListDefinition] {
        lists.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Oldest-created first — the order the To-Dos tab lists custom lists
    /// in (after House/Tasks), distinct from `sortedLists`'s alphabetical
    /// order used by Settings' mirror pickers and Siri's list suggestions.
    static func orderedByCreation(_ lists: [HouseholdListDefinition]) -> [HouseholdListDefinition] {
        lists.sorted { $0.createdAt < $1.createdAt }
    }

    /// Open items first, then completed — each group stable by creation
    /// order, then title, matching `sortedForShopping`'s tie-break.
    static func sortedItems(_ items: [HouseholdCustomListItem]) -> [HouseholdCustomListItem] {
        func order(_ lhs: HouseholdCustomListItem, _ rhs: HouseholdCustomListItem) -> Bool {
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
        let open = items.filter { !$0.isCompleted }.sorted(by: order)
        let completed = items.filter(\.isCompleted).sorted(by: order)
        return open + completed
    }

    /// Open item count for `listID` — what the "Your lists" row shows.
    static func openItemCount(listID: String, items: [HouseholdCustomListItem]) -> Int {
        items.filter { $0.listID == listID && !$0.isCompleted }.count
    }

    /// Whether `title` matches an already-open item on `listID`, the same
    /// "skip obvious duplicates" rule `addGrocery`/`addGroceries` apply —
    /// used by the Siri "add to list" intent so saying the same item twice
    /// doesn't create two rows.
    static func isDuplicate(title: String, listID: String, items: [HouseholdCustomListItem]) -> Bool {
        let key = PantryName.matchKey(title)
        guard !key.isEmpty else { return false }
        return items.contains { $0.listID == listID && !$0.isCompleted && PantryName.matchKey($0.title) == key }
    }
}
