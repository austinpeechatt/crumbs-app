import Foundation
import Observation

/// One note from the Notes tab: an idea, an edit or a bug, to read on your Mac.
/// Markdown files with a front-matter header, so `tools/notes.sh`
/// works on both:
///
///     ---
///     id: <UUID>
///     kind: note|edit|bug
///     created: <iso>
///     updated: <iso>
///     status: open|done
///     shipped: <build>        (optional, set from the Mac)
///     reply: <one line>       (optional, set from the Mac)
///     ---
///     <body>
struct Note: Identifiable, Hashable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case note, edit, bug
        var label: String {
            switch self {
            case .note: "Idea"
            case .edit: "Edit"
            case .bug: "Bug"
            }
        }
        var symbol: String {
            switch self {
            case .note: "lightbulb"
            case .edit: "pencil"
            case .bug: "ladybug"
            }
        }
    }

    var id: UUID
    var kind: Kind = .note
    var created: Date
    var updated: Date
    var done = false
    var shipped: String?
    var reply: String?
    var body: String
    var fileName: String
    /// Header keys this app doesn't know, kept as-is so nothing written on the Mac is lost.
    var extra: [String: String] = [:]

    init(body: String, kind: Kind, now: Date = Date()) {
        id = UUID()
        self.kind = kind
        created = now
        updated = now
        self.body = body
        fileName = Note.fileName(created: now, id: id)
    }

    var title: String {
        body.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? "Empty note"
    }

    static func fileName(created: Date, id: UUID) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        return "\(f.string(from: created))-\(id.uuidString.prefix(6).lowercased()).md"
    }

    // MARK: Text format

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static func date(_ s: String?) -> Date? {
        guard let s else { return nil }
        if let d = iso.date(from: s) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: s)
    }

    /// Nil when the text has no readable header with an id.
    static func parse(_ text: String, fileName: String) -> Note? {
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if let first = lines.first, first.hasPrefix("\u{FEFF}") { lines[0] = String(first.dropFirst()) }
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---",
              let close = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) else { return nil }
        var keys: [String: String] = [:]
        for line in lines[1..<close] {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            keys[k] = v
        }
        guard let idText = keys["id"], let id = UUID(uuidString: idText) else { return nil }
        let created = date(keys["created"]) ?? Date(timeIntervalSince1970: 0)
        var note = Note(body: "", kind: Kind(rawValue: keys["kind"]?.lowercased() ?? "") ?? .note, now: created)
        note.id = id
        note.updated = date(keys["updated"]) ?? created
        note.done = keys["status"]?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "\"'")) == "done"
        note.shipped = keys["shipped"].flatMap { $0.isEmpty ? nil : $0 }
        note.reply = keys["reply"].flatMap { $0.isEmpty ? nil : $0 }
        note.body = lines[(close + 1)...].joined(separator: "\n").trimmingCharacters(in: .newlines)
        note.fileName = fileName
        let known: Set = ["id", "kind", "created", "updated", "status", "shipped", "reply"]
        note.extra = keys.filter { !known.contains($0.key) }
        return note
    }

    func serialized() -> String {
        var header = [
            "id: \(id.uuidString)",
            "kind: \(kind.rawValue)",
            "created: \(Note.iso.string(from: created))",
            "updated: \(Note.iso.string(from: updated))",
            "status: \(done ? "done" : "open")",
        ]
        if let shipped { header.append("shipped: \(shipped)") }
        if let reply { header.append("reply: \(reply.replacingOccurrences(of: "\n", with: " "))") }
        for (k, v) in extra.sorted(by: { $0.key < $1.key }) { header.append("\(k): \(v)") }
        return "---\n" + header.joined(separator: "\n") + "\n---\n" + body + "\n"
    }
}

/// Notes live on the phone (App Group `notes/`) and are mirrored to `<backup folder>/Notes/`
/// in iCloud Drive, where the Mac reads them.
///
/// Sync merges field by field against the last synced copy (`notes/.synced/`):
/// the phone owns the text and kind, the Mac owns reply and shipped, and status goes to
/// whichever side changed it. So a reply written on the Mac and an edit made on the phone
/// in the meantime both survive. Files iCloud hasn't downloaded yet are left alone that
/// round. Notes are only ever deleted from the phone (the Mac marks them done instead), so a
/// file missing from iCloud is never taken to mean "deleted"; phone deletes are remembered
/// for a year so a stale copy can't bring a note back.
@MainActor
@Observable
final class NotesStore {
    private(set) var notes: [Note] = []
    private(set) var lastSync: Date?
    private(set) var syncError: String?
    private(set) var isSyncing = false
    private var syncAgain = false
    private var pendingFolder: URL?

    private let defaults: UserDefaults
    static let tombstoneDays: Double = 365

    /// id → when it was deleted.
    private var tombstones: [String: Date] {
        get {
            let raw = defaults.dictionary(forKey: "notes.deleted.v2") as? [String: Date] ?? [:]
            let cutoff = Date().addingTimeInterval(-86400 * NotesStore.tombstoneDays)
            return raw.filter { $0.value > cutoff }
        }
        set { defaults.set(newValue, forKey: "notes.deleted.v2") }
    }

    var localFolder: URL {
        let url = SharedStorage.root.appendingPathComponent("notes", isDirectory: true)
        try? FileManager.default.createDirectory(at: url.appendingPathComponent(".synced", isDirectory: true), withIntermediateDirectories: true)
        return url
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    var sorted: [Note] { notes.sorted { $0.created > $1.created } }

    func load() {
        let dead = Set(tombstones.keys)
        notes = NotesStore.readAll(in: localFolder).filter { !dead.contains($0.id.uuidString) }
    }

    /// The current stored copy (it may have picked up a Mac reply since a screen loaded it).
    func current(_ id: UUID) -> Note? { notes.first { $0.id == id } }

    /// The copy on disk right now (a sync may have merged a Mac reply into it since `notes` loaded).
    private func onDisk(_ id: UUID) -> Note? {
        guard let mem = current(id),
              let text = try? String(contentsOf: localFolder.appendingPathComponent(mem.fileName), encoding: .utf8),
              let n = Note.parse(text, fileName: mem.fileName), n.id == id else { return current(id) }
        return n
    }

    /// New note, or a text/kind edit applied onto the latest stored copy.
    @discardableResult
    func saveText(id: UUID?, body: String, kind: Note.Kind) -> Bool {
        var n = id.flatMap(onDisk) ?? Note(body: body, kind: kind)
        n.body = body
        n.kind = kind
        return write(n)
    }

    @discardableResult
    func save(_ note: Note) -> Bool { write(note) }

    private func write(_ note: Note) -> Bool {
        var n = note
        n.updated = Date()
        do {
            try n.serialized().write(to: localFolder.appendingPathComponent(n.fileName), atomically: true, encoding: .utf8)
        } catch {
            return false
        }
        if let i = notes.firstIndex(where: { $0.id == n.id }) { notes[i] = n } else { notes.append(n) }
        return true
    }

    func setDone(_ id: UUID, _ done: Bool) {
        guard var n = onDisk(id) else { return }
        n.done = done
        write(n)
    }

    func delete(_ note: Note) {
        var t = tombstones
        t[note.id.uuidString] = Date()
        tombstones = t
        NotesStore.removeFiles(withID: note.id, in: localFolder)
        NotesStore.removeFiles(withID: note.id, in: localFolder.appendingPathComponent(".synced"))
        notes.removeAll { $0.id == note.id }
    }

    /// Two-way sync with `<folder>/Notes`. Safe to call any time; does nothing without a folder.
    /// A call that arrives mid-sync runs once more right after.
    func sync(folder: URL?) async {
        guard let folder else { return }
        if isSyncing { syncAgain = true; pendingFolder = folder; return }
        isSyncing = true
        var target = folder
        repeat {
            syncAgain = false
            let local = localFolder
            let dead = Set(tombstones.keys)
            let outcome = await Task.detached { NotesStore.syncFiles(local: local, folder: target, deleted: dead) }.value
            switch outcome {
            case .success:
                lastSync = Date()
                syncError = nil
            case .failure(let message):
                syncError = message
            }
            // Anything deleted while that ran must not reappear from a file it wrote.
            for id in tombstones.keys { if let u = UUID(uuidString: id) { NotesStore.removeFiles(withID: u, in: local) } }
            load()
            target = pendingFolder ?? target
        } while syncAgain
        isSyncing = false
    }

    enum SyncOutcome: Sendable, Equatable { case success, failure(String) }

    // MARK: File work (nonisolated, testable)

    nonisolated static func readAll(in dir: URL) -> [Note] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "md" && !$0.lastPathComponent.hasPrefix(".") }.compactMap { url in
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            return Note.parse(text, fileName: url.lastPathComponent)
        }
    }

    nonisolated static func removeFiles(withID id: UUID, in dir: URL) {
        for n in readAll(in: dir) where n.id == id {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(n.fileName))
        }
    }

    /// Three-way merge of one note. `base` is the copy both sides agreed on last time.
    nonisolated static func merge(phone p: Note, cloud c: Note, base b: Note?) -> Note {
        guard let b else {
            // Never synced together: the phone's text, the Mac's reply, the newer status.
            var m = p
            m.reply = c.reply ?? p.reply
            m.shipped = c.shipped ?? p.shipped
            m.done = c.updated > p.updated ? c.done : p.done
            for (k, v) in c.extra where p.extra[k] == nil { m.extra[k] = v }
            m.updated = max(p.updated, c.updated)
            return m
        }
        var m = p
        // Text and kind: the phone's, unless only the Mac changed them.
        if p.body == b.body && c.body != b.body { m.body = c.body }
        if p.kind == b.kind && c.kind != b.kind { m.kind = c.kind }
        // Reply and shipped: the Mac's.
        m.reply = c.reply
        m.shipped = c.shipped
        // Status: whichever side changed it (the Mac on a tie, since "done" comes from there).
        if c.done != b.done { m.done = c.done } else { m.done = p.done }
        for (k, v) in c.extra where p.extra[k] == nil { m.extra[k] = v }
        m.updated = max(p.updated, c.updated)
        return m
    }

    nonisolated static func syncFiles(local: URL, folder: URL, deleted: Set<String>) -> SyncOutcome {
        Backup.withAccess(folder) {
            let remote = folder.appendingPathComponent("Notes", isDirectory: true)
            let synced = local.appendingPathComponent(".synced", isDirectory: true)
            let fm = FileManager.default
            do {
                try fm.createDirectory(at: remote, withIntermediateDirectories: true)
                try fm.createDirectory(at: synced, withIntermediateDirectories: true)
            } catch {
                return .failure("Can't reach your iCloud folder right now.")
            }

            // Files iCloud hasn't downloaded yet: ask for them, and leave those notes alone
            // this round (matched by file name, since the id is inside the file).
            var notReady = Set<String>()
            let names = (try? fm.contentsOfDirectory(atPath: remote.path)) ?? []

            // The "last synced" copies belong to one folder; a different folder starts fresh.
            let marker = synced.appendingPathComponent("folder.txt")
            let folderID = remote.standardizedFileURL.path
            if (try? String(contentsOf: marker, encoding: .utf8)) != folderID {
                for f in (try? fm.contentsOfDirectory(at: synced, includingPropertiesForKeys: nil)) ?? [] { try? fm.removeItem(at: f) }
                try? folderID.write(to: marker, atomically: true, encoding: .utf8)
            }
            for name in names where name.hasPrefix(".") && name.hasSuffix(".icloud") {
                let real = String(name.dropFirst().dropLast(".icloud".count))
                notReady.insert(real)
                try? fm.startDownloadingUbiquitousItem(at: remote.appendingPathComponent(real))
            }

            var copies: [UUID: [Note]] = [:]
            for name in names where name.hasSuffix(".md") && !name.hasPrefix(".") {
                guard let text = coordinatedRead(remote.appendingPathComponent(name)),
                      let n = Note.parse(text, fileName: name) else { notReady.insert(name); continue }
                copies[n.id, default: []].append(n)
            }
            // iCloud conflict copies ("… 2.md") of one note: fold into one, keeping any reply.
            var cloud: [UUID: Note] = [:]
            var extraCopies: [UUID: [String]] = [:]
            for (id, list) in copies {
                let byNewest = list.sorted { $0.updated > $1.updated }
                var c = byNewest[0]
                c.reply = byNewest.compactMap(\.reply).first
                c.shipped = byNewest.compactMap(\.shipped).first
                let canonical = Note.fileName(created: c.created, id: id)
                if list.contains(where: { $0.fileName == canonical }) { c.fileName = canonical }
                cloud[id] = c
                extraCopies[id] = list.map(\.fileName).filter { $0 != c.fileName }
            }
            var phone: [UUID: Note] = [:]
            for n in readAll(in: local) {
                if let have = phone[n.id], have.updated >= n.updated { continue }
                phone[n.id] = n
            }
            let base = Dictionary(readAll(in: synced).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

            /// False when skipped (the phone saved meanwhile) or failed.
            func writeLocal(_ n: Note, over expected: Note?) -> Bool {
                let url = local.appendingPathComponent(expected?.fileName ?? n.fileName)
                if let expected, let now = try? String(contentsOf: url, encoding: .utf8),
                   let onDisk = Note.parse(now, fileName: expected.fileName), onDisk.updated != expected.updated { return false }
                return (try? n.serialized().write(to: url, atomically: true, encoding: .utf8)) != nil
            }
            func writeCloud(_ n: Note, name: String) -> Bool {
                (try? coordinatedWrite(Data(n.serialized().utf8), to: remote.appendingPathComponent(name))) != nil
            }
            func writeBase(_ n: Note) {
                try? n.serialized().write(to: synced.appendingPathComponent(n.fileName), atomically: true, encoding: .utf8)
            }
            var allOK = true

            for id in Set(phone.keys).union(cloud.keys) {
                if deleted.contains(id.uuidString) {
                    for n in copies[id] ?? [] { try? fm.removeItem(at: remote.appendingPathComponent(n.fileName)) }
                    continue
                }
                let p = phone[id], c = cloud[id]
                // A note whose cloud file is still downloading is skipped entirely.
                if let p, c == nil, notReady.contains(p.fileName) { continue }
                switch (p, c) {
                case let (p?, c?):
                    let m = merge(phone: p, cloud: c, base: base[id])
                    // The "last synced" copy moves only when BOTH sides now hold the merge,
                    // so a failed or skipped write is simply retried next time.
                    let cloudOK = m.serialized() == c.serialized() && (extraCopies[id] ?? []).isEmpty
                        ? true : writeCloud(m, name: c.fileName)
                    if cloudOK { for name in extraCopies[id] ?? [] { try? fm.removeItem(at: remote.appendingPathComponent(name)) } }
                    let localOK = m.serialized() == p.serialized() ? true : writeLocal(m, over: p)
                    if cloudOK && localOK { writeBase(m) } else { allOK = false }
                case let (p?, nil):
                    // Not in iCloud (new, or its file went missing): upload. Never deleted from here.
                    if writeCloud(p, name: p.fileName) { writeBase(p) } else { allOK = false }
                case let (nil, c?):
                    if writeLocal(c, over: nil) { writeBase(c) } else { allOK = false }
                    if !(extraCopies[id] ?? []).isEmpty, writeCloud(c, name: c.fileName) {
                        for name in extraCopies[id] ?? [] { try? fm.removeItem(at: remote.appendingPathComponent(name)) }
                    }
                case (nil, nil):
                    break
                }
            }
            if !allOK { return .failure("Some notes didn't sync. Trying again next time.") }
            return .success
        }
    }

    nonisolated private static func coordinatedRead(_ url: URL) -> String? {
        var text: String?
        var err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &err) { u in
            text = try? String(contentsOf: u, encoding: .utf8)
        }
        return text
    }

    nonisolated private static func coordinatedWrite(_ data: Data, to url: URL) throws {
        try Backup.coordinatedWrite(data, to: url)
    }
}
