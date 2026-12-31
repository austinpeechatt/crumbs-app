import Foundation
import MapKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// A TikTok or Instagram post shared to Crumbs: where it came from and what it says.
struct ReelInfo: Equatable, Sendable {
    enum Platform: String, Sendable { case tiktok = "TikTok", instagram = "Instagram" }
    var platform: Platform
    var url: URL
    var caption: String = ""
    var author: String?
    /// The location the creator tagged (TikTok), the most reliable hint there is.
    var taggedName: String?
    var taggedAddress: String?

    /// True for the automatic "Saw it on TikTok (@x)" line.
    static func isSourceNote(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return (t.hasPrefix("Saw it on TikTok") || t.hasPrefix("Saw it on Instagram")) && !t.contains("\n")
    }

    /// The line saved into the place's notes.
    var sourceNote: String {
        if let author, !author.isEmpty { return "Saw it on \(platform.rawValue) (@\(author))" }
        return "Saw it on \(platform.rawValue)"
    }
}

/// A place name read from a reel, before it's matched on the map.
struct ReelCandidate: Hashable, Sendable {
    enum Source: Int, Sendable { case tagged = 0, pinned, model, listed, handle }
    var name: String
    var source: Source
    var address: String?
}

enum ReelImport {
    // MARK: Which app

    static func platform(of url: URL) -> ReelInfo.Platform? {
        guard let host = url.host?.lowercased() else { return nil }
        if host == "tiktok.com" || host.hasSuffix(".tiktok.com") { return .tiktok }
        if host == "instagram.com" || host.hasSuffix(".instagram.com") || host == "instagr.am" { return .instagram }
        return nil
    }

    /// The first TikTok/Instagram link in shared text or a shared URL.
    static func reelURL(text: String?, url: URL?) -> URL? {
        if let url, platform(of: url) != nil { return url }
        guard let text, let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let matches = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
        return matches.compactMap(\.url).first { platform(of: $0) != nil }
    }

    // MARK: Reading the page (public pages only; no login, nothing sent but the link)

    static func fetch(_ url: URL, sharedText: String?) async -> ReelInfo? {
        guard let platform = platform(of: url) else { return nil }
        var info = ReelInfo(platform: platform, url: url)
        switch platform {
        case .tiktok:
            let clean = cleanTikTok(url)
            info.url = clean
            if let html = await get(clean, agent: safariAgent) { apply(tiktokHTML: html, to: &info) }
            if info.caption.isEmpty, let title = await tiktokOEmbedTitle(clean) { info.caption = title }
        case .instagram:
            if let html = await get(cleanInstagram(url), agent: "facebookexternalhit/1.1") { apply(instagramHTML: html, to: &info) }
        }
        info.caption = String(info.caption.prefix(5_000))
        // Whatever text came with the share (some apps include the caption) helps too.
        if let shared = sharedText?.trimmingCharacters(in: .whitespacesAndNewlines), !shared.isEmpty,
           !info.caption.contains(shared) {
            let withoutLinks = shared.replacingOccurrences(of: #"https?://\S+"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !withoutLinks.isEmpty { info.caption = [info.caption, withoutLinks].filter { !$0.isEmpty }.joined(separator: "\n") }
        }
        info.caption = String(info.caption.prefix(5_000))   // again, after adding the shared text
        return info
    }

    static let safariAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    /// No cookies or cache kept between shares; redirects only to TikTok/Instagram over https.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 15   // whole fetch, not just each quiet gap
        return URLSession(configuration: config, delegate: SameSiteRedirects(), delegateQueue: nil)
    }()

    static let maxBytes = 3_000_000

    private static func get(_ url: URL, agent: String) async -> String? {
        guard url.scheme == "https", platform(of: url) != nil else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue(agent, forHTTPHeaderField: "User-Agent")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        guard let (bytes, response) = try? await session.bytes(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let final = response.url, platform(of: final) != nil else { return nil }
        // Read at most 3 MB: the share sheet has little memory to spare.
        var data = Data()
        data.reserveCapacity(min(Int(max(response.expectedContentLength, 0)), maxBytes))
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count >= maxBytes { break }
            }
        } catch {
            if data.isEmpty { return nil }
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// TikTok share links carry who-shared-it tracking; the page doesn't need it.
    static func cleanTikTok(_ url: URL) -> URL {
        var c = URLComponents(url: url, resolvingAgainstBaseURL: false)
        c?.query = nil
        c?.fragment = nil
        return c?.url ?? url
    }

    /// Drop tracking query items (igsh, utm…): Instagram serves the plain post URL best.
    static func cleanInstagram(_ url: URL) -> URL {
        var c = URLComponents(url: url, resolvingAgainstBaseURL: false)
        c?.query = nil
        c?.fragment = nil
        return c?.url ?? url
    }

    private static func tiktokOEmbedTitle(_ url: URL) async -> String? {
        var c = URLComponents(string: "https://www.tiktok.com/oembed")!
        c.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
        guard let u = c.url, let text = await get(u, agent: safariAgent),
              let obj = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return nil }
        let title = (obj["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return title?.isEmpty == false ? title : nil
    }

    /// TikTok embeds the video's data as JSON in the page: caption, author, tagged location.
    static func apply(tiktokHTML html: String, to info: inout ReelInfo) {
        let marker = #"id="__UNIVERSAL_DATA_FOR_REHYDRATION__""#
        if let start = html.range(of: marker),
           let open = html[start.upperBound...].range(of: ">"),
           let close = html[open.upperBound...].range(of: "</script>"),
           let obj = try? JSONSerialization.jsonObject(with: Data(html[open.upperBound..<close.lowerBound].utf8)),
           let item = findDict(named: "itemStruct", in: obj) {
            info.caption = (item["desc"] as? String) ?? info.caption
            info.author = ((item["author"] as? [String: Any])?["uniqueId"] as? String) ?? info.author
            if let poi = item["poi"] as? [String: Any], let name = poi["name"] as? String, !name.isEmpty {
                info.taggedName = name
                let addr = [poi["address"] as? String, poi["city"] as? String].compactMap { $0 }.filter { !$0.isEmpty }
                info.taggedAddress = addr.isEmpty ? nil : addr.joined(separator: ", ")
            }
            return
        }
        if let d = meta("og:description", in: html) ?? meta("description", in: html) { info.caption = d }
    }

    /// Instagram's link preview: og:title is `Name on Instagram: "caption"`.
    static func apply(instagramHTML html: String, to info: inout ReelInfo) {
        let raw = meta("og:title", in: html) ?? meta("og:description", in: html) ?? ""
        guard !raw.isEmpty else { return }
        if let q1 = raw.firstIndex(of: "\u{201C}") ?? raw.firstIndex(of: "\""),
           let q2 = raw.lastIndex(of: "\u{201D}") ?? raw.lastIndex(of: "\""), q1 < q2 {
            info.caption = String(raw[raw.index(after: q1)..<q2])
        } else if raw.lowercased() != "instagram" {
            info.caption = raw
        }
        if let d = meta("og:description", in: html),
           let r = d.range(of: #" - ([A-Za-z0-9._]+) on "#, options: .regularExpression) {
            info.author = String(d[r]).replacingOccurrences(of: " - ", with: "").replacingOccurrences(of: " on ", with: "")
        }
    }

    static func meta(_ property: String, in html: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: property)
        let patterns = [#"<meta[^>]+(?:property|name)="\#(escaped)"[^>]+content="([^"]*)""#,
                        #"<meta[^>]+content="([^"]*)"[^>]+(?:property|name)="\#(escaped)""#]
        for p in patterns {
            guard let re = try? NSRegularExpression(pattern: p),
                  let m = re.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                  let r = Range(m.range(at: 1), in: html) else { continue }
            let value = decodeEntities(String(html[r])).trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        return nil
    }

    static func decodeEntities(_ s: String) -> String {
        var out = s
        for (k, v) in ["&quot;": "\"", "&#039;": "'", "&#39;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">", "&#064;": "@", "&nbsp;": " "] {
            out = out.replacingOccurrences(of: k, with: v)
        }
        // Numeric entities (&#x1f4cd; &#128205;)
        if let re = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);") {
            let ns = out as NSString
            var result = ""
            var last = 0
            for m in re.matches(in: out, range: NSRange(location: 0, length: ns.length)) {
                result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                let hex = ns.substring(with: m.range(at: 1)) == "x"
                let num = ns.substring(with: m.range(at: 2))
                if let code = UInt32(num, radix: hex ? 16 : 10), let scalar = Unicode.Scalar(code) {
                    result.unicodeScalars.append(scalar)
                }
                last = m.range.location + m.range.length
            }
            result += ns.substring(from: last)
            out = result
        }
        return out.replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func findDict(named key: String, in obj: Any, depth: Int = 0) -> [String: Any]? {
        guard depth < 12 else { return nil }
        if let d = obj as? [String: Any] {
            if let hit = d[key] as? [String: Any] { return hit }
            for v in d.values { if let hit = findDict(named: key, in: v, depth: depth + 1) { return hit } }
        } else if let a = obj as? [Any] {
            for v in a { if let hit = findDict(named: key, in: v, depth: depth + 1) { return hit } }
        }
        return nil
    }

    // MARK: Place names out of a caption (pure, tested)

    /// Most likely names first: the tagged location, 📍 lines, numbered lists, then @handles.
    static func candidates(from info: ReelInfo) -> [ReelCandidate] {
        var out: [ReelCandidate] = []
        if let tagged = info.taggedName, isBusinessName(tagged) {
            out.append(.init(name: tagged, source: .tagged, address: info.taggedAddress))
        }
        let caption = info.caption
        let lines = caption.components(separatedBy: .newlines)

        for line in lines {
            // "📍 Joe's Pizza – Carmine St" / "📍: Lucali, Brooklyn"
            for pin in ["📍", "📌"] where line.contains(pin) {
                for part in line.components(separatedBy: pin).dropFirst() {
                    // "📍 Joe's Pizza (West Village), Sal & Carmine, Scarr's": one pin, a comma list.
                    let pieces = splitList(part)
                    for (i, piece) in pieces.enumerated() {
                        guard let name = cleanName(piece) else { continue }
                        out.append(.init(name: name, source: .pinned,
                                         address: (i == 0 ? streetAddress(in: part) : nil) ?? neighbourhood(in: piece)))
                    }
                }
            }
            // "1. Joe's Pizza", "2) Scarr's - $4 slice", "#3 Lucali"
            if let r = line.range(of: #"^\s*(?:#?\d{1,2}[\.\)\:]|[-•▪︎●*]|\d{1,2}\s*[-–—])\s+"#, options: .regularExpression) {
                let rest = String(line[r.upperBound...])
                if let name = cleanName(rest) { out.append(.init(name: name, source: .listed, address: streetAddress(in: rest))) }
            }
        }
        // "at @lucali_bk" / "@scarrspizza" (skip the creator's own handle)
        if let re = try? NSRegularExpression(pattern: #"@([A-Za-z0-9._]{3,30})"#) {
            let ns = caption as NSString
            for m in re.matches(in: caption, range: NSRange(location: 0, length: ns.length)) {
                let handle = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: CharacterSet(charactersIn: "._"))
                if handle.lowercased() == info.author?.lowercased() { continue }
                if let name = nameFromHandle(handle) { out.append(.init(name: name, source: .handle)) }
            }
        }
        return dedupe(out)
    }

    /// "lucali_bk" → "lucali", "scarrspizza" → "scarrspizza", "joes.pizza.nyc" → "joes pizza".
    static func nameFromHandle(_ handle: String) -> String? {
        var words = handle.lowercased().components(separatedBy: CharacterSet(charactersIn: "._"))
            .filter { !$0.isEmpty }
        let noise: Set<String> = Set(["official", "eats", "the"]).union(City.handleNoiseWords)
        if words.count > 1 { words.removeAll { noise.contains($0) } }
        // "dhamakanyc" → "dhamaka"
        if words.count == 1, let w = words.first {
            for suffix in City.handleSuffixes where w.hasSuffix(suffix) && w.count >= suffix.count + 4 {
                words = [String(w.dropLast(suffix.count))]
                break
            }
        }
        let name = words.joined(separator: " ")
        guard name.count >= 3, !name.allSatisfy(\.isNumber) else { return nil }
        // Food-account handles aren't places.
        let notPlaces = ["foodie", "eater", "infatuation", "timeout", "tiktok", "instagram", "reels", "food", "eats"]
        if notPlaces.contains(where: { name.contains($0) }) && !name.contains("pizza") { return nil }
        return name
    }

    /// A place name, not a neighborhood or a city (TikTok's tag is often "West Village").
    static func isBusinessName(_ s: String) -> Bool {
        let lower = s.lowercased().trimmingCharacters(in: .whitespaces)
        if ImportParser.neighbourhoods.contains(lower) { return false }
        return !City.cityNames.contains(lower) && cleanName(s) != nil
    }

    /// "Joe's Pizza (7 Carmine St, New York)" → "7 Carmine St". Only real street numbers.
    static func streetAddress(in s: String) -> String? {
        guard let r = s.range(of: #"\b\d{1,5}[A-Za-z]?\s+(?:[NSEW]\.?\s+)?[A-Z0-9][A-Za-z0-9']*(?:\s+[A-Z][A-Za-z']*){0,3}\s+(?:St|Street|Ave|Avenue|Blvd|Pl|Place|Rd|Road|Dr|Way|Sq|Square|Ln|Broadway|Bowery)\b\.?"#,
                              options: .regularExpression) else { return nil }
        return String(s[r])
    }

    /// "Joe's Pizza (West Village, etc.)" → "West Village": helps pick the right branch.
    static func neighbourhood(in s: String) -> String? {
        guard let open = s.firstIndex(of: "(") else { return nil }
        let inside = s[s.index(after: open)...].prefix { $0 != ")" && $0 != "," }
        let t = inside.trimmingCharacters(in: .whitespaces)
        return ImportParser.neighbourhoods.contains(t.lowercased()) ? t : nil
    }

    /// Splits "A (x), B (y), C" on commas that sit outside parentheses. A single name with an
    /// address after its comma ("Kiki's, 130 Division St") stays one piece.
    static func splitList(_ s: String) -> [String] {
        var parts: [String] = [], cur = "", depth = 0
        for ch in s {
            if ch == "(" { depth += 1 } else if ch == ")" { depth = max(0, depth - 1) }
            if (ch == "," || ch == "\n") && depth == 0 { parts.append(cur); cur = "" } else { cur.append(ch) }
        }
        parts.append(cur)
        // Stop at the first piece that's an address / city, not another name.
        var out: [String] = []
        for p in parts {
            let t = p.trimmingCharacters(in: .whitespaces)
            if t.first?.isNumber == true || !isBusinessName(t) && out.count > 0 { break }
            out.append(p)
        }
        return out.isEmpty ? [s] : out
    }

    /// Trims a caption fragment down to something that looks like a business name.
    static func cleanName(_ raw: String) -> String? {
        var s = String(raw.drop { ($0.isWhitespace || $0.isPunctuation || $0.isSymbol || $0 == "\u{FE0F}") && $0 != "#" })
        if s.hasPrefix("#") { return nil }   // a hashtag, not a name
        let fluff = ["link in bio", "follow for", "save this", "comment below", "tag a friend", "full list"]
        if fluff.contains(where: { s.lowercased().contains($0) }) { return nil }
        // Cut at the first separator that starts a description / address / price.
        for sep in [" - ", " – ", " — ", " | ", ": ", " (", ",", " $", " #", "!", "\u{2022}", " in ", " on "] {
            if let r = s.range(of: sep) { s = String(s[..<r.lowerBound]) }
        }
        s = s.unicodeScalars.filter { u in
            !(u.properties.isEmojiPresentation || (u.properties.isEmoji && u.value > 0x2000)
              || u.value == 0xFE0F || u.value == 0xFE0E || u.value == 0x200D)
        }
            .map(String.init).joined()
        s = s.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters.subtracting(CharacterSet(charactersIn: "'&"))))
        guard s.count >= 3, s.count <= 48 else { return nil }
        let words = s.split(separator: " ")
        guard words.count <= 6 else { return nil }
        let lower = s.lowercased()
        let generic: Set = ["link", "location", "here", "this place", "spot"]
        if generic.contains(lower) || City.cityNames.contains(lower) { return nil }
        return s
    }

    private static func dedupe(_ list: [ReelCandidate]) -> [ReelCandidate] {
        var seen = Set<String>()
        var out: [ReelCandidate] = []
        for c in list.sorted(by: { $0.source.rawValue < $1.source.rawValue }) {
            let k = Place.normalize(c.name)
            guard !k.isEmpty, !seen.contains(k) else { continue }
            seen.insert(k)
            out.append(c)
            if out.count >= 12 { break }
        }
        return out
    }

    // MARK: On-device Apple Intelligence (optional, nothing leaves the phone)

    /// Names the on-device model reads from the caption. Only names that actually appear in
    /// the caption are kept, so it can't invent a place.
    static func modelCandidates(caption: String) async -> [ReelCandidate] {
        #if canImport(FoundationModels)
        guard caption.count >= 8, SystemLanguageModel.default.availability == .available else { return [] }
        do {
            let session = LanguageModelSession(instructions: """
                You read social media captions about \(City.name) food and drink. \
                List only the names of specific restaurants, bars, cafes, bakeries or shops mentioned. \
                Do not list neighborhoods, dishes, cities or people. If none are named, return an empty list.
                """)
            let response = try await session.respond(to: "Caption:\n\(caption.prefix(1500))", generating: ReelPlaceNames.self)
            return keepGrounded(response.content.names, in: caption).map { .init(name: $0, source: .model) }
        } catch {
            return []
        }
        #else
        return []
        #endif
    }

    /// Model output filtered to names whose words really occur in the caption.
    static func keepGrounded(_ names: [String], in caption: String) -> [String] {
        let hay = Place.normalize(caption)
        return names.compactMap { cleanName($0) ?? nil }
            .filter { let n = Place.normalize($0); return n.count >= 3 && hay.contains(n) }
    }

    /// Caption rules first, then the model's extras, deduped.
    static func allCandidates(from info: ReelInfo, modelTimeout: Duration = .seconds(4)) async -> [ReelCandidate] {
        let rules = candidates(from: info)
        let caption = info.caption
        // The on-device model is a bonus: never wait on it longer than a few seconds.
        let model: [ReelCandidate] = await withTaskGroup(of: [ReelCandidate]?.self) { group in
            group.addTask { await modelCandidates(caption: caption) }
            group.addTask { try? await Task.sleep(for: modelTimeout); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? []
        }
        return dedupe(rules + model)
    }

    // MARK: Matching on the map

    /// Finds each candidate in the city. A handle only counts when the place's name lines up with it.
    @MainActor
    static func match(_ candidates: [ReelCandidate]) async -> [Place] {
        var found: [Place] = []
        for c in candidates.prefix(10) {
            guard let place = await find(c) else { continue }
            if found.contains(where: { $0.isSameSpot(name: place.name, latitude: place.latitude, longitude: place.longitude) }) { continue }
            found.append(place)
        }
        return found
    }

    @MainActor
    static func find(_ c: ReelCandidate) async -> Place? {
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = [c.name, c.address].compactMap { $0 }.joined(separator: " ")
        req.resultTypes = .pointOfInterest
        req.region = City.region
        let items = (try? await MKLocalSearch(request: req).start())?.mapItems ?? []
        let inNYC = items.filter { isNYC($0.location.coordinate) }
        let hit = inNYC.first { item in
            let name = item.name ?? ""
            if c.source == .handle {
                let h = Place.normalize(c.name), n = Place.normalize(name)
                return !n.isEmpty && (n == h || h.hasPrefix(n) || n.hasPrefix(h))
            }
            return ImportParser.namesMatch(c.name, name)
        }
        return hit.map { PlaceLookup.place(from: $0) }
    }

    /// Free-text search for the "type the name" box: top in-city results.
    @MainActor
    static func search(_ text: String) async -> [Place] {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { return [] }
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = q
        req.resultTypes = .pointOfInterest
        req.region = City.region
        let items = (try? await MKLocalSearch(request: req).start())?.mapItems ?? []
        return items.filter { isNYC($0.location.coordinate) }.prefix(6).map { PlaceLookup.place(from: $0) }
    }

    static func isNYC(_ l: CLLocationCoordinate2D) -> Bool {
        City.contains(l)
    }
}

#if canImport(FoundationModels)
@Generable
struct ReelPlaceNames {
    @Guide(description: "Names of specific restaurants, bars, cafes, bakeries or shops named in the caption")
    var names: [String]
}
#endif

/// Follows a redirect only if it stays on https TikTok/Instagram.
private final class SameSiteRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let url = request.url, url.scheme == "https", ReelImport.platform(of: url) != nil else { return nil }
        return request
    }
}
