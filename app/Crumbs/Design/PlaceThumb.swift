import SwiftUI

/// Square thumb: Google photo or a map snapshot.
struct PlaceThumb: View {
    var place: Place
    var size: CGFloat = 52
    @Environment(\.colorScheme) private var scheme
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.12))
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: place.category.symbol).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.hairline))
        .task(id: "\(place.id)-\(place.google?.placeId ?? "")-\(scheme == .dark)") {
            image = Thumbnails.cached(for: place, dark: scheme == .dark)
            if image == nil { image = await Thumbnails.load(for: place, dark: scheme == .dark) }
        }
    }
}
