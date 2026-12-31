import Foundation
import CoreLocation

/// Whether you've been to a spot or it's on your list.
enum PlaceStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case been, want
    var id: String { rawValue }
    var label: String { self == .been ? "Been" : "Want to go" }
}

/// One consistent icon set: every category is a single SF Symbol, all drawn the same color.
/// Raw values are what's saved in places.json and the backup: never rename one.
enum PlaceCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case restaurant
    case cocktailBar = "cocktail_bar"
    case diveBar = "dive_bar"
    case nightclub
    case coffee
    case dessert
    case museum
    case clothing
    case place
    var id: String { rawValue }

    var label: String {
        switch self {
        case .restaurant: "Restaurant"
        case .cocktailBar: "Cocktail bar"
        case .diveBar: "Dive bar"
        case .nightclub: "Nightclub"
        case .coffee: "Coffee"
        case .dessert: "Dessert"
        case .museum: "Museum"
        case .clothing: "Clothing"
        case .place: "Place"
        }
    }

    var symbol: String {
        switch self {
        case .restaurant: "fork.knife"
        case .cocktailBar: "wineglass.fill"
        case .diveBar: "mug.fill"
        case .nightclub: "music.note"
        case .coffee: "cup.and.saucer.fill"
        case .dessert: "birthday.cake.fill"
        case .museum: "building.columns.fill"
        case .clothing: "tshirt.fill"
        case .place: "star.fill"
        }
    }

    /// Older builds saved "bar" (now a cocktail bar unless you say dive) and "bakery"
    /// (folded into Dessert). Anything else unknown (a newer build's file) becomes Place.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = PlaceCategory.fromSaved(raw)
    }

    static func fromSaved(_ raw: String) -> PlaceCategory {
        switch raw {
        case "bar": .cocktailBar
        case "bakery": .dessert
        default: PlaceCategory(rawValue: raw) ?? .place
        }
    }

    /// Maps Apple's point-of-interest category raw value (e.g. "MKPOICategoryCafe").
    static func from(appleCategory raw: String?) -> PlaceCategory {
        guard let raw = raw?.lowercased() else { return .place }
        if raw.contains("restaurant") || raw.contains("foodmarket") { return .restaurant }
        if raw.contains("cafe") { return .coffee }
        if raw.contains("bakery") { return .dessert }
        if raw.contains("museum") { return .museum }
        if raw.contains("nightlife") || raw.contains("brewery") || raw.contains("winery") || raw.contains("distillery") { return .cocktailBar }
        return .place
    }

    /// Maps a Google `primaryType` (e.g. "coffee_shop").
    static func from(googleType raw: String?) -> PlaceCategory? {
        guard let raw = raw?.lowercased() else { return nil }
        if raw.contains("coffee") || raw == "cafe" || raw.contains("tea_house") { return .coffee }
        if raw.contains("bakery") || raw.contains("ice_cream") || raw.contains("dessert") || raw.contains("donut")
            || raw.contains("confectioner") || raw.contains("candy") || raw.contains("chocolate")
            || raw.contains("cookie") || raw.contains("pastry") || raw.contains("cake") { return .dessert }
        // Food spots Google files under "..._bar" are still restaurants.
        if ["bar_and_grill", "sushi_bar", "salad_bar", "oyster_bar", "juice_bar", "noodle_bar"].contains(where: raw.contains) { return .restaurant }
        if raw.contains("night_club") || raw.contains("nightclub") || raw.contains("dance_club") { return .nightclub }
        if raw.contains("dive_bar") || raw.contains("pub") || raw.contains("sports_bar") { return .diveBar }
        if raw.contains("bar") || raw.contains("brewery") || raw.contains("winery") || raw.contains("lounge") { return .cocktailBar }
        if raw.contains("museum") || raw.contains("art_gallery") { return .museum }
        if raw.contains("clothing") || raw.contains("thrift") || raw.contains("vintage") || raw.contains("consignment") { return .clothing }
        if raw.contains("restaurant") || raw.contains("food") || raw.contains("pizza") || raw.contains("sandwich") || raw.contains("diner") { return .restaurant }
        return nil
    }
}

/// Price tier you tapped: cheap / medium / pricey (Beli-style dots).
enum PriceTier: Int, Codable, CaseIterable, Identifiable, Sendable {
    case cheap = 1, medium = 2, pricey = 3
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .cheap: "Cheap"
        case .medium: "Medium"
        case .pricey: "Pricey"
        }
    }
    var dollars: String { String(repeating: "$", count: rawValue) }

    /// Google's priceLevel enum string → tier.
    static func from(googleLevel: String?) -> PriceTier? {
        switch googleLevel {
        case "PRICE_LEVEL_INEXPENSIVE", "PRICE_LEVEL_FREE": .cheap
        case "PRICE_LEVEL_MODERATE": .medium
        case "PRICE_LEVEL_EXPENSIVE", "PRICE_LEVEL_VERY_EXPENSIVE": .pricey
        default: nil
        }
    }
}

struct GoogleInfo: Codable, Hashable, Sendable {
    var placeId: String
    var rating: Double?
    var ratingCount: Int?
    var priceLevel: PriceTier?
    var photoName: String?
    var mapsURI: String?
    var fetchedAt: Date
}

struct Place: Codable, Identifiable, Hashable, Sendable {
    var id: UUID = UUID()
    var name: String
    var address: String
    var latitude: Double
    var longitude: Double
    var category: PlaceCategory {
        // Once you pick a category, the old-file markers below no longer apply.
        didSet { legacyBar = false; unknownCategory = nil }
    }
    /// Loaded from a build 1–5 file as plain "bar" (not saved; see PlaceStore.sortLegacyBars).
    var legacyBar = false
    /// A category this build doesn't know (from a newer build's file): shown as Place,
    /// but written back unchanged so a downgrade or older phone never erases it.
    var unknownCategory: String?
    var status: PlaceStatus
    /// 0.5 ... 5.0 in half steps; nil = not rated.
    var rating: Double?
    var price: PriceTier?
    var notes: String = ""
    var favorite: Bool = false
    /// The day you went (Been only). Auto-fills to today.
    var visitedAt: Date?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var phone: String?
    var website: String?
    var google: GoogleInfo?
    /// Google lookups that found nothing, and when we last tried (so we back off, never loop).
    var googleMisses: Int = 0
    var googleCheckedAt: Date?

    init(id: UUID = UUID(), name: String, address: String, latitude: Double, longitude: Double,
         category: PlaceCategory, status: PlaceStatus, rating: Double? = nil, price: PriceTier? = nil,
         notes: String = "", favorite: Bool = false, visitedAt: Date? = nil, createdAt: Date = Date(),
         updatedAt: Date = Date(), phone: String? = nil, website: String? = nil, google: GoogleInfo? = nil) {
        self.id = id; self.name = name; self.address = address
        self.latitude = latitude; self.longitude = longitude
        self.category = category; self.status = status; self.rating = rating; self.price = price
        self.notes = notes; self.favorite = favorite; self.visitedAt = visitedAt
        self.createdAt = createdAt; self.updatedAt = updatedAt
        self.phone = phone; self.website = website; self.google = google
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, address, latitude, longitude, category, status, rating, price, notes, favorite
        case visitedAt, createdAt, updatedAt, phone, website, google, googleMisses, googleCheckedAt
    }

    /// Tolerant decoding: only name + coordinates are required. Anything missing or
    /// unrecognized (an older or newer build's file) falls back to a default instead of
    /// failing the whole log.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        name = String(try c.decode(String.self, forKey: .name).prefix(200))
        latitude = try c.decode(Double.self, forKey: .latitude)
        longitude = try c.decode(Double.self, forKey: .longitude)
        guard ShareLinkParser.valid(latitude, longitude) else {
            throw DecodingError.dataCorruptedError(forKey: .latitude, in: c, debugDescription: "coordinate out of range")
        }
        address = (try? c.decodeIfPresent(String.self, forKey: .address)) ?? ""
        let rawCategory = (try? c.decodeIfPresent(String.self, forKey: .category)) ?? nil
        category = rawCategory.map(PlaceCategory.fromSaved) ?? .place
        legacyBar = rawCategory == "bar"
        if let rawCategory, rawCategory != "bar", rawCategory != "bakery", PlaceCategory(rawValue: rawCategory) == nil {
            unknownCategory = String(rawCategory.prefix(40))
        }
        status = (try? c.decodeIfPresent(PlaceStatus.self, forKey: .status)) ?? .want
        // A hand-edited or damaged backup can hold any number; stars only draw 0.5...5.
        rating = (try? c.decodeIfPresent(Double.self, forKey: .rating)).flatMap { $0 }.flatMap { $0.isFinite ? Rating.snap($0) : nil }
        price = try? c.decodeIfPresent(PriceTier.self, forKey: .price)
        notes = (try? c.decodeIfPresent(String.self, forKey: .notes)) ?? ""
        favorite = (try? c.decodeIfPresent(Bool.self, forKey: .favorite)) ?? false
        visitedAt = try? c.decodeIfPresent(Date.self, forKey: .visitedAt)
        createdAt = (try? c.decodeIfPresent(Date.self, forKey: .createdAt)) ?? Date()
        updatedAt = (try? c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? createdAt
        phone = try? c.decodeIfPresent(String.self, forKey: .phone)
        website = try? c.decodeIfPresent(String.self, forKey: .website)
        google = try? c.decodeIfPresent(GoogleInfo.self, forKey: .google)
        googleMisses = (try? c.decodeIfPresent(Int.self, forKey: .googleMisses)) ?? 0
        googleCheckedAt = try? c.decodeIfPresent(Date.self, forKey: .googleCheckedAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(address, forKey: .address)
        try c.encode(latitude, forKey: .latitude)
        try c.encode(longitude, forKey: .longitude)
        try c.encode(unknownCategory ?? category.rawValue, forKey: .category)
        try c.encode(status, forKey: .status)
        try c.encodeIfPresent(rating, forKey: .rating)
        try c.encodeIfPresent(price, forKey: .price)
        try c.encode(notes, forKey: .notes)
        try c.encode(favorite, forKey: .favorite)
        try c.encodeIfPresent(visitedAt, forKey: .visitedAt)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encodeIfPresent(phone, forKey: .phone)
        try c.encodeIfPresent(website, forKey: .website)
        try c.encodeIfPresent(google, forKey: .google)
        try c.encode(googleMisses, forKey: .googleMisses)
        try c.encodeIfPresent(googleCheckedAt, forKey: .googleCheckedAt)
    }

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    /// Sort key for the Journal: the visit day, falling back to when it was saved.
    var journalDate: Date { visitedAt ?? createdAt }

    /// Same spot if the names match loosely and they're within ~60 m.
    func isSameSpot(name otherName: String, latitude lat: Double, longitude lon: Double) -> Bool {
        let a = CLLocation(latitude: latitude, longitude: longitude)
        let b = CLLocation(latitude: lat, longitude: lon)
        guard a.distance(from: b) < 60 else { return false }
        let x = Place.normalize(name), y = Place.normalize(otherName)
        // A name with no letters/digits (emoji only) must not match everything nearby.
        guard !x.isEmpty, !y.isEmpty else { return name == otherName }
        return x == y || x.contains(y) || y.contains(x)
    }

    static func normalize(_ s: String) -> String {
        s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }
}

enum Rating {
    /// Snap any value to the nearest half star in 0.5...5, or nil for 0.
    static func snap(_ value: Double) -> Double? {
        let v = (value * 2).rounded() / 2
        if v < 0.5 { return nil }
        return min(5, v)
    }

    /// "★★★½" style text, used in compact rows and accessibility.
    static func text(_ value: Double?) -> String {
        guard let value else { return "" }
        let full = Int(value)
        let half = value - Double(full) >= 0.5
        return String(repeating: "★", count: full) + (half ? "½" : "")
    }
}

/// Decodes a list one record at a time, so one broken entry can't sink the rest.
struct LossyPlaces: Decodable {
    var places: [Place] = []
    var dropped = 0

    private struct Skip: Decodable { init(from decoder: Decoder) throws {} }

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        while !c.isAtEnd {
            if let p = try? c.decode(Place.self) {
                places.append(p)
            } else {
                _ = try? c.decode(Skip.self)   // advance past the bad element
                dropped += 1
            }
        }
    }
}
