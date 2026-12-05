#if DEBUG
import Foundation
import Observation

/// DEBUG-only hooks so XCUITests (and unit tests) can drive voice without a
/// microphone or speaker. Compiled out of Release / TestFlight. Nothing
/// here is shown in the shipping UI.
@MainActor
@Observable
final class VoiceTestProbe {
    static let shared = VoiceTestProbe()

    private(set) var isEnabled = false
    private(set) var autoStart = false
    private(set) var spoken: [String] = []
    var lastSpoken: String { spoken.last ?? "" }

    /// Forced permission/readiness; `nil` means "ready" once transcripts are set.
    private(set) var readinessOverride: VoiceReadiness?
    /// Seconds the fake speaker waits (unless `stop()` is called), so a test
    /// can tap to interrupt mid-reply.
    private(set) var speakDelay: TimeInterval = 0

    private var queue: [String] = []
    private var listenCancelled = false
    private var speakCancelled = false

    private init() {}

    /// Reads launch arguments. Safe to call more than once; later calls
    /// replace the queue if `-SeedVoiceTranscripts` is present.
    func load(from arguments: [String] = ProcessInfo.processInfo.arguments) {
        let hasTranscripts = arguments.contains("-SeedVoiceTranscripts")
        let hasPermission = arguments.contains("-SeedVoicePermission")
        let hasDelay = arguments.contains("-SeedVoiceSpeakDelay")
        autoStart = arguments.contains("-SeedVoiceAutoStart")
        isEnabled = hasTranscripts || hasPermission || hasDelay || autoStart
        guard isEnabled else { return }

        if let value = Self.value(after: "-SeedVoiceTranscripts", in: arguments) {
            queue = value
                .components(separatedBy: "||")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        if let raw = Self.value(after: "-SeedVoicePermission", in: arguments) {
            readinessOverride = Self.readiness(from: raw)
        } else if hasTranscripts || autoStart {
            readinessOverride = .ready
        }
        if let raw = Self.value(after: "-SeedVoiceSpeakDelay", in: arguments), let seconds = TimeInterval(raw) {
            speakDelay = max(0, seconds)
        }
    }

    func resetForTests() {
        isEnabled = false
        autoStart = false
        spoken = []
        readinessOverride = nil
        speakDelay = 0
        queue = []
        listenCancelled = false
        speakCancelled = false
    }

    /// Enqueue more utterances during a test (unit tests only).
    func enqueue(_ transcripts: [String]) {
        isEnabled = true
        if readinessOverride == nil { readinessOverride = .ready }
        queue.append(contentsOf: transcripts)
    }

    func nextListen(updating transcript: (String) -> Void) async -> VoiceListenResult {
        listenCancelled = false
        if let readinessOverride, readinessOverride != .ready, readinessOverride != .needsPermission {
            return .unavailable(readinessOverride)
        }
        if let readinessOverride, readinessOverride == .needsPermission {
            return .unavailable(.needsPermission)
        }
        guard !queue.isEmpty else { return .noSpeech }
        let next = queue.removeFirst()
        if listenCancelled { return .cancelled }
        switch next {
        case "__NO_SPEECH__":
            return .noSpeech
        case "__CANCEL__":
            return .cancelled
        default:
            transcript(next)
            return .heard(next)
        }
    }

    func cancelListen() {
        listenCancelled = true
    }

    func speak(_ text: String) async {
        speakCancelled = false
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        spoken.append(trimmed)
        guard speakDelay > 0 else { return }
        let deadline = Date().addingTimeInterval(speakDelay)
        while Date() < deadline {
            if speakCancelled { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    func stopSpeaking() {
        speakCancelled = true
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    private static func readiness(from raw: String) -> VoiceReadiness {
        switch raw {
        case "microphoneDenied", "micDenied", "denied":
            return .microphoneDenied
        case "speechDenied":
            return .speechDenied
        case "onDeviceUnavailable":
            return .onDeviceUnavailable
        case "recognizerUnavailable":
            return .recognizerUnavailable
        case "needsPermission":
            return .needsPermission
        default:
            return .ready
        }
    }
}

enum UITestHooks {
    static var arguments: [String] { ProcessInfo.processInfo.arguments }

    static func contains(_ flag: String) -> Bool {
        arguments.contains(flag)
    }

    /// Simulated camera denied, even on a simulator with no camera hardware.
    static var cameraDenied: Bool { contains("-SeedCameraDenied") }

    /// Show Take Photo even when the simulator has no camera, so the
    /// permission-denied path can be exercised.
    static var forceCameraControls: Bool { cameraDenied || contains("-SeedCameraAvailable") }

    static var ineligibleSelectedKid: Bool { contains("-SeedIneligibleSelectedKid") }

    static var slashKidName: Bool { contains("-SeedSlashKidName") }

    /// CP-26 round 8: `-homeConcept A|B|C` swaps Home for one of three
    /// design concepts (`HomeConcept`). Debug builds only.
    static var homeConcept: HomeConcept? {
        guard let index = arguments.firstIndex(of: "-homeConcept"), index + 1 < arguments.count else { return nil }
        return HomeConcept(rawValue: arguments[index + 1].uppercased())
    }

    /// Overrides the Home greeting's display name. A missing value, an
    /// empty string, or `__EMPTY__` means no name (salutation alone).
    static var greetingNameOverride: String? {
        guard contains("-SeedGreetingName") else { return nil }
        guard let index = arguments.firstIndex(of: "-SeedGreetingName") else { return nil }
        let next = index + 1 < arguments.count ? arguments[index + 1] : ""
        if next.isEmpty || next == "__EMPTY__" || next.hasPrefix("-") { return "" }
        return next
    }
}
#endif
