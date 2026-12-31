import Foundation

/// The Google API key is restricted to the MAIN app's bundle id. Every request to
/// googleapis.com sends this header with that id, so Google accepts it from the app
/// and from the share extension alike (the extension's own id ends in `.share`, which
/// Google would reject). It comes from Config/Crumbs.xcconfig via Info.plist, never from
/// Bundle.main.bundleIdentifier.
enum GoogleKeySafety {
    static let header = "X-Ios-Bundle-Identifier"
    static var appBundleID: String { AppConfig.appBundleID }

    static func sign(_ request: inout URLRequest) {
        request.setValue(appBundleID, forHTTPHeaderField: header)
    }
}
