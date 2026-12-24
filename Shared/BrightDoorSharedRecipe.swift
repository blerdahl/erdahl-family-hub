import Foundation

/// A recipe link or text sent to BrightDoor from the iOS Share Extension
/// (Safari, Pinterest, TikTok, Notes, etc.) and picked up by the main app
/// on its next foreground.
struct PendingSharedRecipe: Codable, Equatable {
    enum Kind: String, Codable, Equatable {
        case url
        case text
    }

    var kind: Kind
    var value: String
    var createdAt: Date
}

/// Persists one pending shared recipe across the App Group container shared
/// between ErdahlFamilyHub and BrightDoorShareExtension.
enum BrightDoorSharedRecipeStore {
    static let appGroupID = "group.com.erdahl.familyhub"
    static let storageKey = "brightdoor.pendingSharedRecipe.v1"
    /// Ignore shares older than 24 hours so a forgotten share doesn't pop up days later.
    static let maxAge: TimeInterval = 24 * 60 * 60

    static func save(_ pending: PendingSharedRecipe, defaults: UserDefaults? = nil) {
        guard let store = defaults ?? UserDefaults(suiteName: appGroupID),
              let data = try? JSONEncoder().encode(pending) else {
            return
        }
        store.set(data, forKey: storageKey)
    }

    static func peek(defaults: UserDefaults? = nil, now: Date = Date()) -> PendingSharedRecipe? {
        guard let store = defaults ?? UserDefaults(suiteName: appGroupID),
              let data = store.data(forKey: storageKey),
              let pending = try? JSONDecoder().decode(PendingSharedRecipe.self, from: data) else {
            return nil
        }
        if now.timeIntervalSince(pending.createdAt) > maxAge {
            store.removeObject(forKey: storageKey)
            return nil
        }
        return pending
    }

    static func consume(defaults: UserDefaults? = nil, now: Date = Date()) -> PendingSharedRecipe? {
        let store = defaults ?? UserDefaults(suiteName: appGroupID)
        let pending = peek(defaults: store, now: now)
        store?.removeObject(forKey: storageKey)
        return pending
    }

    /// Extracts an http/https URL from shared plain text when an app (such as
    /// TikTok or Pinterest) shares a message containing a link rather than a bare URL.
    static func firstHTTPURLString(in text: String) -> String? {
        let pattern = #"https?://[^\s<>")\]']+"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              let r = Range(match.range, in: text) else {
            return nil
        }
        let cleaned = String(text[r]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)]}"))
        return URL(string: cleaned) != nil ? cleaned : nil
    }
}
