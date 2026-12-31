import Foundation

/// What we could read out of a shared Google Maps / Apple Maps link.
struct ParsedLink: Equatable, Sendable {
    var name: String?
    var address: String?
    var latitude: Double?
    var longitude: Double?
    var url: URL?

    var hasCoordinate: Bool { latitude != nil && longitude != nil }
}

/// Pure parsing: no network. Short links (maps.app.goo.gl) are expanded first by `ShortLinkResolver`.
enum ShareLinkParser {
    /// Pull the first http(s) URL and any leading text (often the place name) out of shared text.
    static func split(_ text: String) -> (hint: String?, url: URL?) {
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let range = NSRange(text.startIndex..., in: text)
        let match = detector?.firstMatch(in: text, range: range)
        let url = match?.url
        var hint: String?
        if let match, let r = Range(match.range, in: text) {
            let before = text[..<r.lowerBound]
            hint = before.split(whereSeparator: \.isNewline).first.map(String.init)?
                .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "·-–—|:")))
        } else {
            hint = text.split(whereSeparator: \.isNewline).first.map(String.init)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if hint?.isEmpty == true { hint = nil }
        return (hint, url)
    }

    static func isShortLink(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "maps.app.goo.gl" || host == "goo.gl" || host.hasSuffix("app.goo.gl") || host == "g.co"
            || host == "maps.apple" || host.hasSuffix(".maps.apple")
    }

    static func parse(_ url: URL) -> ParsedLink {
        var out = ParsedLink(url: url)
        guard let host = url.host?.lowercased() else { return out }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        // Form-style links use "+" for spaces, which URLComponents leaves alone.
        let query = Dictionary((comps?.queryItems ?? []).compactMap { item in
            item.value.map { (item.name, $0.replacingOccurrences(of: "+", with: " ").trimmingCharacters(in: .whitespaces)) }
        }, uniquingKeysWith: { a, _ in a })

        let isApple = host == "apple.com" || host.hasSuffix(".apple.com") || host == "maps.apple" || host.hasSuffix(".maps.apple")
        // google.com, maps.google.co.uk, www.google.de … but not google.evil.com
        let isGoogle = host.range(of: #"(^|\.)google\.(com|[a-z]{2}|co\.[a-z]{2}|com\.[a-z]{2})$"#, options: .regularExpression) != nil
        if isApple {
            out.name = query["name"] ?? query["q"]
            out.address = query["address"]
            if let ll = query["coordinate"] ?? query["ll"] ?? query["sll"], let c = coordinate(ll) {
                out.latitude = c.0; out.longitude = c.1
            }
            return out
        }

        if isGoogle {
            let path = url.path
            // /maps/place/<Name>/@lat,lng,17z/data=...!3dLAT!4dLNG
            if let r = path.range(of: "/place/") {
                let rest = path[r.upperBound...]
                if let seg = rest.split(separator: "/").first {
                    let raw = String(seg).replacingOccurrences(of: "+", with: " ")
                    out.name = raw.removingPercentEncoding ?? raw
                }
            }
            let full = url.absoluteString
            if let lat = number(after: "!3d", in: full), let lng = number(after: "!4d", in: full) {
                if valid(lat, lng) { out.latitude = lat; out.longitude = lng }
            } else if let at = full.range(of: "/@") {
                let tail = full[at.upperBound...]
                let parts = tail.split(separator: ",")
                if parts.count >= 2, let a = Double(parts[0]), let b = Double(parts[1]), valid(a, b) {
                    out.latitude = a; out.longitude = b
                }
            }
            if let q = query["q"] ?? query["query"] {
                if let c = coordinate(q) {
                    if !out.hasCoordinate { out.latitude = c.0; out.longitude = c.1 }
                } else if out.name == nil {
                    // "Gotham Burger Social Club, 131 Essex St, New York, NY 10002"
                    let pieces = q.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                    out.name = pieces.first
                    if pieces.count > 1 { out.address = pieces[1] }
                }
            }
        }
        return out
    }

    /// A real spot on Earth (a crafted link can say 95,250, which MapKit can't frame).
    static func valid(_ lat: Double, _ lon: Double) -> Bool {
        lat.isFinite && lon.isFinite && (-90...90).contains(lat) && (-180...180).contains(lon)
    }

    private static func coordinate(_ s: String) -> (Double, Double)? {
        let parts = s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let a = Double(parts[0]), let b = Double(parts[1]),
              (-90...90).contains(a), (-180...180).contains(b) else { return nil }
        return (a, b)
    }

    private static func number(after marker: String, in s: String) -> Double? {
        guard let r = s.range(of: marker, options: .backwards) else { return nil }
        let tail = s[r.upperBound...]
        let num = tail.prefix { $0.isNumber || $0 == "." || $0 == "-" }
        return Double(num)
    }
}

/// Google sometimes bounces through consent.google.com?continue=<real url>.
func unwrapConsent(_ url: URL) -> URL {
    guard url.host?.contains("consent.") == true,
          let cont = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "continue" })?.value,
          let real = URL(string: cont) else { return url }
    return real
}

/// Follows a short link's redirects to the full maps URL (no API key needed).
enum ShortLinkResolver {
    static func expand(_ url: URL) async -> URL {
        // A plain (non-browser) client gets a straight redirect; a mobile-browser identity
        // sometimes gets an HTML page instead.
        guard url.scheme == "https" || url.scheme == "http", isMapsHost(url) else { return url }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.httpMethod = "GET"
        request.setValue("curl/8.7.1", forHTTPHeaderField: "User-Agent")
        do {
            let (bytes, response) = try await session.bytes(for: request)
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count >= 1_000_000 { break }   // the share sheet has little memory to spare
            }
            let final = unwrapConsent(response.url ?? url)
            if final != url && !ShareLinkParser.isShortLink(final) { return final }
            // Still on the short link: dig the real maps URL out of the page.
            if let html = String(data: data.prefix(400_000), encoding: .utf8), let found = firstMapsURL(in: html) {
                return found
            }
            return final
        } catch {
            return url
        }
    }

    /// No cookies kept between shares; redirects only to Google / Apple map hosts over https.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 15   // whole fetch, not just each quiet gap
        return URLSession(configuration: config, delegate: MapsRedirects(), delegateQueue: nil)
    }()

    /// Google / Apple hosts a maps link may live on (exact names or their subdomains).
    static func isMapsHost(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        let roots = ["google.com", "goo.gl", "g.co", "apple.com", "maps.apple", "googleusercontent.com"]
        return roots.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    static func firstMapsURL(in html: String) -> URL? {
        let patterns = [#"https://www\.google\.com/maps/place/[^"'\s<>\\]+"#,
                        #"https://maps\.google\.com/\?[^"'\s<>\\]+"#,
                        #"https://maps\.apple\.com/[^"'\s<>\\]+"#]
        for p in patterns {
            if let r = html.range(of: p, options: .regularExpression) {
                let raw = String(html[r]).replacingOccurrences(of: "&amp;", with: "&")
                if let u = URL(string: raw) { return u }
            }
        }
        return nil
    }
}

/// Follows a short link's redirects only to https Google / Apple map hosts.
private final class MapsRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let url = request.url, url.scheme == "https", ShortLinkResolver.isMapsHost(url) else { return nil }
        return request
    }
}
