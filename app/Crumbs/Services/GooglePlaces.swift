import Foundation
import UIKit

/// Google Places API (New): ratings, review counts, price level and one photo.
/// Called ONCE per saved place, then cached on the place, so usage stays tiny.
enum GooglePlaces {
    static var apiKey: String? {
        let key = (Bundle.main.object(forInfoDictionaryKey: "GooglePlacesAPIKey") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let key, !key.isEmpty, !key.hasPrefix("$(") else { return nil }
        return key
    }

    static var isConfigured: Bool { apiKey != nil }

    struct Result: Equatable {
        var info: GoogleInfo
        var primaryType: String?
    }

    /// A Google place id as a file name: letters, digits, - and _ only (a restored backup
    /// could hold anything, e.g. "../x").
    static func safeID(_ id: String) -> String? {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard !id.isEmpty, id.count <= 200, id.unicodeScalars.allSatisfy({ allowed.contains($0) && $0.isASCII }) else { return nil }
        return id
    }

    /// "places/<id>/photos/<ref>" and nothing else goes into a Google URL.
    static func isPhotoName(_ s: String) -> Bool {
        s.range(of: #"^places/[A-Za-z0-9_-]{1,200}/photos/[A-Za-z0-9_-]{1,2000}$"#, options: .regularExpression) != nil
    }

    /// Finds the Google listing for a place you saved (name + location bias).
    static func lookup(name: String, latitude: Double, longitude: Double) async throws -> Result? {
        guard let key = apiKey else { return nil }
        var req = URLRequest(url: URL(string: "https://places.googleapis.com/v1/places:searchText")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
        GoogleKeySafety.sign(&req)
        req.setValue("places.id,places.displayName,places.rating,places.userRatingCount,places.priceLevel,places.photos,places.googleMapsUri,places.primaryType,places.location",
                     forHTTPHeaderField: "X-Goog-FieldMask")
        let body: [String: Any] = [
            "textQuery": name,
            "maxResultCount": 5,
            "locationBias": ["circle": ["center": ["latitude": latitude, "longitude": longitude], "radius": 250.0]],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 12
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw NSError(domain: "GooglePlaces", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"])
        }
        return parse(data, nearLatitude: latitude, longitude: longitude)
    }

    /// Picks the closest result within 300 m (so a same-named spot across town never wins).
    static func parse(_ data: Data, nearLatitude lat: Double, longitude lon: Double) -> Result? {
        struct Resp: Decodable { var places: [P]? }
        struct P: Decodable {
            var id: String
            var rating: Double?
            var userRatingCount: Int?
            var priceLevel: String?
            var photos: [Photo]?
            var googleMapsUri: String?
            var primaryType: String?
            var location: Loc?
        }
        struct Photo: Decodable { var name: String }
        struct Loc: Decodable { var latitude: Double; var longitude: Double }
        guard let resp = try? JSONDecoder().decode(Resp.self, from: data), let places = resp.places else { return nil }

        func meters(_ l: Loc?) -> Double {
            guard let l else { return .infinity }
            let dLat = (l.latitude - lat) * 111_000
            let dLon = (l.longitude - lon) * 111_000 * cos(lat * .pi / 180)
            return (dLat * dLat + dLon * dLon).squareRoot()
        }
        guard let best = places.min(by: { meters($0.location) < meters($1.location) }), meters(best.location) < 300 else { return nil }
        return Result(info: GoogleInfo(placeId: best.id, rating: best.rating, ratingCount: best.userRatingCount,
                                       priceLevel: PriceTier.from(googleLevel: best.priceLevel),
                                       photoName: best.photos?.first?.name, mapsURI: best.googleMapsUri, fetchedAt: Date()),
                      primaryType: best.primaryType)
    }

    /// Downloads the place's first photo once and keeps it on disk.
    static func photo(for info: GoogleInfo) async -> UIImage? {
        guard let safe = safeID(info.placeId) else { return nil }
        let file = SharedStorage.photosFolder.appendingPathComponent("\(safe).jpg")
        if let img = UIImage(contentsOfFile: file.path) { return img }
        guard let key = apiKey, let name = info.photoName, isPhotoName(name),
              let url = URL(string: "https://places.googleapis.com/v1/\(name)/media?maxWidthPx=800") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
        GoogleKeySafety.sign(&req)
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let img = UIImage(data: data) else { return nil }
        try? img.jpegData(compressionQuality: 0.82)?.write(to: file, options: .atomic)
        return img
    }

    static func cachedPhoto(for info: GoogleInfo?) -> UIImage? {
        guard let info, let safe = safeID(info.placeId) else { return nil }
        return UIImage(contentsOfFile: SharedStorage.photosFolder.appendingPathComponent("\(safe).jpg").path)
    }
}

/// Fills in Google info for places that don't have it yet. Runs quietly in the background.
///
/// Cost guards (each lookup is a top-tier Text Search call):
/// - A place is looked up when saved, then retried at most 3 times, 3+ days apart, if
///   Google had no match. After that it's never looked up again (open the listing manually).
/// - A 401/403 (bad key, restriction, billing off) stops ALL lookups until the app restarts.
/// - The background sweep runs at most every 6 hours, and at most `perLaunch` lookups run
///   per app launch (a 150-spot import spreads over a few launches/days).
/// - Hitting the daily quota (429) or a Google outage (5xx) is never the spot's fault: no
///   strike, and lookups pause until the next launch.
@MainActor
enum Enricher {
    private static var inFlight: Set<UUID> = []
    private static var blocked = false
    private static var lastSweep: Date?
    private static var startedThisLaunch = 0
    static let perLaunch = 40
    static let maxMisses = 3
    static let retryAfter: TimeInterval = 3 * 24 * 3600

    static func isDue(_ p: Place, now: Date = Date()) -> Bool {
        guard p.google == nil, p.googleMisses < maxMisses else { return false }
        guard let last = p.googleCheckedAt else { return true }
        return now.timeIntervalSince(last) >= retryAfter
    }

    static func enrich(_ place: Place, in store: PlaceStore) {
        guard GooglePlaces.isConfigured, !blocked, !store.readOnly, isDue(place), !inFlight.contains(place.id),
              startedThisLaunch < perLaunch else { return }
        startedThisLaunch += 1
        inFlight.insert(place.id)
        Task {
            defer { inFlight.remove(place.id) }
            do {
                let result = try await GooglePlaces.lookup(name: place.name, latitude: place.latitude, longitude: place.longitude)
                store.patch(place.id) { p in
                    p.googleCheckedAt = Date()
                    if let result {
                        p.google = result.info
                        if p.category == .place, let cat = PlaceCategory.from(googleType: result.primaryType) {
                            p.category = cat
                        }
                    } else {
                        p.googleMisses += 1
                    }
                }
                if let info = result?.info { _ = await GooglePlaces.photo(for: info) }
            } catch let error as NSError where error.domain == "GooglePlaces" && [401, 403].contains(error.code) {
                // Key problem (restriction, billing): stop everything until next launch.
                blocked = true
                print("Google lookups stopped: \(error.localizedDescription)")
            } catch let error as NSError where error.domain == "GooglePlaces" && Outcome.of(status: error.code) == .pause {
                // Daily quota hit or Google is down: try again next launch, no strike.
                blocked = true
            } catch let error as NSError where error.domain == "GooglePlaces" {
                // Google rejected this one request (e.g. 400): count it against this spot only.
                store.patch(place.id) { p in p.googleCheckedAt = Date(); p.googleMisses += 1 }
            } catch {
                // Offline (subway, etc.): not this spot's fault. The next sweep retries.
            }
        }
    }

    enum Outcome: Equatable { case stop, pause, strike }

    /// What a Google error means for lookups.
    static func outcome(status: Int) -> Outcome { Outcome.of(status: status) }

    /// Background sweep for anything still missing Google info (throttled).
    static func enrichDue(in store: PlaceStore) {
        guard !store.readOnly else { return }
        if let last = lastSweep, Date().timeIntervalSince(last) < 6 * 3600 { return }
        lastSweep = Date()
        for p in store.places where isDue(p) { enrich(p, in: store) }
    }
}

extension Enricher.Outcome {
    /// 401/403 = key problem (stop); 429/5xx = quota or outage (pause, no strike);
    /// anything else (400…) = this request was bad (strike against this spot).
    static func of(status: Int) -> Enricher.Outcome {
        if status == 401 || status == 403 { return .stop }
        if status == 429 || (500...599).contains(status) { return .pause }
        return .strike
    }
}
