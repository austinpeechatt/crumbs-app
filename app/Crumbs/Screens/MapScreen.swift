import SwiftUI
import MapKit

/// What's showing on the map / list.
struct PlaceFilter: Equatable {
    enum StatusFilter: String, CaseIterable { case all, been, want }
    var status: StatusFilter = .all
    var prices: Set<PriceTier> = []
    var categories: Set<PlaceCategory> = []
    var favoritesOnly = false

    var isNarrowed: Bool { !prices.isEmpty || !categories.isEmpty || favoritesOnly }

    func apply(_ places: [Place]) -> [Place] {
        places.filter { p in
            switch status {
            case .all: break
            case .been: if p.status != .been { return false }
            case .want: if p.status != .want { return false }
            }
            if !prices.isEmpty {
                // Your price first; Google's if you never set one.
                guard let tier = p.price ?? p.google?.priceLevel, prices.contains(tier) else { return false }
            }
            if !categories.isEmpty && !categories.contains(p.category) { return false }
            if favoritesOnly && !p.favorite { return false }
            return true
        }
    }
}

struct MapScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaceStore.self) private var store
    @State private var position: MapCameraPosition = .userLocation(fallback: .region(City.startRegion))
    @State private var filter = PlaceFilter()
    @Environment(\.colorScheme) private var scheme
    @Environment(LocationManager.self) private var location
    @Environment(Backup.self) private var backup
    @State private var centeredOnUser = false
    @State private var selection: UUID?
    @AppStorage("map.subway") private var showSubway = true
    @AppStorage("map.names") private var showNames = true
    /// The light "paper" map even when the phone is in dark mode (default on).
    @AppStorage("map.alwaysLight") private var alwaysLight = true
    @Namespace private var mapScope

    /// Nil = backups are fine. Otherwise the one line the map shows (tap → Settings).
    private var backupProblem: String? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-CrumbsBackupWarning") { return "Not backed up. Tap to pick an iCloud folder." }
        #endif
        guard backup.enabled, !store.places.isEmpty else { return nil }
        if !backup.isOn { return "Not backed up. Tap to pick an iCloud folder." }
        if backup.lastError != nil { return "Backup isn't working. Tap to fix." }
        if backup.heldShrink != nil { return "Backup paused. Tap to check." }
        return nil
    }

    private var mapScheme: ColorScheme { alwaysLight ? .light : scheme }

    var body: some View {
        let visible = filter.apply(store.places)
        ZStack(alignment: .top) {
            Map(position: $position,
                bounds: MapCameraBounds(centerCoordinateBounds: City.region, minimumDistance: 250, maximumDistance: 90_000),
                selection: $selection, scope: mapScope) {
                if showSubway && City.hasTransitLines && Subway.isAvailable {
                    ForEach(Subway.data.lines) { line in
                        MapPolyline(coordinates: line.coordinates)
                            .stroke(SubwayStyle.color(line.color, dark: mapScheme == .dark),
                                    style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    }
                }
                UserAnnotation()
                ForEach(visible) { place in
                    Annotation(place.name, coordinate: place.coordinate, anchor: .bottom) {
                        PinView(place: place, selected: selection == place.id)
                    }
                    .annotationTitles(showNames ? .automatic : .hidden)
                    .tag(place.id)
                }
            }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted,
                                pointsOfInterest: (showSubway && City.hasTransitLines && Subway.isAvailable) ? .including([.publicTransport]) : .excludingAll,
                                showsTraffic: false))
            .mapControls {}
            .environment(\.colorScheme, mapScheme)
            .onChange(of: selection) { _, id in
                guard let id, let place = store.place(id: id) else { return }
                // Center the pin in the half of the map the sheet leaves visible.
                withAnimation(.easeInOut(duration: 0.45)) {
                    position = .region(MKCoordinateRegion(
                        center: .init(latitude: place.latitude - 0.0035, longitude: place.longitude),
                        span: .init(latitudeDelta: 0.014, longitudeDelta: 0.012)))
                }
                model.open(place)
            }
            .onChange(of: model.detailID) { _, id in
                if id == nil { selection = nil }
            }
            .onChange(of: location.location == nil, initial: true) { _, missing in
                // First fix of the session: jump to you (if you're in the city), once.
                guard !missing, !centeredOnUser, let here = location.location else { return }
                centeredOnUser = true
                                guard City.contains(here.coordinate) else { return }
                withAnimation(.easeInOut(duration: 0.6)) {
                    position = .region(MKCoordinateRegion(center: here.coordinate,
                                                          span: .init(latitudeDelta: 0.03, longitudeDelta: 0.025)))
                }
            }

            VStack(spacing: 8) {
                MapFilterBar(filter: $filter, total: store.places.count, showing: visible.count) {
                    model.present(.settings)
                }
                if let problem = backupProblem {
                    BackupWarning(message: problem) { model.present(.settings) }
                }
                if store.places.isEmpty {
                    EmptyMapCard { model.add() }
                        .padding(.top, 40)
                } else if visible.isEmpty {
                    Text("Nothing matches these filters")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .glassEffect(.regular, in: .capsule)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 4)
        }
        // Bottom-right: compass, All / Been / Want, then the location arrow (build 6).
        .overlay(alignment: .bottomTrailing) {
            VStack(alignment: .trailing, spacing: 10) {
                MapCompass(scope: mapScope)
                StatusChips(filter: $filter)
                MapUserLocationButton(scope: mapScope)
                    .buttonBorderShape(.circle)
            }
            .padding(.trailing, 14)
            .padding(.bottom, 18)
        }
        .mapScope(mapScope)
    }
}

/// Top of the map: Settings on the left, Filters on the right (build 6).
struct MapFilterBar: View {
    @Binding var filter: PlaceFilter
    var total: Int
    var showing: Int
    var onSettings: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onSettings) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .foregroundStyle(.primary)
            }
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Settings")

            Spacer(minLength: 0)

            FilterMenu(filter: $filter)
        }
    }
}

/// All / Been / Want, stacked top to bottom on the right edge, above the location arrow (build 8).
struct StatusChips: View {
    @Binding var filter: PlaceFilter

    var body: some View {
        VStack(spacing: 2) {
            chip("All", nil, .all, Theme.midnightRaised)
            chip("Been", "checkmark", .been, Theme.tomato)
            chip("Want", "bookmark.fill", .want, Theme.midnightRaised)
        }
        .padding(3)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private func chip(_ label: String, _ symbol: String?, _ value: PlaceFilter.StatusFilter, _ tint: Color) -> some View {
        let on = filter.status == value
        return Button { filter.status = value } label: {
            VStack(spacing: 2) {
                if let symbol { Image(systemName: symbol).font(.system(size: 13, weight: .bold)) }
                Text(label).font(.caption.weight(.semibold))
            }
            .frame(width: 50, height: 44)
            .foregroundStyle(on ? .white : .primary)
            .background(RoundedRectangle(cornerRadius: 21, style: .continuous).fill(on ? tint : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Shown on the map while your list isn't safely in iCloud: no folder, failing, or paused.
struct BackupWarning: View {
    var message: String
    var onFix: () -> Void

    var body: some View {
        Button(action: onFix) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.icloud.fill").foregroundStyle(Theme.tomato)
                Text(message)
                    .font(.footnote.weight(.semibold)).foregroundStyle(.primary)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityHint("Opens Settings")
    }
}

/// Price / category / favorites, in one menu so the bar stays bare.
struct FilterMenu: View {
    @Binding var filter: PlaceFilter

    var body: some View {
        Menu {
            Section("Price") {
                ForEach(PriceTier.allCases) { tier in
                    Toggle(isOn: binding(tier)) { Text("\(tier.dollars)  \(tier.label)") }
                }
            }
            Section("Category") {
                ForEach(PlaceCategory.allCases) { cat in
                    Toggle(isOn: binding(cat)) { Label(cat.label, systemImage: cat.symbol) }
                }
            }
            Toggle(isOn: $filter.favoritesOnly) { Label("Favorites only", systemImage: "heart.fill") }
            if filter.isNarrowed {
                Button("Clear filters", role: .destructive) {
                    filter.prices = []; filter.categories = []; filter.favoritesOnly = false
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 15, weight: .bold))
                if filter.isNarrowed {
                    Text(summary).font(.subheadline.weight(.semibold)).lineLimit(1)
                }
            }
            .foregroundStyle(filter.isNarrowed ? Theme.tomato : .primary)
            .padding(.horizontal, filter.isNarrowed ? 12 : 0)
            .frame(minWidth: 40, minHeight: 40)
        }
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityLabel("Filters")
    }

    private var summary: String {
        var parts: [String] = []
        if !filter.prices.isEmpty { parts.append(filter.prices.sorted { $0.rawValue < $1.rawValue }.map(\.dollars).joined(separator: " ")) }
        if filter.categories.count == 1, let c = filter.categories.first { parts.append(c.label) }
        else if filter.categories.count > 1 { parts.append("\(filter.categories.count) types") }
        if filter.favoritesOnly { parts.append("♥") }
        return parts.joined(separator: " · ")
    }

    private func binding(_ tier: PriceTier) -> Binding<Bool> {
        Binding(get: { filter.prices.contains(tier) },
                set: { if $0 { filter.prices.insert(tier) } else { filter.prices.remove(tier) } })
    }

    private func binding(_ cat: PlaceCategory) -> Binding<Bool> {
        Binding(get: { filter.categories.contains(cat) },
                set: { if $0 { filter.categories.insert(cat) } else { filter.categories.remove(cat) } })
    }
}

struct EmptyMapCard: View {
    var onAdd: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image("Wordmark-Pin")
                .resizable().scaledToFit().frame(width: 44, height: 44)
            Text("Your map is empty")
                .font(.system(.title3, design: .serif).weight(.bold))
            Text("Every spot you try or want to try\nleaves a crumb here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(action: onAdd) {
                Label("Drop your first crumb", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
        }
        .padding(22)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }
}

/// Subway lines drawn as solid, softened colors (blended toward the map) so pins stay the hero.
/// Solid (not transparent) so overlapping route variants don't stack into darker bands.
enum SubwayStyle {
    static func color(_ c: UIColor, dark: Bool) -> Color {
        let base = dark ? Color(hex: "#2B2F36") : Color(hex: "#F4F2ED")
        return Color.blend(Color(uiColor: c), base, t: dark ? 0.35 : 0.42)
    }
}
