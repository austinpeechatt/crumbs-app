import SwiftUI
import MapKit

/// Only the spots on your list, nearest first. Flip to a map of just those.
struct WantScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaceStore.self) private var store
    @Environment(LocationManager.self) private var location
    @AppStorage("style.names") private var nameStyle: NameStyle = .serif
    @State private var filter = PlaceFilter(status: .want)
    @State private var asMap = false
    @State private var position: MapCameraPosition = .automatic
    @State private var selection: UUID?

    private var items: [Place] {
        let list = filter.apply(store.want)
        guard let here = location.location else { return list.sorted { $0.createdAt > $1.createdAt } }
        return list.sorted {
            here.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude))
                < here.distance(from: CLLocation(latitude: $1.latitude, longitude: $1.longitude))
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if asMap && !store.want.isEmpty {
                    wantMap
                } else {
                    wantList
                }
            }
            .background(Theme.background)
            .navigationTitle(asMap ? "Want to go" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    FilterMenu(filter: $filter)
                }
                if asMap && !store.want.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { model.present(.surprise) } label: { Image(systemName: "dice") }
                            .accessibilityLabel("Surprise me")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { withAnimation { asMap.toggle() } } label: {
                        Image(systemName: asMap ? "list.bullet" : "map")
                    }
                    .accessibilityLabel(asMap ? "Show list" : "Show map")
                }
            }
        }
    }

    private var wantList: some View {
        List {
            MapHero(title: "Want to go",
                    subtitle: store.want.isEmpty ? "Your list" : "\(store.want.count) spot\(store.want.count == 1 ? "" : "s") on your list",
                    places: store.want)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            if !store.want.isEmpty {
                Button { model.present(.surprise) } label: {
                    Label("Surprise me", systemImage: "dice.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Theme.card, in: .capsule)
                        .overlay(Capsule().stroke(Theme.hairline))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.tomato)
                .frame(maxWidth: .infinity, alignment: .leading)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 6, trailing: 20))
            }
            if store.want.isEmpty {
                VStack(spacing: 10) {
                    Text("When someone says \u{201C}you have to try this place,\u{201D} save it here.")
                        .font(.system(size: 17, design: .serif).italic())
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Save a spot") { model.add() }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else if location.location == nil {
                Text("Turn on location to sort by what's closest.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            if items.isEmpty && !store.want.isEmpty {
                Text("Nothing matches these filters").foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            ForEach(items) { place in
                Button { model.open(place) } label: {
                    WantRow(place: place, distance: DistanceText.format(location.distance(to: place)), nameStyle: nameStyle)
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .leading) {
                    Button { model.markBeen(place) } label: { Label("Been", systemImage: "checkmark") }
                        .tint(Theme.tomato)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) { model.deleteWithUndo(place) } label: { Label("Remove", systemImage: "trash") }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private var wantMap: some View {
        Map(position: $position, selection: $selection) {
            UserAnnotation()
            ForEach(items) { place in
                Annotation(place.name, coordinate: place.coordinate, anchor: .bottom) {
                    PinView(place: place, selected: selection == place.id)
                }
                .tag(place.id)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControls { MapUserLocationButton() }
        .onChange(of: selection) { _, id in
            if let id, let p = store.place(id: id) { model.open(p) }
        }
        .onChange(of: model.detailID) { _, d in if d == nil { selection = nil } }
    }
}

struct WantRow: View {
    var place: Place
    var distance: String?
    var nameStyle: NameStyle

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(Theme.want)
                Image(systemName: place.category.symbol)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.wantIcon)
            }
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(place.name).font(.placeName(18, nameStyle)).lineLimit(1)
                    if place.favorite {
                        Image(systemName: "heart.fill").font(.system(size: 11)).foregroundStyle(Theme.tomato)
                    }
                }
                HStack(spacing: 6) {
                    if let distance { Text(distance).fontWeight(.semibold) }
                    if distance != nil && !place.address.isEmpty { Text("·") }
                    Text(place.address).lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if place.google?.rating != nil || place.price ?? place.google?.priceLevel != nil || !place.notes.isEmpty {
                    HStack(spacing: 8) {
                        GoogleBadge(info: place.google, compact: true)
                        PriceDotsDisplay(tier: place.price ?? place.google?.priceLevel)
                        if !place.notes.isEmpty {
                            Text(place.notes).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
