import Foundation

/// File locations shared by the app and the share extension (App Group container).
enum SharedStorage {
    static var appGroup: String { AppConfig.appGroup }

    /// Root folder. Falls back to Documents when the App Group isn't available
    /// (unit tests, unsigned simulator builds).
    static var root: URL {
        if let override = rootOverride { return override }
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            return url
        }
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// Tests point this at a temp folder.
    nonisolated(unsafe) static var rootOverride: URL?

    static var placesFile: URL { root.appendingPathComponent("places.json") }
    static var inboxFolder: URL { folder("inbox") }
    static var photosFolder: URL { folder("photos") }
    static var snapshotsFolder: URL { folder("snapshots") }

    private static func folder(_ name: String) -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

/// A place saved from the share sheet, waiting for the app to pick it up.
/// The extension never touches places.json directly, so the two can't clobber each other.
enum Inbox {
    static func write(_ place: Place) throws {
        let url = SharedStorage.inboxFolder.appendingPathComponent("\(place.id.uuidString).json")
        try SharedStorage.encoder.encode(place).write(to: url, options: .atomic)
    }

    /// Waiting items, oldest first. Nothing is deleted here: call `remove` only after the
    /// app has saved them. Files that can't be read move to inbox/failed/ (kept, not lost).
    static func pending() -> [(file: URL, place: Place)] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: SharedStorage.inboxFolder, includingPropertiesForKeys: nil) else { return [] }
        var out: [(URL, Place)] = []
        for file in files where file.pathExtension == "json" {
            if let data = try? Data(contentsOf: file), let place = try? SharedStorage.decoder.decode(Place.self, from: data) {
                out.append((file, place))
            } else {
                let failed = SharedStorage.inboxFolder.appendingPathComponent("failed", isDirectory: true)
                try? fm.createDirectory(at: failed, withIntermediateDirectories: true)
                try? fm.moveItem(at: file, to: failed.appendingPathComponent(file.lastPathComponent))
            }
        }
        return out.sorted { $0.1.createdAt < $1.1.createdAt }.map { (file: $0.0, place: $0.1) }
    }

    static func remove(_ files: [URL]) {
        for f in files { try? FileManager.default.removeItem(at: f) }
    }
}
