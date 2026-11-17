import XCTest
@testable import ErdahlFamilyHub

final class HouseholdCustomListDecodingTests: XCTestCase {
    func testDefinitionDecodesWithEveryFieldMissing() {
        let data = Data("{}".utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let definition = try? decoder.decode(HouseholdListDefinition.self, from: data)
        XCTAssertNotNil(definition)
        XCTAssertEqual(definition?.name, "")
        XCTAssertEqual(definition?.icon, HouseholdCustomListIcon.defaultSymbolName)
    }

    /// A payload from some other build (or a hand-edited one) with an icon
    /// name this build doesn't recognize must fall back rather than storing
    /// a string SwiftUI/Siri might not render.
    func testDefinitionDecodeFallsBackOnUnknownIcon() {
        let data = Data(#"{"icon":"not.a.real.symbol"}"#.utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let definition = try? decoder.decode(HouseholdListDefinition.self, from: data)
        XCTAssertEqual(definition?.icon, HouseholdCustomListIcon.defaultSymbolName)
    }

    func testDefinitionRoundTripsThroughEncodeAndDecode() {
        let original = HouseholdListDefinition(name: "Costco", icon: HouseholdCustomListIcon.cart.rawValue)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? encoder.encode(original),
              let decoded = try? decoder.decode(HouseholdListDefinition.self, from: data) else {
            return XCTFail("expected round-trip to succeed")
        }
        XCTAssertEqual(decoded.id, original.id)
        XCTAssertEqual(decoded.name, original.name)
        XCTAssertEqual(decoded.icon, original.icon)
    }

    func testItemDecodesWithEveryFieldMissing() {
        let data = Data("{}".utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let item = try? decoder.decode(HouseholdCustomListItem.self, from: data)
        XCTAssertNotNil(item)
        XCTAssertEqual(item?.title, "")
        XCTAssertEqual(item?.listID, "")
        XCTAssertFalse(item?.isCompleted ?? true)
        XCTAssertEqual(item?.notes, "")
        XCTAssertNil(item?.dueDate)
        XCTAssertFalse(item?.dueHasTime ?? true)
    }

    /// A `customlist-item:` payload written before notes/due date support —
    /// no `notes`/`dueDate`/`dueHasTime` keys at all — must still decode
    /// instead of losing the row.
    func testItemDecodesOldPayloadWithoutNotesOrDueDate() {
        let data = Data(#"{"id":"item-1","listID":"list-1","title":"Milk","isCompleted":false}"#.utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let item = try? decoder.decode(HouseholdCustomListItem.self, from: data)
        XCTAssertEqual(item?.id, "item-1")
        XCTAssertEqual(item?.listID, "list-1")
        XCTAssertEqual(item?.title, "Milk")
        XCTAssertEqual(item?.notes, "")
        XCTAssertNil(item?.dueDate)
        XCTAssertFalse(item?.dueHasTime ?? true)
    }

    func testItemRoundTripsThroughEncodeAndDecode() {
        let original = HouseholdCustomListItem(listID: "list-1", title: "Milk")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? encoder.encode(original),
              let decoded = try? decoder.decode(HouseholdCustomListItem.self, from: data) else {
            return XCTFail("expected round-trip to succeed")
        }
        XCTAssertEqual(decoded.id, original.id)
        XCTAssertEqual(decoded.listID, original.listID)
        XCTAssertEqual(decoded.title, original.title)
    }

    /// Notes (an `Assigned:` line, same as House/Tasks) and a due date are
    /// new fields on `HouseholdCustomListItem` — both must round-trip.
    func testItemWithNotesAndDueDateRoundTripsThroughEncodeAndDecode() {
        let due = Date()
        let original = HouseholdCustomListItem(
            listID: "list-1",
            title: "Milk",
            notes: "Assigned: adult-1",
            dueDate: due,
            dueHasTime: true
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? encoder.encode(original),
              let decoded = try? decoder.decode(HouseholdCustomListItem.self, from: data) else {
            return XCTFail("expected round-trip to succeed")
        }
        XCTAssertEqual(decoded.notes, original.notes)
        XCTAssertTrue(decoded.dueHasTime)
        XCTAssertNotNil(decoded.dueDate)
    }

    /// An existing `houselist:` payload — a plain `HouseholdListRecord`
    /// with none of the custom-list fields — must still decode exactly as
    /// before. Custom lists are a wholly separate record type (their own
    /// key prefixes), not an extension of this one, so adding them must
    /// not perturb this decode at all.
    func testExistingHouseholdListRecordPayloadIsUnaffected() {
        let original = HouseholdListRecord(bucket: .house, title: "Take out trash")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? encoder.encode(original),
              let decoded = try? decoder.decode(HouseholdListRecord.self, from: data) else {
            return XCTFail("expected round-trip to succeed")
        }
        XCTAssertEqual(decoded.bucket, .house)
        XCTAssertEqual(decoded.title, "Take out trash")
    }
}

final class HouseholdCustomListPlannerTests: XCTestCase {
    private func definition(id: String = UUID().uuidString, name: String, icon: String = HouseholdCustomListIcon.defaultSymbolName) -> HouseholdListDefinition {
        HouseholdListDefinition(id: id, name: name, icon: icon)
    }

    func testCreateRejectsBlankName() {
        let result = HouseholdCustomListPlanner.create(name: "   ", icon: nil, existing: [])
        switch result {
        case .success: XCTFail("expected a name conflict")
        case .failure: break
        }
    }

    func testCreateRejectsReservedBuiltInNames() {
        for name in ["groceries", "Grocery List", "PANTRY", "house to-dos", "Tasks", "Milestones", "Todos"] {
            let result = HouseholdCustomListPlanner.create(name: name, icon: nil, existing: [])
            switch result {
            case .success: XCTFail("\(name) should be rejected as a reserved built-in list name")
            case .failure: break
            }
        }
    }

    func testCreateDedupesCaseAndDiacriticInsensitively() {
        let existing = [definition(name: "Costco")]
        let result = HouseholdCustomListPlanner.create(name: "COSTCÓ", icon: nil, existing: existing)
        switch result {
        case .success: XCTFail("expected a dedupe conflict")
        case .failure(let conflict): XCTAssertTrue(conflict.message.contains("Costco"))
        }
    }

    func testCreateTrimsNameAndSanitizesUnknownIcon() {
        let result = HouseholdCustomListPlanner.create(name: "  Target  ", icon: "not.a.symbol", existing: [])
        guard case .success(let created) = result else {
            return XCTFail("expected success")
        }
        XCTAssertEqual(created.name, "Target")
        XCTAssertEqual(created.icon, HouseholdCustomListIcon.defaultSymbolName)
    }

    func testRenameAllowsKeepingItsOwnCurrentName() {
        let existing = definition(name: "Costco")
        let result = HouseholdCustomListPlanner.rename(existing, to: "Costco", icon: nil, existing: [existing])
        switch result {
        case .success(let updated): XCTAssertEqual(updated.name, "Costco")
        case .failure: XCTFail("renaming a list to its own current name must succeed")
        }
    }

    func testRenameStillRejectsAnotherListsName() {
        let costco = definition(name: "Costco")
        let target = definition(name: "Target")
        let result = HouseholdCustomListPlanner.rename(target, to: "Costco", icon: nil, existing: [costco, target])
        switch result {
        case .success: XCTFail("expected a dedupe conflict")
        case .failure: break
        }
    }

    func testItemIDsToDeleteOnlyIncludesThatListsItems() {
        let itemsA = [HouseholdCustomListItem(listID: "A", title: "Milk"), HouseholdCustomListItem(listID: "A", title: "Eggs")]
        let itemsB = [HouseholdCustomListItem(listID: "B", title: "Rope")]
        let ids = HouseholdCustomListPlanner.itemIDsToDelete(forListID: "A", items: itemsA + itemsB)
        XCTAssertEqual(Set(ids), Set(itemsA.map(\.id)))
    }

    func testSortedListsOrdersByNameCaseInsensitively() {
        let lists = [definition(name: "target"), definition(name: "Costco")]
        let sorted = HouseholdCustomListPlanner.sortedLists(lists)
        XCTAssertEqual(sorted.map(\.name), ["Costco", "target"])
    }

    func testSortedItemsPutsOpenBeforeCompleted() {
        let items = [
            HouseholdCustomListItem(listID: "A", title: "Done", isCompleted: true),
            HouseholdCustomListItem(listID: "A", title: "Open")
        ]
        let sorted = HouseholdCustomListPlanner.sortedItems(items)
        XCTAssertEqual(sorted.map(\.title), ["Open", "Done"])
    }

    func testOpenItemCountOnlyCountsThatListsOpenItems() {
        let items = [
            HouseholdCustomListItem(listID: "A", title: "Milk"),
            HouseholdCustomListItem(listID: "A", title: "Eggs", isCompleted: true),
            HouseholdCustomListItem(listID: "B", title: "Rope")
        ]
        XCTAssertEqual(HouseholdCustomListPlanner.openItemCount(listID: "A", items: items), 1)
    }

    func testIsDuplicateMatchesByNormalizedTitleOnTheSameListOnly() {
        let items = [HouseholdCustomListItem(listID: "A", title: "Milk")]
        XCTAssertTrue(HouseholdCustomListPlanner.isDuplicate(title: "milk.", listID: "A", items: items))
        XCTAssertFalse(HouseholdCustomListPlanner.isDuplicate(title: "milk", listID: "B", items: items))
    }

    /// An item added to one list must never show up when filtering for
    /// another list's id — the whole point of `listID` routing.
    func testItemRoutingStaysScopedToItsOwnList() {
        let itemA = HouseholdCustomListItem(listID: "A", title: "Milk")
        let itemB = HouseholdCustomListItem(listID: "B", title: "Rope")
        let all = [itemA, itemB]
        XCTAssertEqual(all.filter { $0.listID == "A" }.map(\.id), [itemA.id])
        XCTAssertEqual(all.filter { $0.listID == "B" }.map(\.id), [itemB.id])
    }

    /// The To-Dos tab lists custom lists oldest-created first, not
    /// alphabetically like `sortedLists` (used by Settings/Siri).
    func testOrderedByCreationSortsOldestFirstRegardlessOfName() {
        let older = definition(name: "Target")
        let newer = definition(name: "Costco")
        var olderAged = older
        olderAged.createdAt = Date(timeIntervalSince1970: 0)
        var newerAged = newer
        newerAged.createdAt = Date(timeIntervalSince1970: 1000)
        let ordered = HouseholdCustomListPlanner.orderedByCreation([newerAged, olderAged])
        XCTAssertEqual(ordered.map(\.name), ["Target", "Costco"])
    }

    func testValidateBuiltInNameRejectsBlankName() {
        let result = HouseholdCustomListPlanner.validateBuiltInName("   ", otherListNames: ["Tasks"], existing: [])
        switch result {
        case .success: XCTFail("expected a name conflict")
        case .failure: break
        }
    }

    /// Unlike `validateName` (used for *creating* a custom list), renaming
    /// a built-in list back to its own current/default name must stay
    /// allowed — only the *other* built-in list's name and existing custom
    /// list names are off-limits.
    func testValidateBuiltInNameAllowsItsOwnDefaultName() {
        let result = HouseholdCustomListPlanner.validateBuiltInName("House", otherListNames: ["Tasks"], existing: [])
        switch result {
        case .success(let name): XCTAssertEqual(name, "House")
        case .failure: XCTFail("renaming House back to \"House\" must succeed")
        }
    }

    func testValidateBuiltInNameRejectsTheOtherBuiltInListsName() {
        let result = HouseholdCustomListPlanner.validateBuiltInName("Tasks", otherListNames: ["Tasks"], existing: [])
        switch result {
        case .success: XCTFail("expected a conflict with the other built-in list")
        case .failure: break
        }
    }

    func testValidateBuiltInNameRejectsAnExistingCustomListsName() {
        let costco = definition(name: "Costco")
        let result = HouseholdCustomListPlanner.validateBuiltInName("Costco", otherListNames: ["Tasks"], existing: [costco])
        switch result {
        case .success: XCTFail("expected a conflict with the custom list's name")
        case .failure: break
        }
    }
}

final class BuiltInListMetaTests: XCTestCase {
    func testDecodesWithEveryFieldMissing() {
        let data = Data("{}".utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let meta = try? decoder.decode(BuiltInListMeta.self, from: data)
        XCTAssertNotNil(meta)
        XCTAssertEqual(meta?.name, "")
        XCTAssertEqual(meta?.icon, HouseholdCustomListIcon.defaultSymbolName)
        XCTAssertFalse(meta?.isHidden ?? true)
    }

    func testRoundTripsThroughEncodeAndDecode() {
        let original = BuiltInListMeta(name: "Chores", icon: HouseholdCustomListIcon.star.rawValue, isHidden: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? encoder.encode(original),
              let decoded = try? decoder.decode(BuiltInListMeta.self, from: data) else {
            return XCTFail("expected round-trip to succeed")
        }
        XCTAssertEqual(decoded.name, "Chores")
        XCTAssertEqual(decoded.icon, HouseholdCustomListIcon.star.rawValue)
        XCTAssertTrue(decoded.isHidden)
    }

    func testDefaultsAreHouseAndTasksNotTheOldRemindersWording() {
        XCTAssertEqual(BuiltInListDefaults.name(for: .house), "House")
        XCTAssertEqual(BuiltInListDefaults.name(for: .tasks), "Tasks")
        XCTAssertTrue(HouseholdCustomListIcon.isAllowed(BuiltInListDefaults.icon(for: .house)))
        XCTAssertTrue(HouseholdCustomListIcon.isAllowed(BuiltInListDefaults.icon(for: .tasks)))
    }

    func testVisibilityStaysHiddenOnlyWhenHiddenAndEmpty() {
        XCTAssertFalse(BuiltInListVisibility.isVisible(isHidden: true, hasOpenItems: false))
        XCTAssertTrue(BuiltInListVisibility.isVisible(isHidden: true, hasOpenItems: true))
        XCTAssertTrue(BuiltInListVisibility.isVisible(isHidden: false, hasOpenItems: false))
        XCTAssertTrue(BuiltInListVisibility.isVisible(isHidden: false, hasOpenItems: true))
    }
}
