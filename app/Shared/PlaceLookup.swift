import Foundation
import MapKit

/// Turns Apple map items and shared links into `Place`s.
enum PlaceLookup {
    static func place(from item: MKMapItem, status: PlaceStatus = .want) -> Place {
        let coord = item.location.coordinate
        let address = item.address?.shortAddress ?? item.address?.fullAddress ?? ""
        return Place(
            name: item.name ?? "Unnamed spot",
            address: address,
            latitude: coord.latitude,
            longitude: coord.longitude,
            category: PlaceCategory.from(appleCategory: item.pointOfInterestCategory?.rawValue),
            status: status,
            visitedAt: status == .been ? Date() : nil,
            phone: item.phoneNumber,
            website: item.url?.absoluteString
        )
    }

    /// Best Apple match for a shared link: search the name near the link's coordinate.
    static func resolve(_ link: ParsedLink, hint: String?) async -> Place? {
        let name = link.name ?? hint
        if let name, !name.isEmpty {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = [name, link.address].compactMap { $0 }.joined(separator: " ")
            request.resultTypes = [.pointOfInterest, .address]
            if let lat = link.latitude, let lon = link.longitude {
                request.region = MKCoordinateRegion(center: .init(latitude: lat, longitude: lon), latitudinalMeters: 600, longitudinalMeters: 600)
            } else {
                request.region = City.region
            }
            if let items = try? await MKLocalSearch(request: request).start().mapItems, !items.isEmpty {
                let best: MKMapItem
                if let lat = link.latitude, let lon = link.longitude {
                    let target = CLLocation(latitude: lat, longitude: lon)
                    best = items.min { $0.location.distance(from: target) < $1.location.distance(from: target) }!
                } else {
                    best = items[0]
                }
                var place = place(from: best)
                // If Apple's nearest hit is far from the link's pin, trust the link's coordinate + name.
                if let lat = link.latitude, let lon = link.longitude,
                   best.location.distance(from: CLLocation(latitude: lat, longitude: lon)) > 250 {
                    place.name = name
                    place.latitude = lat
                    place.longitude = lon
                    place.address = link.address ?? ""
                    place.category = .place
                    place.phone = nil
                    place.website = nil
                }
                return place
            }
        }
        guard let lat = link.latitude, let lon = link.longitude, ShareLinkParser.valid(lat, lon) else { return nil }
        return Place(name: name ?? "Dropped pin", address: link.address ?? "", latitude: lat, longitude: lon,
                     category: .place, status: .want)
    }

    /// Full pipeline for the share sheet: text/URL in, a Place out.
    static func resolveShared(text: String?, url: URL?) async -> Place? {
        let split = ShareLinkParser.split(text ?? "")
        guard var link = url ?? split.url else {
            // Plain text only: search it as a place name in the city.
            if let hint = split.hint { return await resolve(ParsedLink(name: hint), hint: nil) }
            return nil
        }
        if ShareLinkParser.isShortLink(link) { link = await ShortLinkResolver.expand(link) }
        let parsed = ShareLinkParser.parse(unwrapConsent(link))
        return await resolve(parsed, hint: split.hint)
    }
}
