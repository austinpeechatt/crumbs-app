import UIKit
import SwiftUI
import UniformTypeIdentifiers

/// Google Maps / TikTok / Instagram → Share → Crumbs. Finds the place and shows the same log screen as the app:
/// pick Been or Want, rate it, write a note, Save.
final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        model.finish = { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }
        model.cancel = { [weak self] in
            self?.extensionContext?.cancelRequest(withError: NSError(domain: "Crumbs", code: 0))
        }
        let host = UIHostingController(rootView: ShareView(model: model).tint(Color(uiColor: UIColor(hex: "#E8503A"))))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        Task { await load() }
    }

    private func load() async {
        var text: String?
        var url: URL?
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        for item in items {
            if text == nil, let t = item.attributedContentText?.string, !t.isEmpty { text = t }
            for provider in item.attachments ?? [] {
                if url == nil, provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                   let t = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String {
                    text = [text, t].compactMap { $0 }.joined(separator: "\n")
                }
            }
        }
        if let reel = ReelImport.reelURL(text: text, url: url) {
            await model.resolveReel(url: reel, sharedText: text)
        } else {
            await model.resolve(text: text, url: url)
        }
    }
}

@MainActor
@Observable
final class ShareModel {
    enum Phase { case loading, found(Place), notFound, reel, saved(PlaceStatus), savedMany(Int) }
    var phase: Phase = .loading
    let reel = ReelModel()
    var saveFailed = false
    var finish: () -> Void = {}
    var cancel: () -> Void = {}

    func resolve(text: String?, url: URL?) async {
        if let place = await PlaceLookup.resolveShared(text: text, url: url) {
            phase = .found(place)
        } else {
            phase = .notFound
        }
    }

    func resolveReel(url: URL, sharedText: String?) async {
        phase = .reel
        await reel.load(url: url, sharedText: sharedText)
    }

    /// Reel → Want to go: one inbox file per spot. All or nothing on screen: if any write
    /// fails, the ones already written are removed and the list stays up.
    func saveMany(_ places: [Place]) {
        var written: [URL] = []
        do {
            for p in places {
                try Inbox.write(p)
                written.append(SharedStorage.inboxFolder.appendingPathComponent("\(p.id.uuidString).json"))
            }
            phase = .savedMany(places.count)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Task {
                try? await Task.sleep(for: .milliseconds(900))
                finish()
            }
        } catch {
            Inbox.remove(written)
            saveFailed = true
        }
    }

    /// "Been here already?" from a reel: the full log screen, keeping where you saw it.
    func rate(_ place: Place) {
        var p = place
        p.notes = reel.info?.sourceNote ?? ""
        phase = .found(p)
    }

    func save(_ place: Place) {
        var p = place
        if p.status == .want { p.visitedAt = nil; p.rating = nil }
        else if p.visitedAt == nil { p.visitedAt = Date() }
        p.notes = p.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        p.createdAt = Date()
        p.updatedAt = Date()
        do {
            try Inbox.write(p)
            phase = .saved(p.status)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Task {
                try? await Task.sleep(for: .milliseconds(800))
                finish()
            }
        } catch {
            saveFailed = true   // keep the form (and what was typed) on screen
        }
    }
}

struct ShareView: View {
    @Bindable var model: ShareModel

    var body: some View {
        NavigationStack {
            Group {
                switch model.phase {
                case .loading:
                    ProgressView("Finding the spot…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .found(let place):
                    ShareLogView(place: place) { model.save($0) }
                case .notFound:
                    ContentUnavailableView("Couldn't find a place",
                                           systemImage: "mappin.slash",
                                           description: Text("Open Crumbs and search it with the + button instead."))
                case .reel:
                    ReelShareView(model: model.reel, onSave: { model.saveMany($0) }, onRate: { model.rate($0) })
                case .savedMany(let n):
                    VStack(spacing: 14) {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 54))
                            .foregroundStyle(Theme.tomato)
                            .symbolEffect(.bounce, value: true)
                        Text(n == 1 ? "Saved to Want to go" : "Saved \(n) spots to Want to go")
                            .font(.system(size: 22, weight: .semibold, design: .serif))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .saved(let status):
                    VStack(spacing: 14) {
                        Image(systemName: status == .been ? "checkmark.circle.fill" : "bookmark.fill")
                            .font(.system(size: 54))
                            .foregroundStyle(Theme.tomato)
                            .symbolEffect(.bounce, value: true)
                        Text(status == .been ? "Logged" : "Saved to Want to go")
                            .font(.system(size: 22, weight: .semibold, design: .serif))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Theme.background)
            .navigationTitle("Crumbs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isSaved {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { model.cancel() } }
                }
            }
            .alert("Couldn't save", isPresented: $model.saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Crumbs couldn't store this right now. Try again, or open Crumbs and add it with +.")
            }
        }
    }

    private var isSaved: Bool {
        switch model.phase {
        case .saved, .savedMany: return true
        default: return false
        }
    }
}

/// The full log screen inside the share sheet.
struct ShareLogView: View {
    @State private var place: Place
    @State private var chosen = false
    @FocusState private var notesFocused: Bool
    var onSave: (Place) -> Void

    init(place: Place, onSave: @escaping (Place) -> Void) {
        _place = State(initialValue: place)
        self.onSave = onSave
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                PlaceHeader(place: $place)
                LogFields(place: $place, notesFocus: $notesFocused, statusChosen: chosen) {
                    withAnimation(.spring(duration: 0.35)) { chosen = true }
                }
                .padding(.horizontal, 16)
                if !chosen {
                    Text("Tap Been or Want to go to save it.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { onSave(place) }
                    .fontWeight(.bold)
                    .disabled(!chosen)
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { notesFocused = false }
            }
        }
    }
}
