import SwiftUI
import MapKit

/// Beli-style header: a light, label-free street map that fades into the page,
/// optionally with dots for your spots. Always the light map (it's the "paper" look),
/// cached so it only renders once per place/size.
struct MapHeader: View {
    var center: CLLocationCoordinate2D
    var meters: CLLocationDistance = 900
    var dots: [MapDot] = []
    var height: CGFloat = 200
    /// Draw a bitten-pin marker at the center (place headers).
    var showsPin = false
    @Environment(\.colorScheme) private var scheme
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Color(hex: "#F3F1EC")
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: height)
                        .clipped()
                        .transition(.opacity)
                }
                if showsPin {
                    PinMarker()
                        .frame(width: 30, height: 40)
                        .offset(y: -height / 2 + 20)
                }
                // Fade into the page so the header has no hard edge.
                LinearGradient(colors: [Theme.background.opacity(0), Theme.background.opacity(scheme == .dark ? 1 : 0.95)],
                               startPoint: .init(x: 0.5, y: 0.35), endPoint: .bottom)
            }
            .task(id: key(width: geo.size.width)) {
                let k = key(width: geo.size.width)
                if let cached = MapHeaderCache.image(for: k) { image = cached; return }
                let img = await MapHeaderCache.render(center: center, meters: meters, dots: dots,
                                                      size: CGSize(width: geo.size.width, height: height), key: k)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.25)) { image = img }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private func key(width: CGFloat) -> String {
        let d = dots.map { String(format: "%.4f%.4f%d", $0.coordinate.latitude, $0.coordinate.longitude, $0.kind.rawValue) }.joined()
        return String(format: "%.5f_%.5f_%.0f_%.0f_%.0f_", center.latitude, center.longitude, meters, width, height) + String(d.hashValue)
    }
}

struct MapDot: Hashable {
    enum Kind: Int { case been, want }
    var coordinate: CLLocationCoordinate2D
    var kind: Kind

    static func == (a: MapDot, b: MapDot) -> Bool {
        a.coordinate.latitude == b.coordinate.latitude && a.coordinate.longitude == b.coordinate.longitude && a.kind == b.kind
    }
    func hash(into h: inout Hasher) { h.combine(coordinate.latitude); h.combine(coordinate.longitude); h.combine(kind) }
}

/// The app-icon pin (bitten teardrop) as a small marker.
struct PinMarker: View {
    var body: some View {
        ZStack(alignment: .top) {
            PinShape().fill(Theme.tomato)
                .overlay(PinShape().stroke(.white, lineWidth: 2))
                .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
            Circle().fill(Theme.cream).frame(width: 11, height: 11).padding(.top, 9.5)
        }
    }
}

@MainActor
enum MapHeaderCache {
    /// Bounded: about 40 MB of headers, oldest dropped first.
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 40_000_000
        return c
    }()

    static func image(for key: String) -> UIImage? { cache.object(forKey: key as NSString) }

    static func render(center: CLLocationCoordinate2D, meters: CLLocationDistance, dots: [MapDot],
                       size: CGSize, key: String) async -> UIImage? {
        guard size.width > 10 else { return nil }
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: center, latitudinalMeters: meters * Double(size.height / size.width), longitudinalMeters: meters)
        options.size = size
        options.traitCollection = UITraitCollection(traitsFrom: [UITraitCollection(userInterfaceStyle: .light), UITraitCollection(displayScale: 3)])
        let config = MKStandardMapConfiguration(emphasisStyle: .muted)
        config.pointOfInterestFilter = .excludingAll
        config.showsTraffic = false
        options.preferredConfiguration = config
        guard let snap = try? await MKMapSnapshotter(options: options).start() else { return nil }
        let img = UIGraphicsImageRenderer(size: size).image { _ in
            snap.image.draw(at: .zero)
            for dot in dots {
                let p = snap.point(for: dot.coordinate)
                guard p.x > -10, p.y > -10, p.x < size.width + 10, p.y < size.height + 10 else { continue }
                let r: CGFloat = 5
                UIColor.white.setFill()
                UIBezierPath(ovalIn: CGRect(x: p.x - r - 2, y: p.y - r - 2, width: (r + 2) * 2, height: (r + 2) * 2)).fill()
                (dot.kind == .been ? UIColor(hex: "#E8503A") : UIColor(hex: "#1E2533")).setFill()
                UIBezierPath(ovalIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)).fill()
            }
        }
        let cost = Int(img.size.width * img.size.height * img.scale * img.scale * 4)
        cache.setObject(img, forKey: key as NSString, cost: cost)
        return img
    }
}

extension Array where Element == Place {
    /// Center + span (meters) that frames these places, falling back to City.emptyMapFocus.
    func framing(fallback: CLLocationCoordinate2D = City.emptyMapFocus) -> (CLLocationCoordinate2D, CLLocationDistance) {
        guard !isEmpty else { return (fallback, 2600) }
        let lats = map(\.latitude), lons = map(\.longitude)
        let c = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2)
        let a = CLLocation(latitude: lats.min()!, longitude: lons.min()!)
        let b = CLLocation(latitude: lats.max()!, longitude: lons.max()!)
        return (c, Swift.min(14_000, Swift.max(2_200, a.distance(from: b) * 1.25)))
    }

    var dots: [MapDot] { map { MapDot(coordinate: $0.coordinate, kind: $0.status == .been ? .been : .want) } }
}
