import SwiftUI
import MapKit

/// "Share my rating": a preview of a little card (map, name, stars, your note) and the
/// share button. The card is always the light paper look so it reads the same anywhere.
struct ShareCardSheet: View {
    let place: Place
    @Environment(\.dismiss) private var dismiss
    @State private var includeNote = false   // off every time: a note can be private
    @State private var map: UIImage?
    @State private var rendered: UIImage?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Group {
                        if let rendered {
                            Image(uiImage: rendered)
                                .resizable()
                                .scaledToFit()
                        } else {
                            RoundedRectangle(cornerRadius: 22).fill(Theme.card)
                                .aspectRatio(ShareCard.size.width / ShareCard.size.height, contentMode: .fit)
                                .overlay(ProgressView())
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
                    .padding(.horizontal, 36)
                    .accessibilityLabel("Card for \(place.name)")

                    if ShareCard.cardNote(place.notes) != nil {
                        Toggle("Include my note", isOn: $includeNote)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                            .padding(.horizontal, 20)
                    }
                }
                .padding(.top, 16)
                .padding(.bottom, 20)
            }
            .background(Theme.background)
            .safeAreaInset(edge: .bottom) {
                Group {
                    if let rendered {
                        let image = Image(uiImage: rendered)
                        ShareLink(item: image, preview: SharePreview(place.name, image: image)) {
                            Label("Share", systemImage: "square.and.arrow.up")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                    } else {
                        Button {} label: {
                            Label("Share", systemImage: "square.and.arrow.up")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .disabled(true)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.tomato)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
            .navigationTitle("Share")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .task {
                let size = CGSize(width: ShareCard.size.width, height: ShareCard.mapHeight)
                let key = String(format: "card_%.5f_%.5f", place.latitude, place.longitude)
                if let cached = MapHeaderCache.image(for: key) {
                    map = cached
                } else {
                    map = await MapHeaderCache.render(center: place.coordinate, meters: 800, dots: [], size: size, key: key)
                }
                render()
            }
            .onChange(of: includeNote) { _, _ in render() }
        }
    }

    private func render() {
        let renderer = ImageRenderer(content: ShareCard(place: place, map: map, includeNote: includeNote)
            .environment(\.colorScheme, .light))
        renderer.scale = 3
        rendered = renderer.uiImage
    }
}

/// The card itself: 4:5, rendered at 3x (1080 × 1350).
struct ShareCard: View {
    static let size = CGSize(width: 360, height: 450)
    static let mapHeight: CGFloat = 205
    var place: Place
    var map: UIImage?
    var includeNote: Bool

    private let paper = Color(hex: "#FBF6EE")
    private let ink = Color(hex: "#1E2533")

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottom) {
                Color(hex: "#F3F1EC")
                if let map {
                    Image(uiImage: map).resizable().scaledToFill()
                        .frame(width: Self.size.width, height: Self.mapHeight).clipped()
                }
                PinMarker().frame(width: 26, height: 35).offset(y: -Self.mapHeight / 2 + 18)
                LinearGradient(colors: [paper.opacity(0), paper], startPoint: .init(x: 0.5, y: 0.45), endPoint: .bottom)
            }
            .frame(width: Self.size.width, height: Self.mapHeight)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 5) {
                    Image(systemName: place.category.symbol)
                    Text(place.category.label.uppercased())
                    if place.favorite {
                        Image(systemName: "heart.fill").foregroundStyle(Theme.tomato)
                    }
                }
                .font(.system(size: 10, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(ink.opacity(0.55))

                Text(place.name)
                    .font(.system(size: 36, weight: .bold, design: .serif))
                    .foregroundStyle(ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .layoutPriority(1)

                if place.status == .been, let rating = place.rating {
                    HStack(alignment: .center, spacing: 10) {
                        StarsDisplay(value: rating, size: 24)
                        Text(rating.formatted(.number.precision(.fractionLength(rating.truncatingRemainder(dividingBy: 1) == 0 ? 0 : 1))))
                            .font(.system(size: 24, weight: .bold, design: .serif))
                            .foregroundStyle(ink)
                    }
                } else if place.status == .want {
                    Text("On my list")
                        .font(.system(size: 15, weight: .semibold, design: .serif).italic())
                        .foregroundStyle(Theme.tomato)
                }

                if includeNote, let note = Self.cardNote(place.notes) {
                    Text("\u{201C}\(note)\u{201D}")
                        .font(.system(size: 16, design: .serif).italic())
                        .foregroundStyle(ink.opacity(0.8))
                        .lineLimit(3)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 2)

            Spacer(minLength: 8)

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    if let tier = place.price {
                        Text(tier.dollars).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.price(tier))
                    }
                    Text(footerLine)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ink.opacity(0.5))
                        .lineLimit(1)
                }
                Spacer()
                HStack(spacing: 4) {
                    PinMarker().frame(width: 11, height: 15)
                    Text("Crumbs").font(.system(size: 14, weight: .bold, design: .serif)).foregroundStyle(ink)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(paper)
    }

    /// Your own words only: the automatic "Saw it on TikTok" line never goes on a card.
    static func cardNote(_ notes: String) -> String? {
        let kept = notes.components(separatedBy: "\n").filter { !ReelInfo.isSourceNote($0) }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return kept.isEmpty ? nil : kept
    }

    private var footerLine: String {
        var parts: [String] = []
        if !place.address.isEmpty { parts.append(place.address) }
        if place.status == .been, let d = place.visitedAt { parts.append(d.formatted(.dateTime.month(.abbreviated).year())) }
        return parts.joined(separator: " · ")
    }
}
