import Foundation

/// Permission state for one voice permission, without importing Speech or
/// AVFoundation, so the rules below stay unit-testable on any platform.
enum VoiceAuthStatus: Equatable {
    case notDetermined
    case denied
    case restricted
    case authorized
}

/// Whether voice can start right now, and if not, what to tell the person.
/// Speech recognition is only ever on-device: when this phone can't do it
/// for the current language, voice stays off and typing keeps working —
/// nothing is ever sent to a server.
enum VoiceReadiness: Equatable {
    case ready
    /// Permissions haven't been asked yet; asking is the next step.
    case needsPermission
    case microphoneDenied
    case speechDenied
    case onDeviceUnavailable
    case recognizerUnavailable

    static func evaluate(
        speech: VoiceAuthStatus,
        microphone: VoiceAuthStatus,
        recognizerAvailable: Bool,
        supportsOnDevice: Bool
    ) -> VoiceReadiness {
        if microphone == .denied || microphone == .restricted { return .microphoneDenied }
        if speech == .denied || speech == .restricted { return .speechDenied }
        if !recognizerAvailable { return .recognizerUnavailable }
        if !supportsOnDevice { return .onDeviceUnavailable }
        if speech == .notDetermined || microphone == .notDetermined { return .needsPermission }
        return .ready
    }

    /// A short, plain message for the notice row; nil when voice is fine.
    var message: String? {
        switch self {
        case .ready, .needsPermission:
            return nil
        case .microphoneDenied:
            return "Microphone access is off. Turn it on in Settings to talk to Ask."
        case .speechDenied:
            return "Speech recognition is off. Turn it on in Settings to talk to Ask."
        case .onDeviceUnavailable:
            return "Talking to Ask needs on-device speech recognition, which this phone doesn’t have for your language. You can still type."
        case .recognizerUnavailable:
            return "Speech recognition isn’t available right now. You can still type."
        }
    }

    /// Whether the notice should offer an "Open Settings" button.
    var offersSettings: Bool {
        self == .microphoneDenied || self == .speechDenied
    }
}

/// What a spoken turn means before it reaches Ask: end the conversation,
/// press Undo or Open on the last reply, or just say something to Ask.
enum VoiceCommand: Equatable {
    case end
    case undo
    case open
    case say(String)

    private static let endPhrases: Set<String> = [
        "done", "i'm done", "im done", "we're done", "were done", "all done",
        "stop", "stop listening", "stop talking", "that's all", "thats all", "that is all",
        "that's it", "thats it", "that is it", "thanks", "thank you", "thanks a lot",
        "thank you very much", "no thanks", "no thank you", "bye", "goodbye", "good bye",
        "never mind", "nevermind", "cancel", "exit", "end", "quit"
    ]
    private static let undoPhrases: Set<String> = [
        "undo", "undo that", "undo it", "undo this", "take that back", "undo the last one",
        "undo last one", "reverse that"
    ]
    private static let openPhrases: Set<String> = [
        "open", "open it", "open that", "open this", "show me", "show me that", "show me it", "go there", "take me there"
    ]
    private static let fillerWords: Set<String> = ["ok", "okay", "hey", "please", "ask", "um", "uh", "so", "alright", "all", "right"]

    /// `transcript` as heard. Only a whole-utterance match counts, so
    /// "stop the timer" or "thanks for the reminder, add milk" still go to Ask.
    static func interpret(_ transcript: String) -> VoiceCommand {
        let cleaned = clean(transcript)
        guard !cleaned.isEmpty else { return .say("") }
        if endPhrases.contains(cleaned) || endPhrases.contains(stripFillers(cleaned)) || isThanksThenDone(cleaned) {
            return .end
        }
        if undoPhrases.contains(cleaned) || undoPhrases.contains(stripFillers(cleaned)) { return .undo }
        if openPhrases.contains(cleaned) || openPhrases.contains(stripFillers(cleaned)) { return .open }
        return .say(transcript.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// "thanks that's all", "thank you, that's it" — an end phrase after thanks.
    private static func isThanksThenDone(_ cleaned: String) -> Bool {
        for lead in ["thanks ", "thank you ", "ok thanks ", "okay thanks "] where cleaned.hasPrefix(lead) {
            let rest = String(cleaned.dropFirst(lead.count))
            if endPhrases.contains(rest) { return true }
        }
        return false
    }

    private static func stripFillers(_ text: String) -> String {
        text.split(separator: " ").filter { !fillerWords.contains(String($0)) }.joined(separator: " ")
    }

    private static func clean(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "\u{2019}", with: "'")
        var kept = ""
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "'" {
                kept.unicodeScalars.append(scalar)
            } else {
                kept.append(" ")
            }
        }
        return kept.split(separator: " ").joined(separator: " ")
    }
}

/// Turns an Ask reply (written for the screen) into something short to say.
enum VoiceSpeech {
    /// Longest thing Ask reads aloud; longer answers get their first
    /// sentences plus a pointer to the screen.
    static let maxSpokenLength = 220
    static let screenPointer = "The rest is on screen."

    static func spoken(from reply: String, maxLength: Int = maxSpokenLength) -> String {
        let plain = plainText(reply)
        guard !plain.isEmpty else { return "" }
        if plain.count <= maxLength { return plain }

        var picked = ""
        for sentence in sentences(in: plain) {
            let candidate = picked.isEmpty ? sentence : picked + " " + sentence
            if candidate.count > maxLength { break }
            picked = candidate
        }
        if picked.isEmpty {
            // One very long sentence: cut at a word boundary.
            let cut = String(plain.prefix(maxLength))
            let trimmed = cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? cut
            picked = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-")) + "."
        }
        return picked + " " + screenPointer
    }

    /// Markdown marks, bullets, emoji and symbols removed; line breaks read
    /// as sentence breaks; whitespace collapsed.
    static func plainText(_ text: String) -> String {
        var lines: [String] = []
        for rawLine in text.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            while let first = line.first, "#>*-•–—·".contains(first) || first == " " {
                line.removeFirst()
            }
            line = line.replacingOccurrences(of: "**", with: "")
                .replacingOccurrences(of: "__", with: "")
                .replacingOccurrences(of: "`", with: "")
                .replacingOccurrences(of: "*", with: "")
            line = removeSymbols(from: line)
            line = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !line.isEmpty else { continue }
            if let last = line.last, !".!?:".contains(last) { line += "." }
            lines.append(line)
        }
        return lines.joined(separator: " ")
    }

    private static func removeSymbols(from text: String) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            let props = scalar.properties
            if props.isEmojiPresentation || (props.isEmoji && scalar.value > 0x238C) { continue }
            if scalar.value == 0xFE0F || scalar.value == 0x200D { continue }
            out.unicodeScalars.append(scalar)
        }
        return out
    }

    private static func sentences(in text: String) -> [String] {
        var result: [String] = []
        var current = ""
        let characters = Array(text)
        for (index, character) in characters.enumerated() {
            current.append(character)
            guard ".!?".contains(character) else { continue }
            let next = index + 1 < characters.count ? characters[index + 1] : " "
            // A period inside "4.5 oz" or "3:15 p.m." isn't a sentence end.
            let previousIsDigit = index > 0 && characters[index - 1].isNumber
            if next == " " && !(character == "." && previousIsDigit && next.isNumber) {
                result.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            }
        }
        let rest = current.trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { result.append(rest) }
        return result
    }
}

/// How long the voice loop waits at each point.
enum VoiceTiming {
    /// Quiet after the person has said something: the turn is over.
    static let silenceAfterSpeech: TimeInterval = 1.5
    /// Quiet from the start (nothing said at all): the conversation is over.
    static let noSpeechTimeout: TimeInterval = 8
}


/// One pass of the spoken conversation after something was heard: end,
/// undo, open, or send the words to Ask and speak the reply. AskView (and
/// the unit tests) share this so the rules aren't forked.
enum VoiceLoopStep: Equatable {
    /// Keep listening after speaking the reply (or a short status).
    case `continue`
    case finished(VoiceLoopEnd)
}

enum VoiceLoopEnd: Equatable {
    case ended
    case opened
    case quotaReached
    case cancelled
}

/// What Ask returned for a spoken turn.
enum VoiceSubmitOutcome: Equatable {
    /// A reply to speak, then keep listening.
    case reply(String)
    /// The free-question limit blocked it.
    case blocked
    /// The conversation was ended while Ask was thinking.
    case cancelled
}

enum VoiceConversationLoop {
    static let nothingToUndo = "There’s nothing to undo."
    static let undone = "Undone."
    static let nothingToOpen = "There’s nothing to open."
    static let quotaReached = "You’ve used today’s free questions."

    /// `undo`/`open` return whether there was something to do.
    static func handleHeard(
        _ heard: String,
        submit: (String) async -> VoiceSubmitOutcome,
        undo: () -> Bool,
        open: () -> Bool,
        speak: (String) async -> Void
    ) async -> VoiceLoopStep {
        switch VoiceCommand.interpret(heard) {
        case .end:
            return .finished(.ended)
        case .undo:
            await speak(undo() ? undone : nothingToUndo)
            return .continue
        case .open:
            if open() { return .finished(.opened) }
            await speak(nothingToOpen)
            return .continue
        case .say(let text):
            guard !text.isEmpty else { return .continue }
            switch await submit(text) {
            case .reply(let answer):
                await speak(VoiceSpeech.spoken(from: answer))
                return .continue
            case .blocked:
                await speak(quotaReached)
                return .finished(.quotaReached)
            case .cancelled:
                return .finished(.cancelled)
            }
        }
    }
}
