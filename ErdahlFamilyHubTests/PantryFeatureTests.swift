import XCTest
@testable import ErdahlFamilyHub

final class PantryLogicTests: XCTestCase {
    func testParsesQuantityUnitAndName() {
        let milk = PantryName.parse("2 cups milk")
        XCTAssertEqual(milk.name, "milk")
        XCTAssertEqual(milk.quantity ?? 0, 2, accuracy: 0.001)
        XCTAssertEqual(milk.unit, "cup")

        let flour = PantryName.parse("1 1/2 cups of flour")
        XCTAssertEqual(flour.name, "flour")
        XCTAssertEqual(flour.quantity ?? 0, 1.5, accuracy: 0.001)
        XCTAssertEqual(flour.unit, "cup")

        let salt = PantryName.parse("1/2 tsp salt")
        XCTAssertEqual(salt.name, "salt")
        XCTAssertEqual(salt.quantity ?? 0, 0.5, accuracy: 0.001)
        XCTAssertEqual(salt.unit, "tsp")

        let lemon = PantryName.parse("½ lemon")
        XCTAssertEqual(lemon.name, "lemon")
        XCTAssertEqual(lemon.quantity ?? 0, 0.5, accuracy: 0.001)
        XCTAssertNil(lemon.unit)

        let eggs = PantryName.parse("12 eggs")
        XCTAssertEqual(eggs.name, "eggs")
        XCTAssertEqual(eggs.quantity ?? 0, 12, accuracy: 0.001)

        let percent = PantryName.parse("2% milk")
        XCTAssertEqual(percent.name, "2% milk")
        XCTAssertNil(percent.quantity)

        let titled = PantryName.parse("Eggs.")
        XCTAssertEqual(titled.name, "Eggs")
        XCTAssertNil(titled.quantity)
    }

    func testMatchKeyUsesTheExistingGroceryKey() {
        XCTAssertEqual(PantryName.matchKey("2 cups Milk"), PantryName.matchKey("milk"))
        XCTAssertEqual(PantryName.matchKey("Eggs."), IngredientLineParser.matchKey("eggs"))
        XCTAssertNotEqual(PantryName.matchKey("eggplant"), PantryName.matchKey("egg"))
    }

    func testNoteTagsRoundTrip() {
        let notes = PantryTag.notes(quantity: 2, unit: "cans", category: .produce, body: "organic")
        XCTAssertEqual(PantryTag.quantity(in: notes), 2)
        XCTAssertEqual(PantryTag.unit(in: notes), "cans")
        XCTAssertEqual(PantryTag.category(in: notes), .produce)
        XCTAssertEqual(PantryTag.body(in: notes), "organic")
        XCTAssertEqual(PantryTag.quantityLabel(in: notes), "2 cans")
        XCTAssertEqual(ReminderNotes.displayBody(in: notes), "organic")
        XCTAssertEqual(PantryTag.quantity(in: "Qty: 1/2"), 0.5)
        let mixed = "For: soup\nQty: 1\nAssigned: Ben\nCategory: Produce"
        XCTAssertEqual(ReminderNotes.displayBody(in: mixed), "For: soup")
    }

    func testMergeAddsQuantitiesAndAppendsNewItems() {
        let existing = [
            PantryStock(id: "1", name: "Milk", quantity: 1, unit: "cup", category: .dairy)
        ]
        let merged = PantryMath.merge(
            existing,
            incoming: PantryStock(id: "", name: "2 cups milk", quantity: nil, unit: nil, category: nil)
        )
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].id, "1")
        XCTAssertEqual(merged[0].name, "Milk")
        XCTAssertEqual(merged[0].quantity ?? 0, 3, accuracy: 0.001)
        XCTAssertEqual(merged[0].unit, "cup")
        XCTAssertEqual(merged[0].category, .dairy)

        let added = PantryMath.merge(
            [],
            incoming: PantryStock(id: "", name: "Eggs.", quantity: nil, unit: nil, category: nil)
        )
        XCTAssertEqual(added.count, 1)
        XCTAssertEqual(added[0].name, "Eggs")
        XCTAssertNil(added[0].quantity)
    }

    func testMergeLeavesQuantityWhenUnitsDiffer() {
        let existing = [
            PantryStock(id: "1", name: "Milk", quantity: 2, unit: "can", category: nil)
        ]
        let merged = PantryMath.merge(
            existing,
            incoming: PantryStock(id: "", name: "1 cup milk", quantity: nil, unit: nil, category: .dairy)
        )
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].quantity ?? 0, 2, accuracy: 0.001)
        XCTAssertEqual(merged[0].unit, "can")
        XCTAssertEqual(merged[0].category, .dairy)
    }

    func testMergeCountsOneWhenTheNewLineHasNoQuantity() {
        let existing = [
            PantryStock(id: "1", name: "eggs", quantity: 12, unit: nil, category: nil)
        ]
        let merged = PantryMath.merge(
            existing,
            incoming: PantryStock(id: "", name: "eggs", quantity: nil, unit: nil, category: nil)
        )
        XCTAssertEqual(merged[0].quantity ?? 0, 13, accuracy: 0.001)
    }

    func testDecrementRemovesAtZeroAndSkipsAUnitMismatch() {
        let eggs = [PantryStock(id: "1", name: "eggs", quantity: 2, unit: nil, category: nil)]
        let gone = PantryMath.decrement(eggs, usages: [PantryUsage(name: "2 eggs", quantity: 2, unit: nil)])
        XCTAssertTrue(gone.isEmpty)

        let milk = [PantryStock(id: "1", name: "milk", quantity: 5, unit: "cup", category: nil)]
        let left = PantryMath.decrement(milk, usages: [
            PantryUsage(name: "milk", quantity: 2, unit: "cups"),
            PantryUsage(name: "milk", quantity: 2, unit: "cup")
        ])
        XCTAssertEqual(left.count, 1)
        XCTAssertEqual(left[0].quantity ?? 0, 1, accuracy: 0.001)

        let uncounted = [PantryStock(id: "1", name: "bread", quantity: nil, unit: nil, category: nil)]
        let removed = PantryMath.decrement(uncounted, usages: [PantryUsage(name: "bread", quantity: nil, unit: nil)])
        XCTAssertTrue(removed.isEmpty)

        let cans = [PantryStock(id: "1", name: "tomatoes", quantity: 2, unit: "can", category: nil)]
        let skipped = PantryMath.decrement(cans, usages: [PantryUsage(name: "tomatoes", quantity: 1, unit: "cup")])
        XCTAssertEqual(skipped.count, 1)
        XCTAssertEqual(skipped[0].quantity ?? 0, 2, accuracy: 0.001)

        let counted = [PantryStock(id: "1", name: "eggs", quantity: 4, unit: nil, category: nil)]
        let oneLess = PantryMath.decrement(counted, usages: [PantryUsage(name: "eggs", quantity: nil, unit: nil)])
        XCTAssertEqual(oneLess[0].quantity ?? 0, 3, accuracy: 0.001)
    }
}

final class GroceryIntakeTests: XCTestCase {
    func testPantryAwareDedupeUsesTheSameKey() {
        let lines = GroceryIntake.plan(
            additions: [
                GroceryAddition(title: "Eggs.", notes: ""),
                GroceryAddition(title: "2 cups milk", notes: "For: soup"),
                GroceryAddition(title: "bread", notes: ""),
                GroceryAddition(title: "bread", notes: "")
            ],
            openGroceryTitles: ["eggs"],
            pantryNames: ["Milk"]
        )
        XCTAssertEqual(lines.count, 4)
        XCTAssertTrue(lines[0].alreadyOnList)
        XCTAssertFalse(lines[0].inPantry)
        XCTAssertTrue(lines[1].inPantry)
        XCTAssertFalse(lines[1].alreadyOnList)
        XCTAssertEqual(lines[1].notes, "For: soup")
        XCTAssertFalse(lines[2].inPantry)
        XCTAssertFalse(lines[2].alreadyOnList)
        XCTAssertTrue(lines[3].alreadyOnList)
        XCTAssertFalse(lines[3].inPantry)
    }
}

final class OpenFoodFactsParserTests: XCTestCase {
    func testParsesAFoundProductAndPrefersTheEnglishName() throws {
        let data = Data(foundJSON.utf8)
        let product = try OpenFoodFactsParser.product(from: data)
        XCTAssertEqual(product?.name, "Nutella hazelnut spread")
        XCTAssertEqual(product?.quantity, "400 g")
        XCTAssertEqual(product?.brands, "Ferrero")
    }

    func testFallsBackToThePlainProductName() throws {
        let json = """
        {"status":1,"product":{"product_name":"Oat milk","product_name_en":"  "}}
        """
        let product = try OpenFoodFactsParser.product(from: Data(json.utf8))
        XCTAssertEqual(product?.name, "Oat milk")
    }

    func testMissingProductIsNil() throws {
        let json = """
        {"code":"0000000000000","status":0,"status_verbose":"product not found"}
        """
        let product = try OpenFoodFactsParser.product(from: Data(json.utf8))
        XCTAssertNil(product)
    }

    func testInvalidJSONThrows() {
        XCTAssertThrowsError(try OpenFoodFactsParser.product(from: Data("not json".utf8)))
    }

    private let foundJSON = """
    {
      "code": "3017620422003",
      "status": 1,
      "status_verbose": "product found",
      "product": {
        "product_name": "Nutella",
        "product_name_en": "Nutella hazelnut spread",
        "generic_name": "Spread",
        "brands": "Ferrero",
        "quantity": "400 g"
      }
    }
    """
}

final class PhotoCandidateTests: XCTestCase {
    func testDedupeKeepsTheBarcodeName() {
        let items = [
            PhotoCandidate(name: "Milk", source: .ocr, confidence: 0.4),
            PhotoCandidate(name: "2 cups milk", source: .barcode, confidence: 1),
            PhotoCandidate(name: "milk", source: .label, confidence: 0.9)
        ]
        let result = PhotoCandidates.dedupe(items)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].source, .barcode)
        XCTAssertEqual(result[0].name, "2 cups milk")
    }

    func testFoodLabelsDropLowConfidenceAndNonFood() {
        let labels = PhotoCandidates.foodLabels(from: [
            ("banana", 0.8),
            ("pizza", 0.25),
            ("banana", 0.1),
            ("sports_car", 0.95),
            ("ice_cream", 0.5),
            ("plate", 0.9),
            ("ketchup", 0.05)
        ])
        XCTAssertEqual(labels.map(\.name), ["Banana", "Ice cream"])
        XCTAssertEqual(labels.map(\.source), [.label, .label])
    }

    func testCombineKeepsBarcodesAndRelayItemsOnly() {
        let relay = [
            PhotoCandidate(name: "Peanut butter", source: .relay, confidence: 0.9),
            PhotoCandidate(name: "Black beans", source: .relay, confidence: 0.8)
        ]
        let combined = PhotoCandidates.combine(barcodeNames: ["Black Beans", "Oat Milk"], relay: relay)
        XCTAssertEqual(combined.map(\.name), ["Black Beans", "Oat Milk", "Peanut butter"])
        XCTAssertEqual(combined.map(\.source), [.barcode, .barcode, .relay])
    }

    func testFoodLabelMapOnlyKnowsFood() {
        XCTAssertEqual(FoodLabelMap.friendlyName(for: "banana"), "Banana")
        XCTAssertNil(FoodLabelMap.friendlyName(for: "sports_car"))
        XCTAssertNil(FoodLabelMap.friendlyName(for: "plate"))
        XCTAssertNil(FoodLabelMap.friendlyName(for: "golden_retriever"))
    }

    func testNamesFromOCRDropsJunkAndCapsCount() {
        var lines = ["Organic Milk", "Nutrition Facts", "Calories 120", "Best By 10/2026", "www.brand.com", "20% off"]
        XCTAssertEqual(PhotoCandidates.namesFromOCR(lines), ["Organic Milk"])

        let letters = "ABCDEFGHIJKLMNOPQRST"
        lines = letters.map { "Snack \($0)" }
        XCTAssertEqual(PhotoCandidates.namesFromOCR(lines).count, PhotoCandidates.maxOCRFallbackNames)
    }

    func testAssembleDropsNutritionTextWhenTheModelIsOff() {
        let candidates = PhotoCandidates.assemble(
            barcodeNames: ["Nutella"],
            modelNames: nil,
            ocrLines: ["Organic Milk", "Nutrition Facts", "Calories 120"],
            labels: [("banana", 0.9), ("grocery_store", 0.8)]
        )
        XCTAssertEqual(candidates.map(\.name), ["Nutella", "Organic Milk", "Banana"])
    }
}

final class AskCommandParserTests: XCTestCase {
    private let family = AskFamilyContext(
        adults: FamilyProfile.seededForExistingInstall.adults,
        kidNames: ["Jack"]
    )

    func testParsesTheCommandPhrases() {
        XCTAssertEqual(AskCommandParser.parse("add eggs"), .addGroceries(["eggs"]))
        XCTAssertEqual(AskCommandParser.parse("Add Eggs"), .addGroceries(["Eggs"]))
        XCTAssertEqual(
            AskCommandParser.parse("add milk and bread to groceries"),
            .addGroceries(["milk", "bread"])
        )
        XCTAssertEqual(
            AskCommandParser.parse("add task take out trash for Jordyn", family: family),
            .addTask(title: "take out trash", assignee: .seededJordyn, forMe: false)
        )
        XCTAssertEqual(
            AskCommandParser.parse("add task take out trash for me"),
            .addTask(title: "take out trash", assignee: nil, forMe: true)
        )
        XCTAssertEqual(AskCommandParser.parse("what's overdue"), .overdue(.everyone))
        XCTAssertEqual(AskCommandParser.parse("whats overdue"), .overdue(.everyone))
        XCTAssertEqual(AskCommandParser.parse("What's overdue for me"), .overdue(.mine))
        XCTAssertEqual(AskCommandParser.parse("what is overdue for Jordyn", family: family), .overdue(.person(.seededJordyn)))
        XCTAssertEqual(AskCommandParser.parse("do we have eggs"), .pantry("eggs"))
        XCTAssertEqual(AskCommandParser.parse("do we have eggs?"), .pantry("eggs"))
        XCTAssertEqual(AskCommandParser.parse("when did Jack last eat", family: family), .lastFeed)
        XCTAssertEqual(AskCommandParser.parse("today's schedule"), .todaySchedule)
        XCTAssertEqual(AskCommandParser.parse("today\u{2019}s schedule"), .todaySchedule)
        XCTAssertEqual(AskCommandParser.parse("hello"), .unrecognized)
    }
}
