import Foundation
import Observation

/// Your log. One JSON file in the App Group container, mirrored to your iCloud Drive folder.
///
/// Safety rules:
/// - If the file can't be read, the store goes READ-ONLY (no saves, no backups) until you
///   restore or confirm, so a bad read can never be written over your data or your backup.
/// - Records are decoded one at a time; a single broken entry is set aside, not the whole log.
@MainActor
@Observable
final class PlaceStore {
    private(set) var places: [Place] = []
    /// Non-nil when places.json couldn't be read (or some records were dropped).
    private(set) var loadProblem: String?
    /// Saving is blocked while the file is unreadable.
    private(set) var readOnly = false
    /// Last delete, for Undo.
    private(set) var recentlyDeleted: Place?

    var onChange: (([Place]) -> Void)?

    init(load: Bool = true) {
        if load { self.load() }
    }

    // MARK: Reads

    var been: [Place] { places.filter { $0.status == .been } }
    var want: [Place] { places.filter { $0.status == .want } }

    func place(id: UUID) -> Place? { places.first { $0.id == id } }

    func existing(matching candidate: Place) -> Place? {
        places.first { $0.id == candidate.id || $0.isSameSpot(name: candidate.name, latitude: candidate.latitude, longitude: candidate.longitude) }
    }

    /// Journal: Been spots, newest visit first, grouped by month.
    var journalSections: [(month: Date, places: [Place])] {
        let cal = Calendar.current
        let sorted = been.sorted { $0.journalDate > $1.journalDate }
        var out: [(Date, [Place])] = []
        for p in sorted {
            let m = cal.date(from: cal.dateComponents([.year, .month], from: p.journalDate))!
            if let last = out.last, last.0 == m {
                out[out.count - 1].1.append(p)
            } else {
                out.append((m, [p]))
            }
        }
        return out.map { (month: $0.0, places: $0.1) }
    }

    // MARK: Writes

    /// Every change goes through here: refused while read-only, rolled back if the save fails,
    /// so the screen never shows an edit that isn't on disk.
    @discardableResult
    private func mutate(_ change: () -> Void) -> Bool {
        guard !readOnly else { return false }
        let before = places
        change()
        if save() { return true }
        places = before
        return false
    }

    @discardableResult
    private func isSamePlaceForMerge(_ a: Place, _ b: Place) -> Bool {
        if let x = a.google?.placeId, let y = b.google?.placeId, !x.isEmpty { return x == y }
        let n = Place.normalize(a.name)
        return n.isEmpty ? a.name == b.name : n == Place.normalize(b.name)
    }

    /// Bulk import: adds the ones not already logged, in one save. Returns how many were added
    /// (nil when the save failed and nothing changed).
    func addMany(_ new: [Place]) -> Int? {
        var added = 0
        let ok = mutate {
            for var p in new where existing(matching: p) == nil {
                p.createdAt = Date()
                p.updatedAt = Date()
                places.append(p)
                added += 1
            }
        }
        return ok ? added : nil
    }

    func upsert(_ place: Place) -> Bool {
        mutate {
            var p = place
            p.updatedAt = Date()
            if let i = places.firstIndex(where: { $0.id == p.id }) {
                places[i] = p
            } else {
                places.append(p)
            }
        }
    }

    /// Applies only the fields the log form owns, on top of the CURRENT stored copy,
    /// so Google info that arrived while the form was open is never wiped.
    @discardableResult
    func applyEdits(from form: Place) -> Bool {
        guard var current = place(id: form.id) else { return upsert(form) }
        current.status = form.status
        current.favorite = form.favorite
        current.rating = form.rating
        current.price = form.price
        current.notes = form.notes
        current.visitedAt = form.visitedAt
        current.category = form.category
        return upsert(current)
    }

    /// Small updates (e.g. Google info) that shouldn't bump the edit time.
    @discardableResult
    func patch(_ id: UUID, _ change: (inout Place) -> Void) -> Bool {
        guard let i = places.firstIndex(where: { $0.id == id }) else { return false }
        return mutate { change(&places[i]) }
    }

    @discardableResult
    func delete(_ id: UUID) -> Bool {
        guard let p = place(id: id) else { return false }
        let ok = mutate { places.removeAll { $0.id == id } }
        if ok { recentlyDeleted = p }
        return ok
    }

    func undoDelete() {
        guard let p = recentlyDeleted, place(id: p.id) == nil else { return }
        if mutate({ places.append(p) }) { recentlyDeleted = nil }
    }

    /// Replace everything (restore from backup). Also clears a read-only state.
    /// Returns false if the new list couldn't be saved to disk.
    @discardableResult
    func replaceAll(_ newPlaces: [Place]) -> Bool {
        var newPlaces = newPlaces
        Self.sortLegacyBars(&newPlaces)
        places = newPlaces
        readOnly = false
        loadProblem = nil
        return save()
    }

    /// Copies what's on this phone right now into `before-restore/` (newest 5 kept), so a
    /// restore can always be undone, even one that picked the wrong backup.
    @discardableResult
    func saveLocalCopy(reason: String, now: Date = Date()) -> URL? {
        guard !places.isEmpty, let data = try? SharedStorage.encoder.encode(places) else { return nil }
        let folder = SharedStorage.root.appendingPathComponent("before-restore", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = Int(now.timeIntervalSince1970 * 1000)
        let file = folder.appendingPathComponent("places-\(stamp)-\(reason).json")
        guard (try? data.write(to: file, options: .atomic)) != nil else { return nil }
        let old = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for f in old.dropFirst(5) { try? FileManager.default.removeItem(at: f) }
        return file
    }

    /// Merge a backup into this phone: same id → keep the newer edit; same spot (same Google
    /// listing, or same name within ~60 m) under a different id → keep the newer edit;
    /// anything new is added. Nothing is removed. A local copy is kept first.
    /// `saved` is false if the result couldn't be written (the phone is left unchanged).
    @discardableResult
    func merge(_ incoming: [Place]) -> (added: Int, updated: Int, saved: Bool) {
        var incoming = incoming
        Self.sortLegacyBars(&incoming)
        saveLocalCopy(reason: "combine")
        let before = places, wasReadOnly = readOnly, problem = loadProblem
        var added = 0, updated = 0
        for item in incoming {
            if let i = places.firstIndex(where: {
                $0.id == item.id
                    || ($0.isSameSpot(name: item.name, latitude: item.latitude, longitude: item.longitude)
                        && isSamePlaceForMerge($0, item))
            }) {
                if item.updatedAt > places[i].updatedAt {
                    let keepID = places[i].id
                    places[i] = item
                    places[i].id = keepID
                    updated += 1
                }
            } else {
                places.append(item)
                added += 1
            }
        }
        readOnly = false
        loadProblem = nil
        guard save() else {
            places = before; readOnly = wasReadOnly; loadProblem = problem
            return (0, 0, false)
        }
        return (added, updated, true)
    }

    /// Keep going with what was readable (the unreadable original is already set aside).
    func acceptLoadedAsIs() {
        readOnly = false
        loadProblem = nil
    }

    struct IngestResult {
        var added: [Place] = []
        var upgraded: [Place] = []
        var duplicates: [Place] = []
    }

    /// Picks up anything saved from the share sheet. Inbox files are deleted only after a
    /// successful save, so a failed save leaves them waiting for next time.
    @discardableResult
    func ingestInbox() -> IngestResult {
        guard !readOnly else { return IngestResult() }
        let pending = Inbox.pending()
        guard !pending.isEmpty else { return IngestResult() }
        var result = IngestResult()
        let before = places
        for (_, item) in pending {
            // Only merge onto a spot that is clearly the same one (same Google place, or the
            // same name nearby); a loose match ("Ruby's" vs "Ruby's Bar & Grill") is added new.
            if let i = places.firstIndex(where: {
                   ($0.id == item.id || $0.isSameSpot(name: item.name, latitude: item.latitude, longitude: item.longitude))
                   && isSamePlaceForMerge($0, item)
               }) {
                let dup = places[i]
                // Already logged. A share can upgrade Want → Been (never downgrade), and
                // anything typed in the share sheet (rating, notes, price, favorite) lands on it.
                var p = places[i]
                if item.status == .been && p.status == .want {
                    p.status = .been
                    p.visitedAt = item.visitedAt ?? p.visitedAt ?? Date()
                }
                if p.status == .been, let r = item.rating { p.rating = r }
                if let price = item.price { p.price = price }
                if item.favorite { p.favorite = true }
                let note = item.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                // "Saw it on TikTok…" only labels a new spot; it's not worth changing a logged one.
                if !note.isEmpty && !p.notes.contains(note) && !ReelInfo.isSourceNote(note) {
                    p.notes = p.notes.isEmpty ? note : p.notes + "\n\n" + note
                }
                if p != places[i] {
                    p.updatedAt = Date()
                    places[i] = p
                    result.upgraded.append(p)
                } else {
                    result.duplicates.append(dup)
                }
                continue
            }
            places.append(item)
            result.added.append(item)
        }
        if result.added.isEmpty && result.upgraded.isEmpty {
            Inbox.remove(pending.map(\.file))
            return result
        }
        if save() {
            Inbox.remove(pending.map(\.file))
        } else {
            places = before
            return IngestResult()
        }
        return result
    }

    /// "Bar" is now Cocktail bar or Dive bar. Spots saved as plain "bar" by older builds load
    /// as cocktail bars. If you had dives saved that way, list their names here and they'll be
    /// moved to Dive bar automatically (on launch, restore and combine). A bar you've already
    /// re-categorized yourself is never touched.
    static let knownDiveBars: [String] = []

    @discardableResult
    static func sortLegacyBars(_ list: inout [Place], dives diveNames: [String] = knownDiveBars) -> Int {
        let dives = Set(diveNames.map(Place.normalize))
        var changed = 0
        for i in list.indices where list[i].legacyBar {
            if dives.contains(Place.normalize(list[i].name)) {
                list[i].category = .diveBar   // also clears legacyBar
                changed += 1
            } else {
                list[i].legacyBar = false     // stays a cocktail bar
            }
        }
        return changed
    }

    /// At launch: sort old bars in places.json and save. Skipped while read-only.
    func sortLegacyBarsOnLaunch() {
        guard !readOnly, places.contains(where: \.legacyBar) else { return }
        var copy = places
        if Self.sortLegacyBars(&copy) > 0 {
            mutate { places = copy }
        } else {
            places = copy   // only markers cleared; nothing to write
        }
    }

    // MARK: Persistence

    func load() {
        let url = SharedStorage.placesFile
        guard FileManager.default.fileExists(atPath: url.path) else { places = []; return }
        do {
            let data = try Data(contentsOf: url)
            let lossy = try SharedStorage.decoder.decode(LossyPlaces.self, from: data)
            places = lossy.places
            if lossy.dropped > 0 {
                setAside(url)
                loadProblem = "\(lossy.dropped) spot\(lossy.dropped == 1 ? "" : "s") couldn't be read and \(lossy.dropped == 1 ? "was" : "were") set aside. Restore from your iCloud backup, or keep going without \(lossy.dropped == 1 ? "it" : "them")."
                readOnly = true
            }
        } catch {
            setAside(url)
            places = []
            loadProblem = "Your saved spots couldn't be read (a copy was kept). Restore from your iCloud backup to get them back."
            readOnly = true
        }
    }

    private func setAside(_ url: URL) {
        let aside = url.deletingLastPathComponent()
            .appendingPathComponent("places-unreadable-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.copyItem(at: url, to: aside)
        // Recovery re-runs on every launch until you choose: keep only the newest few copies.
        let copies = ((try? FileManager.default.contentsOfDirectory(at: url.deletingLastPathComponent(), includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("places-unreadable-") }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for f in copies.dropFirst(3) { try? FileManager.default.removeItem(at: f) }
    }

    @discardableResult
    private func save() -> Bool {
        guard !readOnly else { return false }
        do {
            let data = try SharedStorage.encoder.encode(places)
            try data.write(to: SharedStorage.placesFile, options: .atomic)
        } catch {
            loadProblem = "Couldn't save: \(error.localizedDescription)"
            return false
        }
        onChange?(places)
        return true
    }
}
