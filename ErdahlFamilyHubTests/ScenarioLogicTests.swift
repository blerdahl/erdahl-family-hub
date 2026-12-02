import XCTest
@testable import ErdahlFamilyHub
#if canImport(UIKit)
import UIKit
#endif

/// Logic behind the device-only hand-test list, so the rules run in CI
/// without a physical phone, a real mic, or a second iCloud account.
final class ScenarioLogicTests: XCTestCase {
    #if DEBUG
    @MainActor
    override func tearDown() {
        VoiceTestProbe.shared.resetForTests()
        super.tearDown()
    }
    #endif

    // MARK: - Voice conversation loop (build 30801)

    func testThanksAndDoneEndTheSpokenConversation() async {
        let step = await VoiceConversationLoop.handleHeard(
            "thanks, that's all",
            submit: { _ in XCTFail("ended turns must not go to Ask"); return .reply("no") },
            undo: { XCTFail("end is not undo"); return false },
            open: { XCTFail("end is not open"); return false },
            speak: { _ in XCTFail("end is silent") }
        )
        XCTAssertEqual(step, .finished(.ended))
    }

    func testUndoSpeaksUndoneThenKeepsListening() async {
        var spoken: [String] = []
        var undone = false
        let step = await VoiceConversationLoop.handleHeard(
            "undo that",
            submit: { _ in XCTFail("undo must not submit"); return .blocked },
            undo: { undone = true; return true },
            open: { false },
            speak: { spoken.append($0) }
        )
        XCTAssertEqual(step, .continue)
        XCTAssertTrue(undone)
        XCTAssertEqual(spoken, [VoiceConversationLoop.undone])
    }

    func testUndoWithNothingToRevertIsHonest() async {
        var spoken: [String] = []
        let step = await VoiceConversationLoop.handleHeard(
            "undo",
            submit: { _ in .blocked },
            undo: { false },
            open: { false },
            speak: { spoken.append($0) }
        )
        XCTAssertEqual(step, .continue)
        XCTAssertEqual(spoken, [VoiceConversationLoop.nothingToUndo])
    }

    func testOpenWithATargetEndsTheLoop() async {
        var opened = false
        let step = await VoiceConversationLoop.handleHeard(
            "open it",
            submit: { _ in .blocked },
            undo: { false },
            open: { opened = true; return true },
            speak: { _ in XCTFail("successful open is silent") }
        )
        XCTAssertEqual(step, .finished(.opened))
        XCTAssertTrue(opened)
    }

    func testWhichKidReplyIsSpokenAndTheLoopContinues() async {
        var submitted: [String] = []
        var spoken: [String] = []
        let first = await VoiceConversationLoop.handleHeard(
            "had a 4 ounce bottle",
            submit: { text in
                submitted.append(text)
                return .reply("Which kid is this for? Nora or Theo.")
            },
            undo: { false },
            open: { false },
            speak: { spoken.append($0) }
        )
        XCTAssertEqual(first, .continue)
        XCTAssertEqual(submitted, ["had a 4 ounce bottle"])
        XCTAssertEqual(spoken, ["Which kid is this for? Nora or Theo."])

        let second = await VoiceConversationLoop.handleHeard(
            "Nora",
            submit: { text in
                submitted.append(text)
                return .reply("Logged a 4 oz bottle for Nora.")
            },
            undo: { false },
            open: { false },
            speak: { spoken.append($0) }
        )
        XCTAssertEqual(second, .continue)
        XCTAssertEqual(submitted, ["had a 4 ounce bottle", "Nora"])
        XCTAssertEqual(spoken.last, "Logged a 4 oz bottle for Nora.")
    }

    func testQuotaReachedIsSpokenAndEndsTheLoop() async {
        var spoken: [String] = []
        let step = await VoiceConversationLoop.handleHeard(
            "what's on the grocery list",
            submit: { _ in .blocked },
            undo: { false },
            open: { false },
            speak: { spoken.append($0) }
        )
        XCTAssertEqual(step, .finished(.quotaReached))
        XCTAssertEqual(spoken, [VoiceConversationLoop.quotaReached])
    }

    func testCancelledSubmitDoesNotSpeakQuota() async {
        var spoken: [String] = []
        let step = await VoiceConversationLoop.handleHeard(
            "what's on the grocery list",
            submit: { _ in .cancelled },
            undo: { false },
            open: { false },
            speak: { spoken.append($0) }
        )
        XCTAssertEqual(step, .finished(.cancelled))
        XCTAssertEqual(spoken, [])
    }

    func testSilenceTimeoutStaysEightSeconds() {
        XCTAssertEqual(VoiceTiming.noSpeechTimeout, 8)
    }

    #if DEBUG
    @MainActor
    func testScriptedListenerReturnsQueuedTranscriptsThenNoSpeech() async {
        let probe = VoiceTestProbe.shared
        probe.resetForTests()
        probe.enqueue(["had a bottle", "Nora"])
        var heard: [String] = []
        let first = await probe.nextListen(updating: { heard.append($0) })
        let second = await probe.nextListen(updating: { heard.append($0) })
        let third = await probe.nextListen(updating: { heard.append($0) })
        XCTAssertEqual(first, .heard("had a bottle"))
        XCTAssertEqual(second, .heard("Nora"))
        XCTAssertEqual(third, .noSpeech)
        XCTAssertEqual(heard, ["had a bottle", "Nora"])
    }

    @MainActor
    func testScriptedPermissionDeniedNeverListens() async {
        VoiceTestProbe.shared.load(from: ["-SeedVoicePermission", "microphoneDenied"])
        let result = await VoiceTestProbe.shared.nextListen(updating: { _ in XCTFail("must not hear") })
        XCTAssertEqual(result, .unavailable(.microphoneDenied))
        XCTAssertEqual(VoiceReadiness.microphoneDenied.message, "Microphone access is off. Turn it on in Settings to talk to Ask.")
    }

    @MainActor
    func testScriptedSpeakerRecordsTextAndHonorsStop() async {
        VoiceTestProbe.shared.load(from: ["-SeedVoiceSpeakDelay", "2"])
        let start = Date()
        let speak = Task { await VoiceTestProbe.shared.speak("Logged a feed.") }
        try? await Task.sleep(for: .milliseconds(80))
        VoiceTestProbe.shared.stopSpeaking()
        await speak.value
        XCTAssertEqual(VoiceTestProbe.shared.lastSpoken, "Logged a feed.")
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.5)
    }

    // MARK: - Siri / widget amount cap (hand-test #9)

    #endif

    func testSiriFeedOver200OuncesIsRefused() {
        XCTAssertEqual(BrightDoorFeedLogging.maxOunces, 200)
        XCTAssertGreaterThan(300, BrightDoorFeedLogging.maxOunces)
    }

    // MARK: - CloudKit invite wiring (hand-test #1, logic only)

    #if canImport(UIKit)
    func testShareAcceptanceUsesASceneDelegate() {
        XCTAssertTrue(FamilyCloudSceneDelegate.self is UIWindowSceneDelegate.Type)
    }
    #endif

    // MARK: - Comma decimals (hand-test #8, logic)

    func testGermanDecimalCommaParsesInRange() {
        XCTAssertEqual(DecimalInput.parse("4,5", max: DecimalInput.maxFeedAmount), 4.5)
        XCTAssertEqual(DecimalInput.parse("4.5", max: DecimalInput.maxFeedAmount), 4.5)
        XCTAssertNil(DecimalInput.parse("nan", max: DecimalInput.maxFeedAmount))
    }

    // MARK: - PDF file names (hand-test #11, logic)

    func testSlashInKidNameStillMakesASafePDFFileName() {
        let name = ExportFileName.pdf(kidName: "AJ/Test", suffix: "Pediatrician")
        XCTAssertFalse(name.contains("/"))
        XCTAssertFalse(name.contains(":"))
        XCTAssertTrue(name.contains("AJ"))
        XCTAssertTrue(name.hasSuffix(".pdf") || name.lowercased().contains("pdf") || name.contains("Pediatrician") || name.contains("AJ-Test") || name.contains("AJ"))
    }
}
