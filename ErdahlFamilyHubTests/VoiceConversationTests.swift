import SwiftUI
import XCTest
@testable import ErdahlFamilyHub

/// Voice is a spoken front end to Ask: what the person says goes through the
/// same parser, kid resolution and "which kid?" flow as typed text.
final class VoiceConversationTests: XCTestCase {
    private let family = AskFamilyContext(adults: [], kidNames: ["Sam", "Lucas"])

    // MARK: - Permission and on-device states

    func testReadyOnlyWithBothPermissionsAndOnDeviceSupport() {
        XCTAssertEqual(VoiceReadiness.evaluate(speech: .authorized, microphone: .authorized, recognizerAvailable: true, supportsOnDevice: true), .ready)
    }

    func testNotAskedYetNeedsPermission() {
        XCTAssertEqual(VoiceReadiness.evaluate(speech: .notDetermined, microphone: .notDetermined, recognizerAvailable: true, supportsOnDevice: true), .needsPermission)
        XCTAssertEqual(VoiceReadiness.evaluate(speech: .authorized, microphone: .notDetermined, recognizerAvailable: true, supportsOnDevice: true), .needsPermission)
    }

    func testDeniedPermissionsOfferSettings() {
        let mic = VoiceReadiness.evaluate(speech: .authorized, microphone: .denied, recognizerAvailable: true, supportsOnDevice: true)
        XCTAssertEqual(mic, .microphoneDenied)
        XCTAssertTrue(mic.offersSettings)
        XCTAssertNotNil(mic.message)
        let speech = VoiceReadiness.evaluate(speech: .restricted, microphone: .authorized, recognizerAvailable: true, supportsOnDevice: true)
        XCTAssertEqual(speech, .speechDenied)
        XCTAssertTrue(speech.offersSettings)
    }

    func testNoOnDeviceSupportNeverFallsBackToTheServer() {
        let state = VoiceReadiness.evaluate(speech: .authorized, microphone: .authorized, recognizerAvailable: true, supportsOnDevice: false)
        XCTAssertEqual(state, .onDeviceUnavailable)
        XCTAssertFalse(state.offersSettings)
        XCTAssertTrue(state.message?.contains("on-device") == true)
        XCTAssertTrue(state.message?.contains("type") == true)
        // Even before permission is asked, an unsupported language is reported first.
        XCTAssertEqual(VoiceReadiness.evaluate(speech: .notDetermined, microphone: .notDetermined, recognizerAvailable: true, supportsOnDevice: false), .onDeviceUnavailable)
        XCTAssertEqual(VoiceReadiness.evaluate(speech: .authorized, microphone: .authorized, recognizerAvailable: false, supportsOnDevice: false), .recognizerUnavailable)
    }

    func testReadyAndNeedsPermissionHaveNoNotice() {
        XCTAssertNil(VoiceReadiness.ready.message)
        XCTAssertNil(VoiceReadiness.needsPermission.message)
    }

    func testNoticeTextHasNoFamilyNames() {
        for state in [VoiceReadiness.microphoneDenied, .speechDenied, .onDeviceUnavailable, .recognizerUnavailable] {
            let text = state.message ?? ""
            for name in ["Erdahl", "Jack", "Jordyn", "Ben"] {
                XCTAssertFalse(text.contains(name), text)
            }
        }
    }

    // MARK: - What a spoken turn means

    func testEndPhrasesEndTheConversation() {
        for phrase in ["done", "Done.", "stop", "That's all", "that’s all!", "thanks", "Thank you", "okay thanks", "that's it", "thanks, that's all", "Never mind", "bye"] {
            XCTAssertEqual(VoiceCommand.interpret(phrase), .end, phrase)
        }
    }

    func testUndoAndOpenAreAnsweredByVoice() {
        for phrase in ["undo", "Undo that", "please undo that", "take that back"] {
            XCTAssertEqual(VoiceCommand.interpret(phrase), .undo, phrase)
        }
        for phrase in ["open", "Open it", "show me", "okay open that"] {
            XCTAssertEqual(VoiceCommand.interpret(phrase), .open, phrase)
        }
    }

    func testEverythingElseGoesToAskUntouched() {
        XCTAssertEqual(VoiceCommand.interpret("Sam had a 4 oz bottle"), .say("Sam had a 4 oz bottle"))
        XCTAssertEqual(VoiceCommand.interpret("thanks for the reminder, add milk"), .say("thanks for the reminder, add milk"))
        XCTAssertEqual(VoiceCommand.interpret("stop the timer for Sam"), .say("stop the timer for Sam"))
        XCTAssertEqual(VoiceCommand.interpret("Lucas"), .say("Lucas"))
        XCTAssertEqual(VoiceCommand.interpret("   "), .say(""))
    }

    // MARK: - Speaking replies

    func testShortRepliesAreSpokenAsWritten() {
        XCTAssertEqual(VoiceSpeech.spoken(from: "Logged a feed for Sam (4 oz)."), "Logged a feed for Sam (4 oz).")
        XCTAssertEqual(VoiceSpeech.spoken(from: "Which kid is this for? Sam or Lucas."), "Which kid is this for? Sam or Lucas.")
    }

    func testMarkdownAndEmojiAreStrippedForSpeech() {
        XCTAssertEqual(VoiceSpeech.spoken(from: "**Done** ✅ — added *milk* 🥛"), "Done — added milk.")
        XCTAssertEqual(VoiceSpeech.plainText("• Milk\n• Eggs\n- Bread"), "Milk. Eggs. Bread.")
        XCTAssertEqual(VoiceSpeech.plainText("## Today\n`3 events`"), "Today. 3 events.")
    }

    func testMultiLineAnswersReadAsSentences() {
        let reply = "Sam: last feed was 2h ago.\nLucas: last feed was 30m ago."
        XCTAssertEqual(VoiceSpeech.spoken(from: reply), "Sam: last feed was 2h ago. Lucas: last feed was 30m ago.")
    }

    func testLongAnswersAreCutToWholeSentencesWithAPointerToTheScreen() {
        let sentence = "The grocery list has milk, eggs, bread, bananas and rice."
        let reply = Array(repeating: sentence, count: 10).joined(separator: " ")
        let spoken = VoiceSpeech.spoken(from: reply)
        XCTAssertTrue(spoken.hasSuffix(VoiceSpeech.screenPointer))
        XCTAssertLessThanOrEqual(spoken.count, VoiceSpeech.maxSpokenLength + VoiceSpeech.screenPointer.count + 1)
        XCTAssertTrue(spoken.hasPrefix(sentence))
    }

    func testDecimalsAreNotSplitIntoSentences() {
        let reply = String(repeating: "Logged 4.5 oz for Sam. ", count: 15)
        let spoken = VoiceSpeech.spoken(from: reply, maxLength: 60)
        XCTAssertTrue(spoken.contains("4.5 oz"))
        XCTAssertFalse(spoken.contains("4. 5"))
    }

    func testEmptyReplyIsNotSpoken() {
        XCTAssertEqual(VoiceSpeech.spoken(from: ""), "")
        XCTAssertEqual(VoiceSpeech.spoken(from: "✅"), "")
    }

    func testTimingConstantsMatchTheSpokenPromise() {
        XCTAssertEqual(VoiceTiming.noSpeechTimeout, 8)
        XCTAssertLessThan(VoiceTiming.silenceAfterSpeech, VoiceTiming.noSpeechTimeout)
    }

    // MARK: - Transcript -> Ask pipeline

    func testSpokenBottleLogsAFeedForTheNamedKid() {
        XCTAssertEqual(AskCommandParser.parse("Sam had a 4 oz bottle", family: family), .logFeed(amountOz: 4, kidName: "Sam"))
        XCTAssertEqual(AskCommandParser.parse("Lucas drank four ounces", family: family), .logFeed(amountOz: 4, kidName: "Lucas"))
        XCTAssertEqual(AskCommandParser.parse("sam just had 4.5 oz", family: family), .logFeed(amountOz: 4.5, kidName: "Sam"))
        XCTAssertEqual(AskCommandParser.parse("Sam had a bottle", family: family), .logFeed(amountOz: nil, kidName: "Sam"))
    }

    func testSpokenFeedWithoutANameLeavesTheWhichKidQuestionToAsk() {
        XCTAssertEqual(AskCommandParser.parse("had a 120 ml bottle", family: family), .logFeed(amountOz: 120 / VolumeUnit.millilitersPerOunce, kidName: nil))
    }

    func testSpokenDiapersAndSleep() {
        XCTAssertEqual(AskCommandParser.parse("Lucas had a dirty diaper", family: family), .logDiaper(kind: .poo, kidName: "Lucas"))
        XCTAssertEqual(AskCommandParser.parse("changed a wet diaper", family: family), .logDiaper(kind: .pee, kidName: nil))
        XCTAssertEqual(AskCommandParser.parse("Sam pooped", family: family), .logDiaper(kind: .poo, kidName: "Sam"))
        XCTAssertEqual(AskCommandParser.parse("Sam fell asleep", family: family), .startSleep(kidName: "Sam"))
        XCTAssertEqual(AskCommandParser.parse("Lucas woke up", family: family), .stopSleep(kidName: "Lucas"))
    }

    func testQuestionsAndOtherTalkAreNotMistakenForLogs() {
        for phrase in ["when did Sam have a bottle", "did Sam have a dirty diaper", "is Sam asleep", "we had a bottle of wine", "I had a bottle of water", "Sam and Lucas had a bottle"] {
            XCTAssertEqual(AskCommandParser.parse(phrase, family: family), .unrecognized, phrase)
        }
    }

    func testTypedCommandsStillWinOverSpokenShapes() {
        XCTAssertEqual(AskCommandParser.parse("log 4 oz for Sam", family: family), .logFeed(amountOz: 4, kidName: "Sam"))
        XCTAssertEqual(AskCommandParser.parse("log a wet diaper", family: family), .logDiaper(kind: .pee, kidName: nil))
    }

    func testAnsweringWhichKidByVoiceIsABareName() {
        let kids = [AskKidRef(id: "1", name: "Sam"), AskKidRef(id: "2", name: "Lucas")]
        XCTAssertEqual(AskKidResolver.bareAnswer("Lucas", kids: kids)?.id, "2")
        XCTAssertEqual(AskKidResolver.bareAnswer("it's Sam", kids: kids)?.id, "1")
        XCTAssertEqual(VoiceCommand.interpret("Lucas"), .say("Lucas"))
    }
}
