import SwiftUI

/// Tap a pin → this. Photo, Google rating, your log, and directions.
struct PlaceDetailSheet: View {
    let placeID: UUID
    @Environment(AppModel.self) private var model
    @Environment(PlaceStore.self) private var store
    @Environment(LocationManager.self) private var location
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("style.names") private var nameStyle: NameStyle = .serif
    @State private var image: UIImage?
    @State private var confirmDelete = false
    @State private var showCard = DebugArgs.has("-CrumbsShareCard")

    var body: some View {
        if let place = store.place(id: placeID) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if image != nil { hero(place) }
                    VStack(alignment: .leading, spacing: 16) {
                        if image == nil { categoryChip(place).padding(.top, 22) }
                        titleBlock(place)
                        directions(place)
                        if place.status == .been {
                            yourLog(place)
                        } else {
                            wantBlock(place)
                        }
                        if !place.notes.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("NOTES").font(.caption.weight(.semibold)).tracking(1.2).foregroundStyle(.secondary)
                                Text(place.notes).font(.body)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                        }
                        footer(place)
                    }
                    .padding(.horizontal, 18)
                }
                .padding(.bottom, 30)
            }
            .background(Theme.background)
            .task(id: place.google?.placeId ?? "") {
                // Only a real photo earns the hero spot; no photo = clean title-first card.
                image = GooglePlaces.cachedPhoto(for: place.google)
                if image == nil, let g = place.google, let photo = await GooglePlaces.photo(for: g) {
                    withAnimation { image = photo }
                }
            }
            .sheet(isPresented: $showCard) { ShareCardSheet(place: place) }
            .confirmationDialog("Delete \(place.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    model.present(nil)
                    model.deleteWithUndo(place)
                }
            } message: {
                Text("This removes the pin and your notes.")
            }
        } else {
            ContentUnavailableView("Spot deleted", systemImage: "mappin.slash")
        }
    }

    private func hero(_ place: Place) -> some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Rectangle().fill(Color.secondary.opacity(0.15))
                }
            }
            .frame(height: 190)
            .frame(maxWidth: .infinity)
            .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .center, endPoint: .bottom)
            categoryChip(place).padding(14)
        }
        .frame(height: 190)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 0, bottomTrailingRadius: 0))
    }

    private func categoryChip(_ place: Place) -> some View {
        HStack(spacing: 6) {
            Image(systemName: place.category.symbol)
            Text(place.status == .been ? place.category.label : "\(place.category.label) · Want to go")
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(place.status == .been ? Color.white : Theme.wantIcon)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Capsule().fill(Theme.pinColor(place)))
    }

    private func titleBlock(_ place: Place) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(place.name)
                    .font(.placeName(30, nameStyle))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button { showCard = true } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("Share a card")
                .padding(.trailing, 6)
                Button {
                    store.patch(place.id) { $0.favorite.toggle(); $0.updatedAt = Date() }
                    Haptics.tap()
                } label: {
                    Image(systemName: place.favorite ? "heart.fill" : "heart")
                        .font(.title2)
                        .foregroundStyle(place.favorite ? Theme.tomato : .secondary)
                        .symbolEffect(.bounce, value: place.favorite)
                }
                .accessibilityLabel(place.favorite ? "Remove favorite" : "Favorite")
            }
            HStack(spacing: 8) {
                if !place.address.isEmpty {
                    Text(place.address).lineLimit(1)
                }
                if let d = DistanceText.format(location.distance(to: place)) {
                    Text("·")
                    Text(d)
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            if place.google != nil {
                Button { openURL(Directions.googleListing(place)) } label: {
                    HStack(spacing: 8) {
                        GoogleBadge(info: place.google)
                        if let tier = place.google?.priceLevel {
                            Text("· \(tier.dollars)").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Image(systemName: "arrow.up.right").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens reviews in Google Maps")
            } else {
                Button { openURL(Directions.googleListing(place)) } label: {
                    Label(GooglePlaces.isConfigured && Enricher.isDue(place) ? "Looking up Google reviews…" : "See reviews on Google",
                          systemImage: "arrow.up.right")
                        .font(.subheadline)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func directions(_ place: Place) -> some View {
        HStack(spacing: 10) {
            DirectionButton(title: "Apple Maps", systemImage: "map.fill") { openURL(Directions.appleMaps(place)) }
            DirectionButton(title: "Google Maps", systemImage: "location.north.line.fill") { openURL(Directions.googleMaps(place)) }
        }
    }

    private func yourLog(_ place: Place) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("YOUR LOG").font(.caption.weight(.semibold)).tracking(1.2).foregroundStyle(.secondary)
                Spacer()
                if let d = place.visitedAt {
                    Text("Went \(d.formatted(.dateTime.month(.abbreviated).day().year()))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .center) {
                if place.rating != nil {
                    StarsDisplay(value: place.rating, size: 22)
                } else {
                    Text("Not rated").foregroundStyle(.secondary)
                }
                Spacer()
                if let p = place.price {
                    HStack(spacing: 6) {
                        Circle().fill(Theme.price(p)).frame(width: 14, height: 14)
                        Text(p.label).font(.subheadline.weight(.medium))
                    }
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
        .contentShape(Rectangle())
        .onTapGesture { edit(place) }
    }

    private func wantBlock(_ place: Place) -> some View {
        Button {
            model.markBeen(place)
        } label: {
            Label("I went here", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.tomato)
        .buttonBorderShape(.roundedRectangle(radius: 16))
    }

    private func footer(_ place: Place) -> some View {
        HStack {
            Button { edit(place) } label: { Label("Edit", systemImage: "pencil") }
            Spacer()
            Button { showCard = true } label: { Label("Share card", systemImage: "square.and.arrow.up") }
            Spacer()
            Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
        }
        .font(.subheadline.weight(.medium))
        .padding(.top, 4)
    }

    private func edit(_ place: Place) {
        model.edit(place)
    }
}

struct DirectionButton: View {
    var title: String
    var systemImage: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.hairline))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Directions")
    }
}
