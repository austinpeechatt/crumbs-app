import Foundation
import CoreLocation

/// A place name pulled out of a screenshot or a Google Takeout file, before it's matched.
struct ImportCandidate: Hashable, Sendable {
    var name: String
    var address: String?
    var latitude: Double?
    var longitude: Double?

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return .init(latitude: latitude, longitude: longitude)
    }
}

/// Pure text work for bulk import, kept free of UI so it can be tested.
enum ImportParser {

    // MARK: Screenshots (OCR lines → likely place names)

    /// Words and phrases from the Google Maps / Apple Maps list screens that are never a place.
    private static let uiWords: Set<String> = [
        "saved", "want to go", "favorites", "favourites", "starred places", "starred", "directions", "share",
        "save", "open", "closed", "opens", "closes", "open now", "open 24 hours", "note", "add note", "edit", "more",
        "list", "lists", "places", "search", "search here", "explore", "you", "contribute", "updates", "go", "start",
        "call", "website", "reviews", "overview", "menu", "sort", "filter", "nearby", "recents", "guides", "map",
        "maps", "done", "cancel", "follow", "private", "shared", "public", "visited", "travel plans", "labeled",
        "your lists", "new list", "see all", "view all", "add", "options", "photos", "about", "order online",
        "reserve a table", "delivery", "takeout", "dine-in", "temporarily closed", "permanently closed",
        "my guides", "library", "collections", "apple maps", "google maps", "back", "ok", "settings",
    ]

    private static let categoryEndings: Set<String> = [
        "restaurant", "bar", "cafe", "café", "bakery", "shop", "pub", "lounge", "diner", "pizzeria", "store",
        "spot", "joint", "house", "club", "brewery", "winery", "deli", "market", "museum", "park",
    ]

    private static let cuisines: Set<String> = [
        "pizza", "burger", "burgers", "ramen", "sushi", "tacos", "thai", "italian", "mexican", "chinese",
        "japanese", "korean", "french", "indian", "coffee", "cocktails", "wine", "beer", "brunch", "bagels",
        "dessert", "desserts", "ice cream", "noodles", "dumplings", "seafood", "steakhouse", "vegan",
    ]

    static var neighbourhoods: Set<String> { City.neighbourhoods }

    private static let addressWords: Set<String> = [
        "st", "st.", "street", "ave", "ave.", "avenue", "blvd", "boulevard", "rd", "road", "pl", "place", "ln",
        "lane", "dr", "drive", "sq", "square", "pkwy", "broadway", "bowery", "hwy",
    ]

    /// OCR lines (top to bottom) → the lines that look like place names, in order, no repeats.
    static func candidates(fromOCR lines: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in lines {
            let line = clean(raw)
            guard looksLikeName(line) else { continue }
            let key = Place.normalize(line)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            out.append(line)
        }
        return out
    }

    private static func clean(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        // Leading list bullets / numbering like "1." or "•".
        while let f = t.first, "•·-–—*".contains(f) { t.removeFirst(); t = t.trimmingCharacters(in: .whitespaces) }
        if let r = t.range(of: #"^\d{1,2}[.)]\s+"#, options: .regularExpression) { t.removeSubrange(r) }
        return t
    }

    static func looksLikeName(_ line: String) -> Bool {
        guard line.count >= 3, line.count <= 48 else { return false }
        let lower = line.lowercased()
        if uiWords.contains(lower) { return false }
        // Rating / price / meta lines.
        if line.contains(where: { "·•★☆$€£|>".contains($0) }) { return false }
        if lower.hasPrefix("http") || lower.contains("www.") || lower.contains(".com") { return false }
        // Times, distances, counts, phone numbers.
        let patterns = [
            #"\d{1,2}:\d{2}"#, #"\b\d+(\.\d+)?\s?(mi|km|ft|m|min|mins|hr|hrs)\b"#, #"^\(?\d[\d,.]*\)?$"#,
            #"^\d+\s+(places|place|saved|items|reviews|photos)\b"#, #"\(\d[\d,.]*\)"#, #"^\+?\d[\d\s().-]{6,}$"#,
            #"^(open|opens|closed|closes|closing|hours)\b"#, #"\b(am|pm)$"#, #"^\d(\.\d)?$"#,
        ]
        for p in patterns where lower.range(of: p, options: .regularExpression) != nil { return false }
        // Mostly digits.
        let digits = line.filter(\.isNumber).count
        if Double(digits) / Double(line.count) > 0.3 { return false }
        // Needs letters and at least one capital (names are capitalized; UI sentences often aren't).
        guard line.contains(where: \.isLetter), line.contains(where: \.isUppercase) else { return false }
        let words = lower.split(separator: " ").map(String.init)
        // Street addresses: "131 Essex St".
        if line.first?.isNumber == true, let last = words.last, addressWords.contains(last) { return false }
        // Category captions: "Cocktail bar", "Pizza restaurant" (capital first word only).
        if words.count >= 2, words.count <= 3, let last = words.last, categoryEndings.contains(last) {
            let rest = line.split(separator: " ").dropFirst()
            if rest.allSatisfy({ $0.first?.isLowercase == true }) { return false }
        }
        // One-word captions and cuisines ("Bakery", "Pizza", "Ramen").
        if words.count == 1, categoryEndings.contains(lower) || cuisines.contains(lower) { return false }
        // Neighbourhood lines.
        if neighbourhoods.contains(lower) { return false }
        // Long sentences are reviews or notes, not names.
        if words.count > 7 { return false }
        return true
    }

    // MARK: Matching

    /// True when a search result's name is plausibly the same place as the screenshot's text.
    static func namesMatch(_ a: String, _ b: String) -> Bool {
        let x = Place.normalize(a), y = Place.normalize(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        if x == y { return true }
        // Word overlap: every word of the shorter name must be in the longer one, and the
        // shorter name must carry a real share of it ("Gotham Burger" ~ "Gotham Burger
        // Social Club", but "Bakery" is not "Ferrara Bakery & Cafe").
        let ta = tokens(a), tb = tokens(b)
        guard !ta.isEmpty, !tb.isEmpty else { return false }
        let (short, long) = ta.count <= tb.count ? (ta, tb) : (tb, ta)
        guard short.isSubset(of: long) else { return false }
        return short.count >= 2 || Double(short.count) / Double(long.count) >= 0.5
    }

    private static func tokens(_ s: String) -> Set<String> {
        let stop: Set<String> = Set(["the", "and", "of", "a", "&"]).union(City.nameNoiseWords)
        return Set(s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 1 && !stop.contains($0) })
    }

    // MARK: Google Takeout

    /// Takeout "Saved" list CSV: Title, Note, URL, (Tags), Comment. Takes Title (and the
    /// coordinates from the URL when it has them).
    /// A saved list is never this long; a bigger file is the wrong export.
    static let maxRows = 2_000

    static func takeoutCSV(_ text: String) -> [ImportCandidate] {
        let rows = csvRows(text, maxRows: maxRows + 1)
        guard let header = rows.first?.map({ $0.lowercased().trimmingCharacters(in: .whitespaces) }),
              let title = header.firstIndex(of: "title") else { return [] }
        let urlCol = header.firstIndex(of: "url")
        return rows.dropFirst().prefix(maxRows).compactMap { row in
            guard title < row.count else { return nil }
            let name = row[title].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            var c = ImportCandidate(name: String(name.prefix(120)))
            if let u = urlCol, u < row.count, let url = URL(string: row[u]) {
                let link = ShareLinkParser.parse(url)
                c.latitude = link.latitude
                c.longitude = link.longitude
            }
            return c
        }
    }

    /// Takeout "Saved Places.json" (GeoJSON). Handles both the newer `location.name/address`
    /// and the older `Title` / `Location.Business Name` shapes.
    static func takeoutGeoJSON(_ data: Data) -> [ImportCandidate] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let features = root["features"] as? [[String: Any]] else { return [] }
        return features.prefix(maxRows).compactMap { f in
            let props = f["properties"] as? [String: Any] ?? [:]
            let loc = (props["location"] ?? props["Location"]) as? [String: Any] ?? [:]
            let name = (loc["name"] ?? loc["Business Name"] ?? props["Title"] ?? props["name"]) as? String
            guard let name, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            var c = ImportCandidate(name: String(name.trimmingCharacters(in: .whitespaces).prefix(120)))
            c.address = (loc["address"] ?? loc["Address"]) as? String
            if let coords = (f["geometry"] as? [String: Any])?["coordinates"] as? [Double], coords.count >= 2,
               !(coords[0] == 0 && coords[1] == 0), ShareLinkParser.valid(coords[1], coords[0]) {
                c.longitude = coords[0]
                c.latitude = coords[1]
            }
            return c
        }
    }

    /// Minimal RFC-4180 CSV: quoted fields, doubled quotes, newlines inside quotes.
    static func csvRows(_ text: String, maxRows: Int = .max) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var chars = Array(text.replacingOccurrences(of: "\r\n", with: "\n"))
        if chars.first == "\u{FEFF}" { chars.removeFirst() }
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if quoted {
                if ch == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 } else { quoted = false }
                } else {
                    field.append(ch)
                }
            } else {
                switch ch {
                case "\"": quoted = true
                case ",": row.append(field); field = ""
                case "\n":
                    row.append(field); field = ""
                    if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                    row = []
                    if rows.count >= maxRows { return rows }
                default: field.append(ch)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }
}
