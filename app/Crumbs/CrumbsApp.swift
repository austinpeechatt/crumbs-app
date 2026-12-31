import SwiftUI

@main
struct CrumbsApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(model.store)
                .environment(model.location)
                .environment(model.backup)
                .environment(model.notes)
                .tint(Theme.tomato)
        }
    }
}

enum AppTab: Hashable { case map, journal, add, want, notes }

/// Every sheet goes through one route, so hand-offs (place card → edit) are a single
/// state change: SwiftUI dismisses one and presents the next, no timing guesses.
enum SheetRoute: Identifiable, Equatable {
    case add
    case detail(UUID)
    case edit(Place, isNew: Bool)
    case settings
    case recovery
    case importList
    case surprise
    case whatsNew([WhatsNew.Item], [Note])

    var id: String {
        switch self {
        case .add: "add"
        case .importList: "import"
        case .surprise: "surprise"
        case .whatsNew: "whatsnew"
        case .settings: "settings"
        case .recovery: "recovery"
        case .detail(let id): "detail-\(id)"
        case .edit(let p, _): "edit-\(p.id)"
        }
    }
}

struct Toast: Identifiable {
    let id = UUID()
    var message: String
    var actionTitle: String?
    var action: (() -> Void)?
}

/// App-wide state: the store, location, backup, and what sheet is open.
@MainActor
@Observable
final class AppModel {
    let store: PlaceStore
    let location = LocationManager()
    let backup = Backup()
    let notes: NotesStore
    let isSampleData: Bool

    var tab: AppTab = .map
    var sheet: SheetRoute?
    var toast: Toast?
    /// True while an edit form has unsaved changes: nothing may replace that sheet.
    var editDirty = false

    init() {
        // Screenshot / sample-data switches exist only in Debug builds (never TestFlight).
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        #else
        let args: [String] = []
        #endif
        isSampleData = args.contains("-CrumbsFixtures")
        if isSampleData {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("crumbs-fixtures", isDirectory: true)
            try? FileManager.default.removeItem(at: tmp)
            try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            SharedStorage.rootOverride = tmp
            store = PlaceStore(load: false)
            store.replaceAll(Fixtures.places)
            backup.enabled = false   // sample data must never reach the real backup
            notes = NotesStore(defaults: UserDefaults(suiteName: "crumbs.fixtures") ?? .standard)
            for n in Fixtures.notes { notes.save(n) }
        } else {
            store = PlaceStore()
            let backup = self.backup
            store.onChange = { places in backup.schedule(places) }
            store.sortLegacyBarsOnLaunch()
            notes = NotesStore()
        }

        // A brand-new install (nothing logged yet, before spots shared from the share sheet are
        // pulled in) starts on this build: no "What's new" on day one.
        if !isSampleData, store.places.isEmpty, notes.notes.isEmpty,
           UserDefaults.standard.object(forKey: WhatsNew.lastSeenKey) == nil {
            UserDefaults.standard.set(WhatsNew.currentBuild, forKey: WhatsNew.lastSeenKey)
        }

        if let i = args.firstIndex(of: "-CrumbsTab"), i + 1 < args.count {
            switch args[i + 1] {
            case "journal": tab = .journal
            case "want": tab = .want
            case "notes": tab = .notes
            default: tab = .map
            }
        }
        if let i = args.firstIndex(of: "-CrumbsOpen"), i + 1 < args.count,
           let p = store.places.first(where: { $0.name.localizedCaseInsensitiveContains(args[i + 1]) }) {
            sheet = .detail(p.id)
        }
        if let i = args.firstIndex(of: "-CrumbsEdit"), i + 1 < args.count,
           let p = store.places.first(where: { $0.name.localizedCaseInsensitiveContains(args[i + 1]) }) {
            sheet = .edit(p, isNew: false)
        }
        if args.contains("-CrumbsAdd") { sheet = .add }
        if args.contains("-CrumbsSettings") || args.contains("-CrumbsHistory") { sheet = .settings }
        if args.contains("-CrumbsImport") { sheet = .importList }
        if args.contains("-CrumbsWhatsNew") {
            sheet = .whatsNew(WhatsNew.items(since: nil, upTo: WhatsNew.notes.keys.max() ?? 0), notes.notes.filter { $0.shipped != nil })
        }
        if args.contains("-CrumbsSurprise") { tab = .want; sheet = .surprise }
        if args.contains("-CrumbsToast") { toast = Toast(message: "Logged Gotham Burger Social Club", actionTitle: "Rate it", action: {}) }
    }

    // MARK: Navigation

    var detailID: UUID? {
        if case .detail(let id) = sheet { return id }
        return nil
    }

    /// The only way to change the sheet. Refuses to throw away an edit in progress,
    /// and never interrupts the recovery screen.
    func present(_ route: SheetRoute?) {
        if editDirty, case .edit = sheet { show("Save or cancel your edit first"); return }
        if sheet == .recovery, route != nil { return }
        sheet = route
    }

    func open(_ place: Place) { present(.detail(place.id)) }
    func edit(_ place: Place, isNew: Bool = false) { present(.edit(place, isNew: isNew)) }
    func add() { present(.add); Haptics.tap() }

    /// Want → Been: opens the log with today's date, ready to rate.
    func markBeen(_ place: Place) {
        var p = place
        p.status = .been
        p.visitedAt = Date()
        present(.edit(p, isNew: false))
    }

    func show(_ message: String, action: String? = nil, perform: (() -> Void)? = nil) {
        withAnimation(.spring(duration: 0.35)) {
            toast = Toast(message: message, actionTitle: action, action: perform)
        }
    }

    func deleteWithUndo(_ place: Place) {
        guard store.delete(place.id) else { show("Couldn't remove it right now"); return }
        show("Removed \(place.name)", action: "Undo") { [weak self] in self?.store.undoDelete() }
    }

    // MARK: Lifecycle

    /// Called when the app comes to the front.
    func becameActive() {
        if store.readOnly {
            if sheet == nil { sheet = .recovery }
            return
        }
        let r = store.ingestInbox()
        if r.added.count + r.upgraded.count > 1 {
            show("Added \(r.added.count + r.upgraded.count) spots")
        } else if let p = r.added.first ?? r.upgraded.first {
            if p.status == .been && p.rating == nil {
                show("Logged \(p.name)", action: "Rate it") { [weak self] in
                    guard let self, let cur = self.store.place(id: p.id) else { return }
                    self.edit(cur)
                }
            } else if r.upgraded.first != nil {
                show("Updated \(p.name)")
            } else {
                show(p.status == .been ? "Logged \(p.name)" : "Saved \(p.name)")
            }
        } else if let dup = r.duplicates.first {
            show(dup.status == .been ? "You've already been to \(dup.name)" : "\(dup.name) is already on your list")
        }
        Enricher.enrichDue(in: store)
        let notes = self.notes, folder = backup.folderURL()
        Task {
            await notes.sync(folder: folder)
            // If another sync was already running, this call returned early: wait for it
            // (up to ~10 s) so notes marked shipped on the Mac make it into What's new.
            for _ in 0..<50 where notes.isSyncing { try? await Task.sleep(for: .milliseconds(200)) }
            checkWhatsNew()
        }
    }

    /// After an update: once, the first thing you see (after notes sync, so notes the Mac
    /// marked shipped are in it).
    func checkWhatsNew(defaults: UserDefaults = .standard) {
        guard !isSampleData else { return }
        let current = WhatsNew.currentBuild
        let lastSeen = defaults.object(forKey: WhatsNew.lastSeenKey) as? Int
        let items = WhatsNew.items(since: lastSeen, upTo: current)
        let shipped = WhatsNew.shippedNotes(notes.notes, since: lastSeen, upTo: current)
        switch WhatsNew.decide(current: current, lastSeen: lastSeen,
                               hasData: !store.places.isEmpty || !notes.notes.isEmpty,
                               hasContent: !items.isEmpty || !shipped.isEmpty) {
        case .nothing:
            return
        case .markSeenQuietly:
            defaults.set(current, forKey: WhatsNew.lastSeenKey)
        case .show:
            // Wait for a calm moment: never on top of another sheet or a half-typed edit.
            guard sheet == nil else { return }
            defaults.set(current, forKey: WhatsNew.lastSeenKey)
            sheet = .whatsNew(items, shipped)
        }
    }
}
