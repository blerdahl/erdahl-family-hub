import Contacts
import EventKit

enum AccessMapping {
    static func reminders(_ status: EKAuthorizationStatus) -> HubAccess {
        // Raw value 3 is the pre-iOS 17 `.authorized` case. Comparing the symbol
        // warns because it is deprecated, and full access is what this app needs.
        if status == .fullAccess || status.rawValue == 3 {
            return .granted
        }
        if status == .writeOnly { return .writeOnly }
        if status == .notDetermined { return .notDetermined }
        if status == .denied { return .denied }
        if status == .restricted { return .restricted }
        return .denied
    }

    static func contacts(_ status: CNAuthorizationStatus) -> HubAccess {
        if status == .authorized { return .granted }
        if status == .notDetermined { return .notDetermined }
        if status == .denied { return .denied }
        if status == .restricted { return .restricted }
        // iOS 18 added `.limited` (raw value 4). The symbol is not referenced so
        // the project still builds with the iOS 17 SDK.
        if status.rawValue == 4 { return .granted }
        return .denied
    }
}
