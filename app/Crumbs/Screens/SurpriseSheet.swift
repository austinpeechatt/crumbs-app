import SwiftUI
import CoreLocation

/// Picks one or two spots from your Want to go list that are close to you right now.
enum Surprise {
    /// Walkable first (~20 min), then a short ride, then the rest of town.
    static let rings: [CLLocationDistance] = [1_600, 4_000, 10_000]

    struct Pick: Equatable {
        var places: [Place]
        var radius: CLLocationDistance?
    }

    /// Up to `count` random spots in the smallest ring that has any. Spots in `avoid` (the
    /// last shuffle) are skipped when there's anything else to show.
    static func pick(from want: [Place], near here: CLLocation, category: PlaceCategory?,
                     count: Int = 2, avoid: Set<UUID> = [],
                     using rng: inout some RandomNumberGenerator) -> Pick {
        let pool = want.filter { category == nil || $0.category == category }
        for ring in rings {
            let near = pool.filter { here.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) <= ring }
            guard !near.isEmpty else { continue }
            let fresh = near.filter { !avoid.contains($0.id) }
            let source = fresh.isEmpty ? near : fresh
            return Pick(places: Array(source.shuffled(using: &rng).prefix(count)), radius: ring)
        }
        return Pick(places: [], radius: nil)
    }

    /// "8 min walk" up to ~25 minutes, then a plain distance.
    static func travel(_ meters: CLLocationDistance) -> String {
        let minutes = Int((meters / 80).rounded())   // ~80 m a minute, city blocks included
        if minutes <= 25 { return "\(max(1, minutes)) min walk" }
        return DistanceText.format(meters) ?? ""
    }
}

struct SurpriseSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaceStore.self) private var store
    @Environment(LocationManager.self) private var location
    @Environment(\.dismiss) private var dismiss
    @AppStorage("surprise.category") private var categoryRaw = ""
    @State private var pick: Surprise.Pick?
    @State private var rolls = 0

    /// A saved choice you no longer have on the list (or can't see chips for) means Anything.
    private var category: PlaceCategory? {
        guard let c = PlaceCategory(rawValue: categoryRaw), categories.count > 1, categories.contains(c) else { return nil }
        return c
    }

    /// Only the kinds of place you actually have saved.
    private var categories: [PlaceCategory] {
        let have = Set(store.want.map(\.category))
        return PlaceCategory.allCases.filter { have.contains($0) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Can't decide? Crumbs picks from your Want to go list, closest first.")
                        .font(.system(size: 16, design: .serif).italic())
                        .foregroundStyle(.secondary)
                    if categories.count > 1 { chips }
                    if location.location == nil && (location.status == .authorizedWhenInUse || location.status == .authorizedAlways) {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Finding you…").foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 30)
                    } else if location.location == nil {
                        ContentUnavailableView("Location is off",
                                               systemImage: "location.slash",
                                               description: Text("Surprise me needs to know where you are. Turn on location for Crumbs in Settings."))
                    } else if let pick {
                        results(pick)
                    }
                }
                .padding(20)
            }
            .background(Theme.background)
            .safeAreaInset(edge: .bottom) {
                Button { roll() } label: {
                    Label(pick == nil ? "Surprise me" : "Shuffle", systemImage: "dice.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.tomato)
                .disabled(location.location == nil)
                .symbolEffect(.bounce, value: rolls)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
            .navigationTitle("Surprise me")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .onAppear { if location.location != nil { roll() } }
            // Location often arrives a moment after the sheet opens.
            .onChange(of: location.location != nil) { _, has in if has && pick == nil { roll() } }
        }
        .presentationDetents([.large])
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("Anything", symbol: "sparkles", on: category == nil) { categoryRaw = "" }
                ForEach(categories) { c in
                    chip(c.label, symbol: c.symbol, on: category == c) { categoryRaw = c.rawValue }
                }
            }
        }
        .scrollClipDisabled()
    }

    private func chip(_ title: String, symbol: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            Haptics.tap()
            roll()
        } label: {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(on ? Theme.want : Theme.card, in: .capsule)
                .foregroundStyle(on ? Theme.wantIcon : .primary)
                .overlay(Capsule().stroke(Theme.hairline))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder
    private func results(_ pick: Surprise.Pick) -> some View {
        if pick.places.isEmpty {
            ContentUnavailableView(category == nil ? "Nothing saved nearby" : "No \(category!.label.lowercased()) spots saved",
                                   systemImage: "bookmark.slash",
                                   description: Text("Save a few spots to Want to go and try again."))
        } else {
            if let r = pick.radius, r > Surprise.rings[0] {
                Text("Nothing within walking distance, so here's the closest you've got.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(pick.places) { place in
                SurpriseCard(place: place, distance: location.distance(to: place)) {
                    dismiss()
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        model.open(place)
                    }
                }
                .transition(.scale(scale: 0.95).combined(with: .opacity))
            }
        }
    }

    private func roll() {
        guard let here = location.location else { return }
        var rng = SystemRandomNumberGenerator()
        let avoid = Set(pick?.places.map(\.id) ?? [])
        withAnimation(.spring(duration: 0.4)) {
            pick = Surprise.pick(from: store.want, near: here, category: category, avoid: avoid, using: &rng)
        }
        rolls += 1
        Haptics.tap()
    }
}

private struct SurpriseCard: View {
    var place: Place
    var distance: CLLocationDistance?
    var onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle().fill(Theme.want)
                    Image(systemName: place.category.symbol)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Theme.wantIcon)
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(place.name)
                        .font(.system(size: 22, weight: .semibold, design: .serif))
                        .lineLimit(2)
                    HStack(spacing: 6) {
                        if let distance { Text(Surprise.travel(distance)).fontWeight(.semibold) }
                        if distance != nil && !place.address.isEmpty { Text("·") }
                        Text(place.address).lineLimit(1)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        GoogleBadge(info: place.google, compact: true)
                        PriceDotsDisplay(tier: place.price ?? place.google?.priceLevel)
                    }
                }
                Spacer(minLength: 0)
            }
            if !place.notes.isEmpty {
                Text(place.notes)
                    .font(.system(size: 15, design: .serif).italic())
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            HStack(spacing: 10) {
                Link(destination: Directions.appleMaps(place)) {
                    Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Button(action: onOpen) {
                    Label("Details", systemImage: "info.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .font(.subheadline.weight(.semibold))
            .tint(Theme.tomato)
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.hairline))
    }
}
