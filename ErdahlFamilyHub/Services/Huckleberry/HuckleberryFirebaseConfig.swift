import Foundation

/// Public Firebase client config for the Huckleberry project `simpleintervals`.
///
/// These values are the ones shipped in the Huckleberry app and repeated by
/// the community clients. They are not secrets. Firestore security rules and
/// the parent's password are the access boundary. Nothing here is a parent
/// password, and nothing here is saved as an app preference.
enum HuckleberryFirebaseConfig {
    static let apiKey = "AIzaSyApGVHktXeekGyAt-G6dIeWHUkq2oXqcjg"
    static let projectID = "simpleintervals"
    static let projectNumber = "219218185774"
    static let storageBucket = "simpleintervals.appspot.com"

    /// App id published by the community clients. The platform segment is
    /// `android` because Huckleberry's shared client config is the Android one.
    static let publishedAndroidAppID = "1:219218185774:android:a3e215cc246b92b0"

    /// The iOS SDK rejects any Google app id whose platform segment is not
    /// `ios`, before it talks to the network. The project number and hash are
    /// unchanged. There is no separate iOS app id in the public clients, and
    /// this app does not ship a GoogleService-Info.plist.
    static let iosClientAppID = "1:219218185774:ios:a3e215cc246b92b0"
}
