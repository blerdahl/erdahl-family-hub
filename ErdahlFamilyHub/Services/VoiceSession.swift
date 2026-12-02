import AVFoundation
import Observation
import Speech
import UIKit

/// How one listening turn ended.
enum VoiceListenResult: Equatable {
    case heard(String)
    /// Nothing was said before `VoiceTiming.noSpeechTimeout`.
    case noSpeech
    case cancelled
    case unavailable(VoiceReadiness)
}

/// Audio session hand-off for voice mode. One session for the whole spoken
/// conversation (listen, speak, listen, ...), released the moment it ends so
/// Siri, Live Activities and other apps' audio are left as they were.
enum VoiceAudioSession {
    static func activate() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.duckOthers, .defaultToSpeaker, .allowBluetooth])
        try session.setActive(true)
    }

    static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// On-device speech-to-text for one utterance at a time. Recognition is
/// always `requiresOnDeviceRecognition = true`; when a phone can't do that
/// for the current language, voice reports `.onDeviceUnavailable` instead
/// of ever falling back to a server.
@MainActor
@Observable
final class VoiceListener {
    private(set) var isListening = false
    /// Live partial transcript of the utterance being heard.
    private(set) var transcript = ""
    private(set) var readiness: VoiceReadiness = .needsPermission

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var continuation: CheckedContinuation<VoiceListenResult, Never>?
    @ObservationIgnored private var silenceTimer: Task<Void, Never>?
    @ObservationIgnored private var noSpeechTimer: Task<Void, Never>?
    @ObservationIgnored private var interruptionObserver: NSObjectProtocol?

    init() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
            Task { @MainActor in self?.cancel() }
        }
    }

    deinit {
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
    }

    // MARK: - Readiness

    private func makeRecognizer() -> SFSpeechRecognizer? {
        SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    }

    private static func status(_ status: SFSpeechRecognizerAuthorizationStatus) -> VoiceAuthStatus {
        switch status {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .restricted: return .restricted
        case .authorized: return .authorized
        @unknown default: return .denied
        }
    }

    private static func status(_ permission: AVAudioApplication.recordPermission) -> VoiceAuthStatus {
        switch permission {
        case .undetermined: return .notDetermined
        case .denied: return .denied
        case .granted: return .authorized
        @unknown default: return .denied
        }
    }

    /// Where voice stands right now. Never shows a permission prompt.
    @discardableResult
    func refreshReadiness() -> VoiceReadiness {
        let recognizer = makeRecognizer()
        let state = VoiceReadiness.evaluate(
            speech: Self.status(SFSpeechRecognizer.authorizationStatus()),
            microphone: Self.status(AVAudioApplication.shared.recordPermission),
            recognizerAvailable: recognizer?.isAvailable ?? false,
            supportsOnDevice: recognizer?.supportsOnDeviceRecognition ?? false
        )
        readiness = state
        return state
    }

    private func requestPermissionsIfNeeded() async -> VoiceReadiness {
        var state = refreshReadiness()
        guard state == .needsPermission else { return state }
        if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
            _ = await Self.requestSpeechAuthorization()
        }
        if AVAudioApplication.shared.recordPermission == .undetermined {
            _ = await AVAudioApplication.requestRecordPermission()
        }
        state = refreshReadiness()
        return state
    }

    // MARK: - Callbacks that run off the main thread
    // Built in nonisolated helpers so they never inherit main-actor
    // isolation: Speech and AVAudioEngine call them on their own queues.

    nonisolated private static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { (cont: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
    }

    nonisolated private static func tapBlock(for request: SFSpeechAudioBufferRecognitionRequest) -> AVAudioNodeTapBlock {
        { buffer, _ in request.append(buffer) }
    }

    nonisolated private static func resultHandler(owner: VoiceListener) -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
        { [weak owner] result, error in
            // Copy plain values out; don't carry the result across actors.
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in
                owner?.received(text: text, isFinal: isFinal, failed: failed)
            }
        }
    }

    // MARK: - Listening

    /// Listens for one utterance and returns it. Ends after a short quiet
    /// once something was said, or `.noSpeech` when nothing was said at all.
    func listen(contextualStrings: [String]) async -> VoiceListenResult {
        guard continuation == nil else { return .cancelled }
        #if DEBUG
        if VoiceTestProbe.shared.isEnabled {
            isListening = true
            let result = await VoiceTestProbe.shared.nextListen(updating: { self.transcript = $0 })
            isListening = false
            return result
        }
        #endif
        let state = await requestPermissionsIfNeeded()
        guard state == .ready, let recognizer = makeRecognizer() else { return .unavailable(state) }

        do {
            try VoiceAudioSession.activate()
        } catch {
            return .unavailable(.recognizerUnavailable)
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = false
        request.taskHint = .dictation
        request.contextualStrings = contextualStrings

        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { return .unavailable(.recognizerUnavailable) }
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tapBlock(for: request))
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            return .unavailable(.recognizerUnavailable)
        }

        self.recognizer = recognizer
        self.request = request
        transcript = ""
        isListening = true

        return await withCheckedContinuation { (cont: CheckedContinuation<VoiceListenResult, Never>) in
            continuation = cont
            task = recognizer.recognitionTask(with: request, resultHandler: Self.resultHandler(owner: self))
            noSpeechTimer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(VoiceTiming.noSpeechTimeout))
                guard !Task.isCancelled else { return }
                await self?.finish(.noSpeech)
            }
        }
    }

    func cancel() {
        #if DEBUG
        if VoiceTestProbe.shared.isEnabled {
            VoiceTestProbe.shared.cancelListen()
            isListening = false
            return
        }
        #endif
        finish(.cancelled)
    }

    private func received(text: String?, isFinal: Bool, failed: Bool) {
        guard isListening else { return }
        if let text, !text.isEmpty {
            noSpeechTimer?.cancel()
            if text != transcript {
                transcript = text
                restartSilenceTimer()
            }
            if isFinal {
                finish(.heard(text))
                return
            }
        }
        if failed || isFinal {
            let heard = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            finish(heard.isEmpty ? .noSpeech : .heard(heard))
        }
    }

    private func restartSilenceTimer() {
        silenceTimer?.cancel()
        silenceTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(VoiceTiming.silenceAfterSpeech))
            guard !Task.isCancelled else { return }
            await self?.silenceElapsed()
        }
    }

    private func silenceElapsed() {
        let heard = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        finish(heard.isEmpty ? .noSpeech : .heard(heard))
    }

    /// Tears down audio and recognition, then resumes the waiting caller
    /// exactly once.
    private func finish(_ result: VoiceListenResult) {
        silenceTimer?.cancel()
        noSpeechTimer?.cancel()
        silenceTimer = nil
        noSpeechTimer = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        recognizer = nil
        isListening = false
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(returning: result)
    }
}

/// Reads replies aloud with the system voice. Sequential by design: the
/// caller awaits `speak`, and only then starts listening again, so the phone
/// never hears itself.
@MainActor
final class VoiceSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var continuation: CheckedContinuation<Void, Never>?

    var isSpeaking: Bool { synthesizer.isSpeaking }

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Returns when the text has been spoken, or speaking was stopped.
    func speak(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        #if DEBUG
        if VoiceTestProbe.shared.isEnabled {
            await VoiceTestProbe.shared.speak(trimmed)
            return
        }
        #endif
        stop()
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = AVSpeechSynthesisVoice(language: Locale.current.identifier.replacingOccurrences(of: "_", with: "-"))
            ?? AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            continuation = cont
            synthesizer.speak(utterance)
        }
    }

    func stop() {
        #if DEBUG
        if VoiceTestProbe.shared.isEnabled {
            VoiceTestProbe.shared.stopSpeaking()
            return
        }
        #endif
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        resume()
    }

    private func resume() {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.resume() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.resume() }
    }
}
