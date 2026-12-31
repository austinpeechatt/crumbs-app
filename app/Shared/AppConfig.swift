import Foundation

/// Values set once in Config/Crumbs.xcconfig and passed in through Info.plist, so the app
/// and the share extension always agree. Nothing here is personal: change the xcconfig.
enum AppConfig {
    /// The MAIN app's bundle id, read from the `CrumbsAppBundleID` key both targets carry.
    /// (The share extension's own id ends in `.share`, so Bundle.main.bundleIdentifier
    /// would be wrong there.)
    static let appBundleID: String = value("CrumbsAppBundleID") ?? "com.example.crumbs"

    /// The App Group both targets share.
    static let appGroup: String = value("CrumbsAppGroup") ?? "group.\(appBundleID)"

    private static func value(_ key: String) -> String? {
        guard let v = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let t = v.trimmingCharacters(in: .whitespaces)
        // An unexpanded "$(...)" means the build setting was missing.
        return t.isEmpty || t.hasPrefix("$(") ? nil : t
    }
}
