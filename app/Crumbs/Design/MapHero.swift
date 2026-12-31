import SwiftUI

/// Top of the Journal / Want to go tabs: a light paper map of your spots (Lower East Side
/// when there are none yet) fading into the page, with a big serif title over it.
struct MapHero: View {
    var title: String
    var subtitle: String?
    var places: [Place]
    var height: CGFloat = 230

    var body: some View {
        let (center, meters) = places.framing()
        ZStack(alignment: .bottomLeading) {
            MapHeader(center: center, meters: meters, dots: places.dots, height: height)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 38, weight: .bold, design: .serif))
                    .foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 6)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
