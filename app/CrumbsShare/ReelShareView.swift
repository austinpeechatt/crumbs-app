import SwiftUI

/// TikTok / Instagram → Share → Crumbs. Reads the post's caption (and tagged location),
/// finds the spots on the map, and saves the ones you keep to Want to go.
@MainActor
@Observable
final class ReelModel {
    enum Phase: Equatable { case reading, matching, ready }
    var phase: Phase = .reading
    var info: ReelInfo?
    var found: [Place] = []
    var picked: Set<UUID> = []
    var query = ""
    var results: [Place] = []
    var searching = false
    private var searchID = 0

    func load(url: URL, sharedText: String?) async {
        let info = await ReelImport.fetch(url, sharedText: sharedText)
            ?? ReelInfo(platform: ReelImport.platform(of: url) ?? .tiktok, url: url)
        self.info = info
        phase = .matching
        let candidates = await ReelImport.allCandidates(from: info)
        found = await ReelImport.match(candidates)
        picked = Set(found.map(\.id))
        phase = .ready
    }

    func search() async {
        let q = query
        searchID += 1
        let id = searchID
        searching = true
        let hits = await ReelImport.search(q)
        guard id == searchID else { return }   // a newer search (or a cleared box) took over
        searching = false
        guard q == query else { return }
        results = hits.filter { hit in !found.contains { $0.isSameSpot(name: hit.name, latitude: hit.latitude, longitude: hit.longitude) } }
    }

    /// The box was cleared or is too short: drop results and any search in flight.
    func clearSearch() {
        searchID += 1
        searching = false
        results = []
    }

    func add(_ place: Place) {
        found.append(place)
        picked.insert(place.id)
        query = ""
        clearSearch()
    }

    /// Places to save, with where you saw them in the notes.
    func toSave() -> [Place] {
        found.filter { picked.contains($0.id) }.map { p in
            var p = p
            p.status = .want
            p.rating = nil
            p.visitedAt = nil
            p.notes = info?.sourceNote ?? ""
            p.createdAt = Date()
            p.updatedAt = Date()
            return p
        }
    }
}

struct ReelShareView: View {
    @Bindable var model: ReelModel
    var onSave: ([Place]) -> Void
    /// Opens the full rating screen for one spot ("I've been here").
    var onRate: (Place) -> Void
    @FocusState private var searchFocused: Bool

    var body: some View {
        switch model.phase {
        case .reading, .matching:
            VStack(spacing: 14) {
                ProgressView()
                Text(model.phase == .reading ? "Reading the post…" : "Finding the spots…")
                    .font(.system(size: 17, design: .serif).italic())
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready:
            list
        }
    }

    private var list: some View {
        List {
            Section {
                header
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 4, trailing: 20))
            }
            if model.found.isEmpty {
                Section {
                    Text("Couldn't spot a place name in this post. Type it below.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    ForEach(model.found) { place in
                        row(place)
                    }
                } header: {
                    Text(model.found.count == 1 ? "Found 1 spot" : "Found \(model.found.count) spots")
                } footer: {
                    if model.found.count == 1, let only = model.found.first {
                        Button("Been here already? Rate it") { onRate(only) }
                            .font(.footnote.weight(.semibold))
                            .padding(.top, 4)
                    }
                }
            }
            Section {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(model.found.isEmpty ? "Type the place name" : "Missing one? Type its name", text: $model.query)
                        .focused($searchFocused)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                        .onSubmit { Task { await model.search() } }
                    if model.searching { ProgressView().controlSize(.small) }
                }
                ForEach(model.results) { place in
                    Button { withAnimation { model.add(place) } } label: {
                        HStack {
                            PlaceLine(place: place)
                            Image(systemName: "plus.circle.fill").foregroundStyle(Theme.tomato).font(.title3)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .task(id: model.query) {
            guard model.query.count >= 3 else { model.clearSearch(); return }
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            await model.search()
        }
        .safeAreaInset(edge: .bottom) {
            let n = model.picked.count
            Button { onSave(model.toSave()) } label: {
                Text(n == 0 ? "Pick a spot to save" : n == 1 ? "Save to Want to go" : "Save \(n) to Want to go")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.tomato)
            .disabled(n == 0)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: model.info?.platform == .instagram ? "camera" : "music.note")
                Text([model.info?.platform.rawValue, model.info?.author.map { "@\($0)" }].compactMap { $0 }.joined(separator: " · "))
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            if let caption = model.info?.caption, !caption.isEmpty {
                Text(caption)
                    .font(.system(size: 15, design: .serif).italic())
                    .lineLimit(3)
            }
        }
    }

    private func row(_ place: Place) -> some View {
        let on = model.picked.contains(place.id)
        return Button {
            if on { model.picked.remove(place.id) } else { model.picked.insert(place.id) }
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(on ? Theme.tomato : Color.secondary)
                PlaceLine(place: place)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct PlaceLine: View {
    var place: Place
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Theme.want)
                Image(systemName: place.category.symbol)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.wantIcon)
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(place.name).font(.system(size: 17, weight: .semibold, design: .serif)).lineLimit(1)
                if !place.address.isEmpty {
                    Text(place.address).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}
