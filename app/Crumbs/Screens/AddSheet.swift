import SwiftUI
import MapKit

/// The (+) flow: search a place → pick the right location → log it.
struct AddSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaceStore.self) private var store
    @Environment(LocationManager.self) private var location
    @Environment(\.dismiss) private var dismiss
    @State private var completer = SearchCompleter()
    @State private var draft: Place?
    @State private var draftIsNew = true
    @State private var resolving: String?
    @State private var failed: String?
    @FocusState private var focused: Bool
    @State private var nearby: [Nearby.Spot] = []
    @State private var lookedNearby = false

    var body: some View {
        NavigationStack {
            List {
                if completer.query.isEmpty {
                    if !nearby.isEmpty {
                        Section {
                            ForEach(nearby) { spot in
                                Button {
                                    open(PlaceLookup.place(from: spot.item, status: .been))
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: spot.category.symbol)
                                            .font(.footnote.weight(.semibold))
                                            .foregroundStyle(.white)
                                            .frame(width: 30, height: 30)
                                            .background(Circle().fill(Theme.tomato))
                                            .accessibilityHidden(true)
                                        Text(spot.name).font(.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                                        Spacer()
                                        if let have = store.existing(matching: PlaceLookup.place(from: spot.item)) {
                                            Image(systemName: have.status == .been ? "checkmark.circle.fill" : "bookmark.fill")
                                                .foregroundStyle(Theme.pinColor(have))
                                                .accessibilityLabel(have.status == .been ? "Already been" : "On your list")
                                        }
                                        Text(Nearby.label(spot.distance))
                                            .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        } header: {
                            Text("You might be at")
                        }
                    }
                    Section {
                        HStack {
                            PasteButton(payloadType: String.self) { strings in
                                guard let text = strings.first else { return }
                                Task { await resolvePasted(text) }
                            }
                            .buttonBorderShape(.capsule)
                            .tint(Theme.midnightRaised)
                            .disabled(resolving == "paste")
                            if resolving == "paste" {
                                ProgressView().padding(.leading, 8)
                                Text("Finding the spot…").font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    } footer: {
                        Text("Search a name, or paste a Google Maps or Apple Maps link a friend sent you.")
                    }
                    Section {
                        Button {
                            model.present(.importList)
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Import a list").foregroundStyle(.primary)
                                    Text("From screenshots of your saved places, or a Google Takeout file")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "square.stack.3d.down.right").foregroundStyle(Theme.tomato)
                            }
                        }
                    }
                } else {
                    ForEach(completer.results, id: \.self) { result in
                        Button {
                            Task { await pick(result) }
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(result.title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                                    if !result.subtitle.isEmpty {
                                        Text(result.subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                }
                                Spacer()
                                if resolving == result.title + result.subtitle {
                                    ProgressView()
                                } else if let have = alreadyLogged(result) {
                                    Image(systemName: have.status == .been ? "checkmark.circle.fill" : "bookmark.fill")
                                        .foregroundStyle(Theme.pinColor(have))
                                        .accessibilityLabel(have.status == .been ? "Already been" : "Already on your list")
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if completer.results.isEmpty && !completer.isSearching {
                        ContentUnavailableView.search(text: completer.query)
                    }
                }
                if let failed {
                    Text(failed).font(.footnote).foregroundStyle(.red)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Add a spot")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $completer.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Gotham Burger, Le Dive, …")
            .searchFocused($focused)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .navigationDestination(item: $draft) { place in
                LogForm(draft: place, isNew: draftIsNew) { dismiss() }
            }
            .onAppear {
                completer.bias(to: location.location)
                focused = true
            }
            // Each new location fix while Add is open is checked; the first fresh, precise one
            // looks up what's right around you (once). Old or fuzzy fixes just wait for the next.
            .task(id: location.location?.timestamp) {
                guard !lookedNearby, let here = location.location, Nearby.usable(here) else { return }
                lookedNearby = true
                let found = await Nearby.find(around: here)
                if Task.isCancelled { lookedNearby = false; return }
                nearby = found
            }
        }
    }

    private func alreadyLogged(_ r: MKLocalSearchCompletion) -> Place? {
        let title = Place.normalize(r.title)
        guard !title.isEmpty else { return nil }
        return store.places.first { p in
            let addr = p.address.lowercased().prefix(8)
            return !addr.isEmpty && Place.normalize(p.name) == title && r.subtitle.lowercased().contains(addr)
        }
    }

    private func pick(_ result: MKLocalSearchCompletion) async {
        failed = nil
        resolving = result.title + result.subtitle
        defer { resolving = nil }
        guard let item = await completer.mapItem(for: result) else {
            failed = "Couldn't load that place. Check your connection and try again."
            return
        }
        open(PlaceLookup.place(from: item))
    }

    private func resolvePasted(_ text: String) async {
        failed = nil
        resolving = "paste"
        defer { resolving = nil }
        let split = ShareLinkParser.split(text)
        guard let place = await PlaceLookup.resolveShared(text: text, url: split.url) else {
            failed = "Couldn't find a place in what you pasted."
            return
        }
        open(place)
    }

    private func open(_ candidate: Place) {
        if let existing = store.existing(matching: candidate) {
            draftIsNew = false
            draft = existing
        } else {
            draftIsNew = true
            draft = candidate
        }
    }
}

extension MKLocalSearchCompletion: @retroactive Identifiable {
    public var id: String { title + "|" + subtitle }
}
