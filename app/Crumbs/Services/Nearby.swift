import Foundation
import MapKit
import CoreLocation

/// "You might be here": the closest food / drink / museum spots around you, from Apple Maps
/// (free, no Google lookups). Only runs when the Add screen opens with a location.
enum Nearby {
    /// How far to look. Small on purpose: this is "where am I standing", not "what's around".
    static let radius: CLLocationDistance = 150
    static let maxResults = 6
    /// A fix worse than this can't tell which door you walked into.
    static let worstAccuracy: CLLocationAccuracy = 200

    static let categories: [MKPointOfInterestCategory] = [
        .restaurant, .cafe, .bakery, .nightlife, .brewery, .winery, .distillery, .foodMarket, .museum,
    ]

    struct Spot: Identifiable, Hashable {
        let id: String
        let item: MKMapItem
        let name: String
        let distance: CLLocationDistance
        let category: PlaceCategory
    }

    /// A fix older than this may be from wherever the phone was before the app went to sleep.
    static let maxAge: TimeInterval = 60

    /// Fresh and precise enough to say "you're probably in one of these".
    static func usable(_ here: CLLocation, now: Date = Date()) -> Bool {
        here.horizontalAccuracy >= 0 && here.horizontalAccuracy <= worstAccuracy
            && now.timeIntervalSince(here.timestamp) <= maxAge
    }

    static func find(around here: CLLocation) async -> [Spot] {
        guard usable(here) else { return [] }
        let request = MKLocalPointsOfInterestRequest(center: here.coordinate, radius: radius)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: categories)
        guard let response = try? await MKLocalSearch(request: request).start() else { return [] }
        return rank(response.mapItems.map { item in
            Spot(id: "\(item.name ?? "")|\(item.location.coordinate.latitude),\(item.location.coordinate.longitude)",
                 item: item,
                 name: item.name ?? "Unnamed spot",
                 distance: item.location.distance(from: here),
                 category: PlaceCategory.from(appleCategory: item.pointOfInterestCategory?.rawValue))
        })
    }

    /// Closest first, one row per name, capped.
    static func rank(_ spots: [Spot]) -> [Spot] {
        var seen = Set<String>()
        return spots.sorted { $0.distance < $1.distance }
            .filter { seen.insert(Place.normalize($0.name)).inserted }
            .prefix(maxResults).map { $0 }
    }

    /// "Here", "40 m", "120 m": short, because it's always close.
    static func label(_ meters: CLLocationDistance) -> String {
        meters < 25 ? "Here" : "\(Int((meters / 10).rounded()) * 10) m"
    }
}
