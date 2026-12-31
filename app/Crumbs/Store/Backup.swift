import Foundation
import Observation

/// Keeps copies of your log in a folder you pick in iCloud Drive (Files app).
/// No Apple-ID setup in Xcode needed.
///
/// - `Crumbs-backup.json` is rewritten after every change (debounced).
/// - `History/Crumbs-YYYY-MM-DD.json`: one copy per day, last 14 days.
/// - `History/Crumbs-YYYY-MM-DD-before-<reason>-HHmmss.json`: written before any restore or
///   "keep going", never pruned, so no single action can erase the last good copy.
/// - A write that would shrink a 6+ spot backup below half is HELD and you're asked.
/// - A picked folder stays "pending" (no writes at all) until you choose what to do with it.
/// - All iCloud file work runs off the main thread.
@MainActor
@Observable
final class Backup {
    static let bookmarkKey = "backup.folderBookmark"
    static let fileName = "Crumbs-backup.json"
    static let historyDays = 14

    enum WriteResult: Equatable { case saved, held, unreachable, failed(String), off }
    enum ReadResult { case found(BackupFile), missing, unreadable }

    struct PendingFolder {
        let bookmark: Data
        let name: String
    }

    private(set) var folderName: String?
    private(set) var lastBackup: Date?
    private(set) var lastError: String?
    /// Set when a write was held because it would shrink the backup a lot.
    private(set) var heldShrink: (backup: Int, now: Int)?
    private(set) var isWorking = false
    /// Off in sample-data mode so it can never touch the real backup.
    var enabled = true

    private let defaults: UserDefaults
    private var pending: Task<Void, Never>?
    private var lastCount: Int {
        get { defaults.integer(forKey: "backup.lastCount") }
        set { defaults.set(newValue, forKey: "backup.lastCount") }
    }
    /// After "Not now", don't ask again until the spot count changes.
    private var declinedAtCount: Int?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if defaults.data(forKey: Self.bookmarkKey) != nil {
            folderName = defaults.string(forKey: "backup.folderName") ?? resolve(defaults.data(forKey: Self.bookmarkKey))?.lastPathComponent
        }
        lastBackup = defaults.object(forKey: "backup.last") as? Date
    }

    var isOn: Bool { folderName != nil }

    /// The picked iCloud folder (security-scoped; use `Backup.withAccess`). Nil when off.
    func folderURL() -> URL? {
        guard enabled else { return nil }
        return resolve(defaults.data(forKey: Self.bookmarkKey))
    }

    // MARK: Choosing a folder (two steps: look first, commit after the user decides)

    func prepare(folder url: URL) -> PendingFolder? {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? url.bookmarkData() else {
            lastError = "Couldn't remember that folder. Try picking it again."
            return nil
        }
        return PendingFolder(bookmark: data, name: url.lastPathComponent)
    }

    func readBackup(in folder: PendingFolder) async -> ReadResult {
        guard let url = resolve(folder.bookmark) else { return .unreadable }
        return await Self.readFile(named: Self.fileName, in: url, subfolder: nil)
    }

    /// Makes the pending folder THE backup folder. Writes only happen after this.
    func commit(_ folder: PendingFolder, knownCount: Int) {
        defaults.set(folder.bookmark, forKey: Self.bookmarkKey)
        defaults.set(folder.name, forKey: "backup.folderName")
        folderName = folder.name
        lastCount = knownCount
        lastError = nil
        heldShrink = nil
        declinedAtCount = nil
    }

    func turnOff() {
        pending?.cancel()
        defaults.removeObject(forKey: Self.bookmarkKey)
        defaults.removeObject(forKey: "backup.folderName")
        folderName = nil
        heldShrink = nil
    }

    // MARK: Writing

    /// Debounced: a burst of edits makes one write.
    func schedule(_ places: [Place]) {
        guard enabled, isOn else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let self else { return }
            _ = await self.write(places)
        }
    }

    /// A change is still waiting out the debounce: write it now (the app is closing).
    func flush(_ places: [Place]) async {
        guard enabled, isOn, let p = pending else { return }
        p.cancel()
        pending = nil
        _ = await write(places)
    }

    func declineHold() {
        if let h = heldShrink { declinedAtCount = h.now }
        heldShrink = nil
    }

    /// - Parameter force: skip the shrink guard (you confirmed it).
    @discardableResult
    func write(_ places: [Place], force: Bool = false) async -> WriteResult {
        guard enabled, isOn else { return .off }
        guard let folder = resolve(defaults.data(forKey: Self.bookmarkKey)) else {
            lastError = "Can't reach your backup folder. Pick it again in Settings."
            heldShrink = nil
            return .unreachable
        }
        // Never replace a backup with an empty list unless you confirmed it.
        if !force, places.isEmpty {
            // Ask only if there was something to lose; a brand-new list just waits.
            heldShrink = lastCount > 0 ? (lastCount, 0) : nil
            return .held
        }
        if !force, lastCount >= 6, places.count * 2 < lastCount {
            if declinedAtCount == places.count { return .held }   // you said "Not now" to this exact state
            heldShrink = (lastCount, places.count)
            return .held
        }
        let data: Data
        do { data = try SharedStorage.encoder.encode(BackupFile(savedAt: Date(), places: places)) }
        catch { return fail("Backup didn't save: \(error.localizedDescription)") }
        let day = Self.day(Date())
        isWorking = true
        defer { isWorking = false }
        let error: String? = await Task.detached {
            Self.withAccess(folder) {
                do {
                    try Self.coordinatedWrite(data, to: folder.appendingPathComponent(Self.fileName))
                    let history = folder.appendingPathComponent("History", isDirectory: true)
                    try? FileManager.default.createDirectory(at: history, withIntermediateDirectories: true)
                    try Self.coordinatedWrite(data, to: history.appendingPathComponent("Crumbs-\(day).json"))
                    Self.prune(history)
                    return nil
                } catch {
                    return error.localizedDescription
                }
            }
        }.value
        if let error { return fail("Backup didn't save: \(error)") }
        lastBackup = Date()
        defaults.set(lastBackup, forKey: "backup.last")
        lastCount = places.count
        heldShrink = nil
        declinedAtCount = nil
        lastError = nil
        return .saved
    }

    private func fail(_ message: String) -> WriteResult {
        lastError = message
        heldShrink = nil
        return .failed(message)
    }

    /// Copies the current main backup into History under a name that's never pruned.
    /// Call before anything that replaces data (restore, keep going, overwrite).
    func preserveCurrent(reason: String) async {
        guard enabled, let folder = resolve(defaults.data(forKey: Self.bookmarkKey)) else { return }
        let stamp = Self.day(Date()) + "-before-\(reason)-" + Self.time(Date())
        await Task.detached {
            Self.withAccess(folder) {
                let src = folder.appendingPathComponent(Self.fileName)
                try? FileManager.default.startDownloadingUbiquitousItem(at: src)
                let history = folder.appendingPathComponent("History", isDirectory: true)
                try? FileManager.default.createDirectory(at: history, withIntermediateDirectories: true)
                var err: NSError?
                NSFileCoordinator().coordinate(readingItemAt: src, options: [], error: &err) { url in
                    if let data = try? Data(contentsOf: url) {
                        try? Self.coordinatedWrite(data, to: history.appendingPathComponent("Crumbs-\(stamp).json"))
                    }
                }
            }
        }.value
    }

    // MARK: Reading

    func readBackup() async -> ReadResult {
        guard let folder = resolve(defaults.data(forKey: Self.bookmarkKey)) else { return .unreadable }
        isWorking = true
        defer { isWorking = false }
        return await Self.readFile(named: Self.fileName, in: folder, subfolder: nil)
    }

    /// Daily copies + before-restore copies, newest first.
    func history() async -> [(label: String, file: BackupFile)] {
        guard let folder = resolve(defaults.data(forKey: Self.bookmarkKey)) else { return [] }
        isWorking = true
        defer { isWorking = false }
        let names: [String] = await Task.detached {
            Self.withAccess(folder) {
                let dir = folder.appendingPathComponent("History", isDirectory: true)
                return ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
                    .map { $0.hasPrefix(".") && $0.hasSuffix(".icloud") ? String($0.dropFirst().dropLast(7)) : $0 }
                    .filter { $0.hasPrefix("Crumbs-") && $0.hasSuffix(".json") }
                    .sorted(by: >)
            }
        }.value
        var out: [(String, BackupFile)] = []
        for name in names.prefix(30) {
            if case .found(let f) = await Self.readFile(named: name, in: folder, subfolder: "History") {
                let label = String(name.dropFirst(7).dropLast(5))
                    .replacingOccurrences(of: "-before-", with: " · before ")
                out.append((label, f))
            }
        }
        return out.map { (label: $0.0, file: $0.1) }
    }

    // MARK: File helpers (nonisolated, run off the main thread)

    nonisolated private static func readFile(named name: String, in folder: URL, subfolder: String?) async -> ReadResult {
        await Task.detached {
            withAccess(folder) {
                var dir = folder
                if let subfolder { dir = dir.appendingPathComponent(subfolder, isDirectory: true) }
                let target = dir.appendingPathComponent(name)
                let placeholder = dir.appendingPathComponent(".\(name).icloud")
                let fm = FileManager.default
                guard fm.fileExists(atPath: target.path) || fm.fileExists(atPath: placeholder.path) else { return .missing }
                try? fm.startDownloadingUbiquitousItem(at: target)
                var result: ReadResult = .unreadable
                var err: NSError?
                // Coordinated read waits for iCloud to deliver the file.
                NSFileCoordinator().coordinate(readingItemAt: target, options: [], error: &err) { url in
                    if let data = try? Data(contentsOf: url),
                       let file = try? SharedStorage.decoder.decode(BackupFile.self, from: data) {
                        result = .found(file)
                    }
                }
                return result
            }
        }.value
    }

    nonisolated static func withAccess<T>(_ url: URL, _ body: () -> T) -> T {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        return body()
    }

    nonisolated static func coordinatedWrite(_ data: Data, to target: URL) throws {
        var coordError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &coordError) { url in
            do { try data.write(to: url, options: .atomic) } catch { writeError = error }
        }
        if let e = coordError ?? writeError { throw e }
    }

    /// Keeps the newest N plain daily files; "before-…" safety copies are never pruned.
    nonisolated private static func prune(_ history: URL) {
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: history.path) else { return }
        let daily = files.filter { $0.count == "Crumbs-2026-12-24.json".count && $0.hasPrefix("Crumbs-") && $0.hasSuffix(".json") }
            .sorted(by: >)
        for old in daily.dropFirst(historyDays) {
            try? FileManager.default.removeItem(at: history.appendingPathComponent(old))
        }
    }

    private func resolve(_ data: Data?) -> URL? {
        guard let data else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        if stale, data == defaults.data(forKey: Self.bookmarkKey) {
            let access = url.startAccessingSecurityScopedResource()
            if let fresh = try? url.bookmarkData() { defaults.set(fresh, forKey: Self.bookmarkKey) }
            if access { url.stopAccessingSecurityScopedResource() }
        }
        return url
    }

    nonisolated private static func day(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    nonisolated private static func time(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HHmmss"
        return f.string(from: d)
    }
}

struct BackupFile: Codable, Sendable {
    var savedAt: Date
    var places: [Place]
    /// Records in the file that couldn't be read (not saved; shown before a restore).
    var dropped = 0
    /// The file has a places list but it couldn't be read at all.
    var unreadableSpots = false

    private enum CodingKeys: String, CodingKey { case savedAt, places }

    init(savedAt: Date, places: [Place]) {
        self.savedAt = savedAt
        self.places = places
    }

    /// Lossy, like the main store: one bad record never makes the whole backup unreadable.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        savedAt = (try? c.decode(Date.self, forKey: .savedAt)) ?? .distantPast
        if let lossy = try? c.decode(LossyPlaces.self, forKey: .places) {
            places = lossy.places
            dropped = lossy.dropped
        } else {
            places = []
            unreadableSpots = c.contains(.places)
        }
    }
}
