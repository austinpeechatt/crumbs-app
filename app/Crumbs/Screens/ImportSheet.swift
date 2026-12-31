import SwiftUI
import PhotosUI
import MapKit
import Vision
import UniformTypeIdentifiers

/// Bulk import into Want to go: screenshots of a saved list (Google Maps, Apple Maps, a
/// friend's Notes…) are read on the phone, each name is matched in your city (Shared/City.swift), you untick
/// anything wrong, and the rest are added. Google Takeout files work too.
struct ImportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaceStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showFiles = false
    @State private var phase: Phase = .start
    @State private var rows: [Row] = []
    @State private var progress = (done: 0, total: 0)
    @State private var work: Task<Void, Never>?

    enum Phase: Equatable { case start, reading, matching, review, failed(String) }

    struct Row: Identifiable {
        let id = UUID()
        var query: String
        var place: Place?
        var existing: Place?
        var selected: Bool
    }

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .start, .failed:
                    start
                case .reading:
                    working("Reading your screenshots…")
                case .matching:
                    working("Finding \(progress.done) of \(progress.total)…")
                case .review:
                    review
                }
            }
            .background(Theme.background)
            .navigationTitle("Import a list")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { work?.cancel(); dismiss() }
                }
                if phase == .review {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add \(selectedCount)") { add() }
                            .fontWeight(.bold)
                            .disabled(selectedCount == 0)
                    }
                }
            }
            .onChange(of: photoItems) { _, items in
                guard !items.isEmpty else { return }
                work = Task { await importPhotos(items) }
            }
            .fileImporter(isPresented: $showFiles, allowedContentTypes: [.commaSeparatedText, .json, UTType(filenameExtension: "geojson") ?? .json]) { result in
                if case .success(let url) = result { work = Task { await importFile(url) } }
            }
        }
        .interactiveDismissDisabled(phase == .review || phase == .matching)
    }

    private var selectedCount: Int { rows.filter { $0.selected && $0.place != nil }.count }

    // MARK: Screens

    private var start: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Bring your saved spots")
                        .font(.system(size: 28, weight: .bold, design: .serif))
                    Text("Screenshot your saved list in Google Maps or Apple Maps (scroll and take a few), then pick the screenshots here. Everything found goes to Want to go, and you check the list first.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }

                PhotosPicker(selection: $photoItems, maxSelectionCount: 20, matching: .screenshots) {
                    ImportOption(symbol: "photo.stack", title: "Pick screenshots", detail: "Up to 20 at a time")
                }
                .buttonStyle(.plain)

                Button { showFiles = true } label: {
                    ImportOption(symbol: "doc.text", title: "Google Takeout file",
                                 detail: "A saved list .csv, or Saved Places.json")
                }
                .buttonStyle(.plain)

                if case .failed(let message) = phase {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(Theme.tomato)
                }

                ImportHelp()

                Text("Screenshots are read on this phone and never uploaded. Only the place names are looked up in Apple Maps.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(20)
        }
    }

    private func working(_ text: String) -> some View {
        VStack(spacing: 14) {
            ProgressView()
            Text(text).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var review: some View {
        List {
            Section {
                ForEach($rows) { $row in
                    ImportRowView(row: $row)
                }
            } header: {
                Text("\(rows.filter { $0.place != nil }.count) found · \(rows.filter { $0.place == nil }.count) not found")
            } footer: {
                Text("Untick anything that isn't right. Spots already on your list are skipped.")
            }
        }
        .scrollContentBackground(.hidden)
    }

    // MARK: Work

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        phase = .reading
        var lines: [String] = []
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            lines += await OCR.lines(in: data)
        }
        photoItems = []
        let names = ImportParser.candidates(fromOCR: lines)
        guard !names.isEmpty else {
            phase = .failed("Couldn't read any place names from those screenshots.")
            return
        }
        await match(names.map { ImportCandidate(name: $0) })
    }

    private func importFile(_ url: URL) async {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 10_000_000 {
            phase = .failed("That file is too big to be a saved list. In your Takeout download, pick Saved Places.json or a file from the Saved folder.")
            return
        }
        let ext = url.pathExtension.lowercased()
        let parsed: [ImportCandidate]? = await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return ext == "csv"
                ? ImportParser.takeoutCSV(String(decoding: data, as: UTF8.self))
                : ImportParser.takeoutGeoJSON(data)
        }.value
        guard let found = parsed else { phase = .failed("Couldn't open that file."); return }
        guard !found.isEmpty else { phase = .failed("No places in that file."); return }
        await match(found)
    }

    private func match(_ candidates: [ImportCandidate]) async {
        let list = Array(candidates.prefix(150))
        phase = .matching
        progress = (0, list.count)
        var out: [Row] = []
        for c in list {
            if Task.isCancelled { return }
            let place = await ImportMatcher.find(c)
            let existing = place.flatMap { store.existing(matching: $0) }
            out.append(Row(query: c.name, place: place, existing: existing, selected: place != nil && existing == nil))
            progress.done += 1
            // Apple's search throttles bursts; a short pause keeps long lists going.
            try? await Task.sleep(for: .milliseconds(250))
        }
        // Same place found from two lines (e.g. two screenshots overlapping): keep one.
        var seen = Set<String>()
        rows = out.filter { row in
            guard let p = row.place else { return true }
            return seen.insert("\(Place.normalize(p.name))-\(Int(p.latitude * 2000))-\(Int(p.longitude * 2000))").inserted
        }
        phase = .review
    }

    private func add() {
        let picked = rows.filter { $0.selected }.compactMap(\.place)
        guard let added = store.addMany(picked) else {
            phase = .failed("Couldn't save right now. Nothing was added.")
            return
        }
        Haptics.success()
        model.show(added == 1 ? "Added 1 spot to Want to go" : "Added \(added) spots to Want to go")
        dismiss()
    }
}

private struct ImportOption: View {
    var symbol: String
    var title: String
    var detail: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.tomato)
                .frame(width: 48, height: 48)
                .background(Circle().fill(Theme.tomato.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
        .contentShape(Rectangle())
    }
}

private struct ImportRowView: View {
    @Binding var row: ImportSheet.Row

    var body: some View {
        Button {
            if row.place != nil && row.existing == nil { row.selected.toggle(); Haptics.tap() }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(row.selected ? Theme.tomato : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.place?.name ?? row.query)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(row.place == nil ? .secondary : .primary)
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if let p = row.place {
                    Image(systemName: p.category.symbol).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(row.place == nil || row.existing != nil)
    }

    private var icon: String {
        if row.place == nil { return "questionmark.circle" }
        if row.existing != nil { return "checkmark.seal" }
        return row.selected ? "checkmark.circle.fill" : "circle"
    }

    private var detail: String {
        guard let p = row.place else { return "Couldn't find this in \(City.shortName)" }
        if let e = row.existing { return e.status == .been ? "Already been" : "Already on your list" }
        return p.address
    }
}

// MARK: - Matching and OCR

enum ImportMatcher {
    /// Best in-city match for a name (near its coordinate when known). Nil when nothing fits.
    @MainActor
    static func find(_ c: ImportCandidate) async -> Place? {
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = [c.name, c.address].compactMap { $0 }.joined(separator: " ")
        req.resultTypes = .pointOfInterest
        if let coord = c.coordinate {
            req.region = MKCoordinateRegion(center: coord, latitudinalMeters: 1500, longitudinalMeters: 1500)
        } else {
            req.region = City.region
        }
        let items = (try? await MKLocalSearch(request: req).start())?.mapItems ?? []
        if let coord = c.coordinate {
            let here = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
            let near = items
                .filter { ImportParser.namesMatch(c.name, $0.name ?? "") }
                .map { ($0, $0.location.distance(from: here)) }
                .filter { $0.1 < 400 }
                .min { $0.1 < $1.1 }
            if let near { return PlaceLookup.place(from: near.0) }
            // Takeout gave us a real spot even if Apple doesn't know it (in-city only: the map
            // can't show anything outside the five boroughs).
            guard City.contains(coord) else { return nil }
            return Place(name: c.name, address: c.address ?? "", latitude: coord.latitude, longitude: coord.longitude,
                         category: .place, status: .want)
        }
        let inCity = items.filter { City.contains($0.location.coordinate) }
        guard let best = inCity.first(where: { ImportParser.namesMatch(c.name, $0.name ?? "") }) else { return nil }
        return PlaceLookup.place(from: best)
    }

    static func isNYC(_ l: CLLocationCoordinate2D) -> Bool {
        City.contains(l)
    }
}

enum OCR {
    /// Text lines in an image, top to bottom.
    static func lines(in data: Data) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            guard let image = UIImage(data: data)?.cgImage else { return [] }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false   // place names aren't dictionary words
            let handler = VNImageRequestHandler(cgImage: image)
            try? handler.perform([request])
            let obs = (request.results ?? []).sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }
            return obs.compactMap { $0.topCandidates(1).first?.string }
        }.value
    }
}
