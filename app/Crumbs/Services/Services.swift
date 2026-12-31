import Foundation
import MapKit
import CoreLocation
import Observation
import UIKit

// MARK: - Location (only while the app is open)

@MainActor
@Observable
final class LocationManager: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private(set) var location: CLLocation?
    private(set) var status: CLAuthorizationStatus

    override init() {
        status = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 50   // don't re-sort lists (or burn battery) on every tiny move
    }

    func start() {
        if status == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.startUpdatingLocation()
    }

    func stop() { manager.stopUpdatingLocation() }

    func distance(to place: Place) -> CLLocationDistance? {
        location?.distance(from: CLLocation(latitude: place.latitude, longitude: place.longitude))
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor in self.location = last }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        Task { @MainActor in
            self.status = s
            if s == .authorizedWhenInUse || s == .authorizedAlways { self.manager.startUpdatingLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

enum DistanceText {
    static func format(_ meters: CLLocationDistance?) -> String? {
        guard let meters else { return nil }
        let miles = meters / 1609.34
        if miles < 0.1 { return "\(Int((meters * 3.281 / 10).rounded() * 10)) ft" }
        if miles < 10 { return String(format: "%.1f mi", miles) }
        return "\(Int(miles)) mi"
    }
}

// MARK: - Search-as-you-type (Apple, free)

@MainActor
@Observable
final class SearchCompleter: NSObject, MKLocalSearchCompleterDelegate {
    private let completer = MKLocalSearchCompleter()
    private(set) var results: [MKLocalSearchCompletion] = []
    private(set) var isSearching = false

    var query: String = "" {
        didSet {
            let q = query.trimmingCharacters(in: .whitespaces)
            if q.isEmpty { results = []; isSearching = false; completer.cancel(); return }
            isSearching = true
            completer.queryFragment = q
        }
    }

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.pointOfInterest]
        completer.region = City.region
    }

    func bias(to location: CLLocation?) {
        if let location {
            completer.region = MKCoordinateRegion(center: location.coordinate, latitudinalMeters: 8000, longitudinalMeters: 8000)
        }
    }

    func mapItem(for completion: MKLocalSearchCompletion) async -> MKMapItem? {
        let req = MKLocalSearch.Request(completion: completion)
        req.resultTypes = [.pointOfInterest, .address]
        return try? await MKLocalSearch(request: req).start().mapItems.first
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let r = completer.results
        Task { @MainActor in self.results = r; self.isSearching = false }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in self.isSearching = false }
    }
}

// MARK: - Subway overlay (MTA data, built by tools/get_subway.sh)

struct SubwayLine: Identifiable {
    let id = UUID()
    let route: String
    let color: UIColor
    let coordinates: [CLLocationCoordinate2D]
}

struct SubwayStation: Identifiable {
    let id = UUID()
    let name: String
    let coordinate: CLLocationCoordinate2D
}

enum Subway {
    static let data: (lines: [SubwayLine], stations: [SubwayStation]) = load()

    /// False until you run tools/get_subway.sh (the MTA file isn't shipped in the repo).
    static var isAvailable: Bool { !data.lines.isEmpty }

    private static func load() -> ([SubwayLine], [SubwayStation]) {
        struct File: Decodable {
            struct L: Decodable { var route: String; var color: String; var coords: [[Double]] }
            struct S: Decodable { var name: String; var lat: Double; var lon: Double }
            var lines: [L]; var stations: [S]
        }
        guard let url = Bundle.main.url(forResource: "subway", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let f = try? JSONDecoder().decode(File.self, from: data) else { return ([], []) }
        let lines = f.lines.map { l in
            SubwayLine(route: l.route, color: UIColor(hex: l.color),
                       coordinates: l.coords.map { .init(latitude: $0[0], longitude: $0[1]) })
        }
        let stations = f.stations.map { SubwayStation(name: $0.name, coordinate: .init(latitude: $0.lat, longitude: $0.lon)) }
        return (lines, stations)
    }
}

// MARK: - Thumbnails: Google photo if we have one, otherwise a free map snapshot

@MainActor
enum Thumbnails {
    private static var memory: [String: UIImage] = [:]

    static func cached(for place: Place, dark: Bool) -> UIImage? {
        if let photo = GooglePlaces.cachedPhoto(for: place.google) { return photo }
        let key = snapshotKey(place, dark: dark)
        if let img = memory[key] { return img }
        if let img = UIImage(contentsOfFile: SharedStorage.snapshotsFolder.appendingPathComponent(key).path) {
            memory[key] = img
            return img
        }
        return nil
    }

    static func load(for place: Place, dark: Bool) async -> UIImage? {
        if let img = cached(for: place, dark: dark) { return img }
        if let g = place.google, let photo = await GooglePlaces.photo(for: g) { return photo }
        return await snapshot(for: place, dark: dark)
    }

    private static func snapshotKey(_ place: Place, dark: Bool) -> String {
        String(format: "%.5f_%.5f_%@_v2.png", place.latitude, place.longitude, dark ? "d" : "l")
    }

    static func snapshot(for place: Place, dark: Bool) async -> UIImage? {
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: place.coordinate, latitudinalMeters: 700, longitudinalMeters: 700)
        options.size = CGSize(width: 180, height: 180)
        options.traitCollection = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        let config = MKStandardMapConfiguration(emphasisStyle: .muted)
        config.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = config
        guard let snap = try? await MKMapSnapshotter(options: options).start() else { return nil }
        // Draw a small dot where the place is.
        let renderer = UIGraphicsImageRenderer(size: options.size)
        let img = renderer.image { _ in
            snap.image.draw(at: .zero)
            let p = snap.point(for: place.coordinate)
            let r: CGFloat = 6
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(x: p.x - r - 2.5, y: p.y - r - 2.5, width: (r + 2.5) * 2, height: (r + 2.5) * 2)).fill()
            UIColor(hex: "#E8503A").setFill()
            UIBezierPath(ovalIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)).fill()
        }
        let key = snapshotKey(place, dark: dark)
        try? img.pngData()?.write(to: SharedStorage.snapshotsFolder.appendingPathComponent(key), options: .atomic)
        memory[key] = img
        return img
    }
}

// MARK: - Directions links

enum Directions {
    static func appleMaps(_ place: Place) -> URL {
        var c = URLComponents(string: "https://maps.apple.com/")!
        c.queryItems = [
            .init(name: "q", value: place.name),
            .init(name: "ll", value: "\(place.latitude),\(place.longitude)"),
            .init(name: "daddr", value: "\(place.latitude),\(place.longitude)"),
        ]
        return c.url!
    }

    static func googleMaps(_ place: Place) -> URL {
        var c = URLComponents(string: "https://www.google.com/maps/dir/")!
        var items: [URLQueryItem] = [
            .init(name: "api", value: "1"),
            .init(name: "destination", value: "\(place.name) \(place.address)".trimmingCharacters(in: .whitespaces)),
        ]
        if let id = place.google?.placeId { items.append(.init(name: "destination_place_id", value: id)) }
        c.queryItems = items
        return c.url!
    }

    /// Google listing page (reviews/photos), when we just want to look.
    static func googleListing(_ place: Place) -> URL {
        // Only a real https Google link from a (possibly hand-edited) backup.
        if let s = place.google?.mapsURI, let u = URL(string: s), u.scheme == "https",
           let host = u.host?.lowercased(), host == "maps.google.com" || host == "www.google.com" || host == "google.com"
            || host.hasSuffix(".google.com") || host == "maps.app.goo.gl" { return u }
        var c = URLComponents(string: "https://www.google.com/maps/search/")!
        var items: [URLQueryItem] = [.init(name: "api", value: "1"),
                                     .init(name: "query", value: "\(place.name) \(place.address)")]
        if let id = place.google?.placeId { items.append(.init(name: "query_place_id", value: id)) }
        c.queryItems = items
        return c.url!
    }
}
