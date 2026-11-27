import UserNotifications
import XCTest
@testable import ErdahlFamilyHub

final class BrightDoorLoggingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    func testRepeatLastBottleKeepsUnitAndAmount() {
        let fields = BrightDoorFeedLogging.resolvedFields(snapshot: bottleSnapshot(amount: 120, unit: "ml"), ounces: 0)
        XCTAssertEqual(fields.feedKindRaw, "bottle")
        XCTAssertEqual(fields.bottleAmount, 120)
        XCTAssertEqual(fields.bottleUnitRaw, "ml")
        XCTAssertNil(fields.leftSeconds)
    }

    func testZeroOuncesWithNoHistoryLogsFourOunceBottle() {
        let fields = BrightDoorFeedLogging.resolvedFields(snapshot: emptySnapshot(name: "Ada"), ounces: 0)
        XCTAssertEqual(fields, PendingWidgetFeedFields(feedKindRaw: "bottle", bottleAmount: 4, bottleUnitRaw: "oz", leftSeconds: nil, rightSeconds: nil))
    }

    func testSpokenOuncesLogABottleEvenWhenLastFeedWasNursing() {
        var snapshot = emptySnapshot(name: "Ada")
        snapshot.lastFeedKindRaw = "breast"
        snapshot.lastFeedLeftSeconds = 300
        snapshot.lastFeedRightSeconds = 180
        snapshot.lastFeedAmountText = "5 min"
        let fields = BrightDoorFeedLogging.resolvedFields(snapshot: snapshot, ounces: 4.5)
        XCTAssertEqual(fields.feedKindRaw, "bottle")
        XCTAssertEqual(fields.bottleAmount, 4.5)
        XCTAssertEqual(fields.bottleUnitRaw, "oz")
        XCTAssertNil(fields.leftSeconds)
        XCTAssertNil(fields.rightSeconds)
    }

    func testNonPositiveOuncesRepeatNursing() {
        var snapshot = emptySnapshot(name: "Ada")
        snapshot.lastFeedKindRaw = "breast"
        snapshot.lastFeedLeftSeconds = 600
        snapshot.lastFeedRightSeconds = 0
        let fields = BrightDoorFeedLogging.resolvedFields(snapshot: snapshot, ounces: .nan)
        XCTAssertEqual(fields.feedKindRaw, "breast")
        XCTAssertEqual(fields.leftSeconds, 600)
        XCTAssertNil(fields.bottleAmount)
    }

    func testFeedConfirmationUsesTheChildOnTheSnapshot() {
        let fields = PendingWidgetFeedFields(feedKindRaw: "bottle", bottleAmount: 4, bottleUnitRaw: "oz", leftSeconds: nil, rightSeconds: nil)
        let message = BrightDoorFeedLogging.confirmation(fields: fields, childName: "Ada", timeText: "6:12 PM")
        XCTAssertEqual(message, "Logged a 4 oz bottle for Ada at 6:12 PM.")
        XCTAssertFalse(message.contains("Max"))
    }

    func testDiaperKindRawValuesMatchTheNativeLog() {
        XCTAssertEqual(BrightDoorDiaperKind.wet.nativeLogKindRaw, "pee")
        XCTAssertEqual(BrightDoorDiaperKind.dirty.nativeLogKindRaw, "poo")
        XCTAssertEqual(BrightDoorDiaperKind.both.nativeLogKindRaw, "both")
        XCTAssertEqual(
            BrightDoorDiaperLogging.confirmation(kind: .dirty, childName: "Ada", timeText: "6:12 PM"),
            "Logged a dirty diaper for Ada at 6:12 PM."
        )
        XCTAssertEqual(BrightDoorDiaperKind.both.spokenLabel, "wet and dirty")
    }

    func testSleepStartDoesNotEndAndStopDoesNotStart() {
        XCTAssertEqual(BrightDoorSleepLogging.decision(activeSleepEntryID: nil, command: .start), .start)
        XCTAssertEqual(BrightDoorSleepLogging.decision(activeSleepEntryID: "sleep-1", command: .start), .alreadyAsleep)
        XCTAssertEqual(BrightDoorSleepLogging.decision(activeSleepEntryID: "sleep-1", command: .stop), .end(entryID: "sleep-1"))
        XCTAssertEqual(BrightDoorSleepLogging.decision(activeSleepEntryID: nil, command: .stop), .notAsleep)
        XCTAssertEqual(BrightDoorSleepLogging.decision(activeSleepEntryID: nil, command: .toggle), .start)
        XCTAssertEqual(BrightDoorSleepLogging.decision(activeSleepEntryID: "sleep-1", command: .toggle), .end(entryID: "sleep-1"))
    }

    func testSleepDialogNamesTheChildAndDoesNotStartWhenAlreadyAsleep() {
        XCTAssertEqual(
            BrightDoorSleepLogging.message(for: .alreadyAsleep, leadingName: "Ada", timeText: "6:12 PM"),
            "Ada is already asleep."
        )
        XCTAssertEqual(
            BrightDoorSleepLogging.message(for: .notAsleep, leadingName: "Ada", timeText: "6:12 PM"),
            "Ada isn’t asleep."
        )
        XCTAssertEqual(
            BrightDoorSleepLogging.message(for: .start, leadingName: "Ada", timeText: "6:12 PM"),
            "Ada is asleep."
        )
        XCTAssertEqual(
            BrightDoorSleepLogging.message(for: .end(entryID: "sleep-1"), leadingName: "Ada", timeText: "6:12 PM"),
            "Ada woke up at 6:12 PM."
        )
    }

    func testLastFeedSpeechUsesSnapshotChildAndAmount() {
        var snapshot = bottleSnapshot(amount: 4, unit: "oz")
        snapshot.childName = "Ada"
        snapshot.lastFeedAt = now.addingTimeInterval(-3600)
        snapshot.lastFeedAmountText = "4 oz"
        let message = JackLastFeedSpeech.message(snapshot: snapshot, now: now)
        XCTAssertEqual(message, "Ada last ate 1 hr ago: 4 oz bottle.")
        XCTAssertFalse(message.contains("Max"))
        XCTAssertFalse(message.contains("Huckleberry"))
    }

    func testLastFeedSpeechForNursingSolidsAndNone() {
        var nursing = emptySnapshot(name: "Bea")
        nursing.lastFeedAt = now.addingTimeInterval(-600)
        nursing.lastFeedKindRaw = "breast"
        nursing.lastFeedAmountText = "10 min"
        XCTAssertEqual(
            JackLastFeedSpeech.message(snapshot: nursing, now: now),
            "Bea last ate 10 min ago: nursing, 10 min."
        )

        var solids = emptySnapshot(name: "Bea")
        solids.lastFeedAt = now.addingTimeInterval(-86_400)
        solids.lastFeedKindRaw = "solids"
        solids.lastFeedAmountText = "Solids"
        XCTAssertEqual(
            JackLastFeedSpeech.message(snapshot: solids, now: now),
            "Bea last ate yesterday: solids."
        )

        XCTAssertEqual(
            JackLastFeedSpeech.message(snapshot: emptySnapshot(name: "Bea"), now: now),
            "Bea doesn’t have a feed logged yet."
        )
        XCTAssertEqual(
            JackLastFeedSpeech.message(snapshot: nil, now: now),
            "Open BrightDoor once so it can read the last feed."
        )
    }

    /// `todayDiaperCount` was added after build 8701 shipped; a snapshot an
    /// older build wrote to the app group has no such key. Without the
    /// custom `init(from:)` in `BrightDoorWidgetShared.swift`, Swift's
    /// synthesized `Decodable` would throw on the missing key despite the
    /// property's `= 0` default, and the whole snapshot — every other
    /// field included — would fail to decode.
    func testDecodingSnapshotMissingTodayDiaperCountDefaultsToZero() throws {
        let json = """
        {"childName":"Ada","childID":"kid-Ada","updatedAt":\(now.timeIntervalSinceReferenceDate),"todayFeedCount":2}
        """
        let snapshot = try JSONDecoder().decode(BrightDoorWidgetSnapshot.self, from: Data(json.utf8))
        XCTAssertEqual(snapshot.childName, "Ada")
        XCTAssertEqual(snapshot.todayFeedCount, 2)
        XCTAssertEqual(snapshot.todayDiaperCount, 0)
        XCTAssertNil(snapshot.groceryRemainingCount)
    }

    func testKidLogCategoryActionRawValuesMatchTheRegisteredActionIdentifiers() {
        XCTAssertEqual(BrightDoorKidLogCategory.Action(rawValue: "BRIGHTDOOR_LOG_FEED"), .logFeed)
        XCTAssertEqual(BrightDoorKidLogCategory.Action(rawValue: "BRIGHTDOOR_LOG_DIAPER"), .logDiaper)
        XCTAssertEqual(BrightDoorKidLogCategory.Action(rawValue: "BRIGHTDOOR_START_SLEEP"), .startSleep)
        XCTAssertNil(BrightDoorKidLogCategory.Action(rawValue: UNNotificationDefaultActionIdentifier))
        XCTAssertNil(BrightDoorKidLogCategory.Action(rawValue: UNNotificationDismissActionIdentifier))
    }

    func testKidLogCategoryReadsChildIDFromUserInfoAndFallsBackToNilWhenMissing() {
        let userInfo: [AnyHashable: Any] = [BrightDoorKidLogCategory.childIDKey: "kid-Ada"]
        XCTAssertEqual(BrightDoorKidLogCategory.childID(fromUserInfo: userInfo), "kid-Ada")
        XCTAssertEqual(BrightDoorKidLogCategory.child(fromUserInfo: userInfo)?.id, "kid-Ada")
        XCTAssertNil(BrightDoorKidLogCategory.childID(fromUserInfo: [:]))
        XCTAssertNil(BrightDoorKidLogCategory.child(fromUserInfo: [:]))
        XCTAssertNil(BrightDoorKidLogCategory.childID(fromUserInfo: [BrightDoorKidLogCategory.childIDKey: ""]))
    }

    func testMedicineNotifierTitleNamesTheKidAndMedicine() {
        XCTAssertEqual(
            JackMedicineNotifier.title(childName: "Max", medicineName: "Acetaminophen"),
            "Max: Acetaminophen OK to give again"
        )
        XCTAssertEqual(
            JackMedicineNotifier.title(childName: "Ada", medicineName: "Gripe water"),
            "Ada: Gripe water OK to give again"
        )
    }

    func testMedicineNotifierBodyStatesTheLastDoseTimeWithoutInventingAnAmount() {
        let lastDose = now
        let expectedTime = JackMedicineSchedule.timeLabel(lastDose)
        XCTAssertEqual(
            JackMedicineNotifier.body(lastDoseTime: lastDose),
            "Last dose was at \(expectedTime). You can give the next one now."
        )
    }

    private func emptySnapshot(name: String) -> BrightDoorWidgetSnapshot {
        BrightDoorWidgetSnapshot(childName: name, childID: "kid-\(name)", updatedAt: now)
    }

    private func bottleSnapshot(amount: Double, unit: String) -> BrightDoorWidgetSnapshot {
        var snapshot = emptySnapshot(name: "Ada")
        snapshot.lastFeedKindRaw = "bottle"
        snapshot.lastFeedBottleAmount = amount
        snapshot.lastFeedBottleUnitRaw = unit
        snapshot.lastFeedAmountText = unit == "oz" ? "\(Int(amount)) oz" : "\(Int(amount)) mL"
        return snapshot
    }
}

/// Per-entry UserDefaults keys so a widget append during an app drain isn't lost.
final class PendingWidgetLogStoreTests: XCTestCase {
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "brightDoorPendingLogTests.\(UUID().uuidString)"
        BrightDoorPendingLogStore.defaultsSuiteName = suiteName
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        BrightDoorPendingLogStore.defaultsSuiteName = BrightDoorWidgetStore.appGroupID
        super.tearDown()
    }

    func testDrainLeavesAnEntryAppendedAfterTheQueueWasRead() {
        BrightDoorPendingLogStore.append(entry(id: "a", action: .diaper, at: Date()))
        // The app has already snapshotted the queue; a widget then appends
        // before the app removes those ids — the new log must stay.
        let alreadyRead = BrightDoorPendingLogStore.peekAllForTesting()
        XCTAssertEqual(alreadyRead.map(\.id), ["a"])
        BrightDoorPendingLogStore.append(entry(id: "b", action: .feed, at: Date().addingTimeInterval(1)))
        BrightDoorPendingLogStore.removeForTesting(Set(alreadyRead.map(\.id)))
        XCTAssertEqual(BrightDoorPendingLogStore.drainAll().map(\.id), ["b"])
    }

    func testAppendAfterPartialDrainKeepsTheNewLog() {
        BrightDoorPendingLogStore.append(entry(id: "old", action: .diaper, at: Date()))
        let drained = BrightDoorPendingLogStore.drainAll()
        XCTAssertEqual(drained.map(\.id), ["old"])
        BrightDoorPendingLogStore.append(entry(id: "new", action: .sleepStart, at: Date()))
        XCTAssertEqual(BrightDoorPendingLogStore.pendingSleepKidIDs(), ["kid-1"])
        XCTAssertEqual(BrightDoorPendingLogStore.drainAll().map(\.id), ["new"])
    }

    func testMigratesTheLegacyArrayKeyWithoutDroppingEntries() {
        let legacy = [entry(id: "legacy-1", action: .diaper, at: Date())]
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(try? JSONEncoder().encode(legacy), forKey: "brightDoorPendingWidgetLogs")
        XCTAssertEqual(BrightDoorPendingLogStore.drainAll().map(\.id), ["legacy-1"])
        XCTAssertNil(defaults.data(forKey: "brightDoorPendingWidgetLogs"))
    }

    private func entry(id: String, action: PendingWidgetLogAction, at: Date) -> PendingWidgetLogEntry {
        PendingWidgetLogEntry(id: id, kidID: "kid-1", action: action, at: at)
    }
}

final class WidgetSnapshotStoreTests: XCTestCase {
    private var suiteName = ""

    override func setUp() {
        super.setUp()
        suiteName = "BrightDoorWidgetStoreTests.\(UUID().uuidString)"
        BrightDoorWidgetStore.defaultsSuiteName = suiteName
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        BrightDoorWidgetStore.defaultsSuiteName = BrightDoorWidgetStore.appGroupID
        super.tearDown()
    }

    func testWriteForOneChildLeavesTheOtherChildIntact() {
        let first = BrightDoorWidgetSnapshot(childName: "Ada", childID: "ada", updatedAt: Date())
        let second = BrightDoorWidgetSnapshot(childName: "Bea", childID: "bea", updatedAt: Date())
        BrightDoorWidgetStore.write(first, forChildID: "ada")
        BrightDoorWidgetStore.write(second, forChildID: "bea")
        let updated = BrightDoorWidgetSnapshot(childName: "Ada", childID: "ada", lastFeedAmountText: "4 oz", updatedAt: Date())
        BrightDoorWidgetStore.write(updated, forChildID: "ada")
        XCTAssertEqual(BrightDoorWidgetStore.readExact(childID: "ada")?.lastFeedAmountText, "4 oz")
        XCTAssertEqual(BrightDoorWidgetStore.readExact(childID: "bea")?.childName, "Bea")
    }

    func testGroceryCountDoesNotClobberALaterSnapshotWrite() {
        let first = BrightDoorWidgetSnapshot(childName: "Ada", childID: "ada", updatedAt: Date())
        BrightDoorWidgetStore.write(first, forChildID: "ada")
        BrightDoorWidgetStore.writeGroceryRemainingCount(3)
        let updated = BrightDoorWidgetSnapshot(childName: "Ada", childID: "ada", lastFeedAmountText: "4 oz", updatedAt: Date())
        BrightDoorWidgetStore.write(updated, forChildID: "ada")
        XCTAssertEqual(BrightDoorWidgetStore.readExact(childID: "ada")?.lastFeedAmountText, "4 oz")
        XCTAssertEqual(BrightDoorWidgetStore.readGroceryRemainingCount(), 3)
        XCTAssertEqual(BrightDoorWidgetStore.readExact(childID: "ada")?.groceryRemainingCount, 3)
    }

    func testLegacyDictionaryMigratesToPerChildKeys() {
        let suite = UserDefaults(suiteName: suiteName)!
        let legacy = [
            "ada": BrightDoorWidgetSnapshot(childName: "Ada", childID: "ada", updatedAt: Date(), groceryRemainingCount: 2)
        ]
        suite.set(try! JSONEncoder().encode(legacy), forKey: "brightDoorWidgetSnapshots")
        XCTAssertEqual(BrightDoorWidgetStore.readExact(childID: "ada")?.childName, "Ada")
        XCTAssertEqual(BrightDoorWidgetStore.readGroceryRemainingCount(), 2)
        XCTAssertNil(suite.data(forKey: "brightDoorWidgetSnapshots"))
    }
}
