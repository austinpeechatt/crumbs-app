import SwiftUI

/// The logging fields, shared by the in-app log and the share sheet.
/// Order (build 6): price + date row on top, then Been / Favorite / Want → rating → notes.
struct LogFields: View {
    @Binding var place: Place
    var notesFocus: FocusState<Bool>.Binding
    /// Share sheet: false until Been or Want is tapped, so nothing is filed by accident.
    var statusChosen = true
    var onPickStatus: () -> Void = {}

    var body: some View {
        VStack(spacing: 14) {
            DetailsRow(place: $place)

            StatusRow(place: $place, chosen: statusChosen, onPick: onPickStatus)

            if statusChosen && place.status == .been {
                RatingCard(rating: $place.rating)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            NotesCard(text: $place.notes, status: place.status, focus: notesFocus)
        }
        .animation(.spring(duration: 0.35), value: place.status)
    }
}

// MARK: - Status

struct StatusRow: View {
    @Binding var place: Place
    var chosen = true
    var onPick: () -> Void = {}

    var body: some View {
        HStack(spacing: 0) {
            StatusButton(title: "Been", on: "checkmark", isOn: chosen && place.status == .been, tint: Theme.tomato) {
                place.status = .been
                if place.visitedAt == nil { place.visitedAt = Date() }
                onPick()
            }
            StatusButton(title: "Favorite", on: "heart.fill", off: "heart", isOn: place.favorite, tint: Theme.tomato) {
                place.favorite.toggle()
            }
            StatusButton(title: "Want to go", on: "bookmark.fill", off: "bookmark", isOn: chosen && place.status == .want, tint: Theme.want, iconOn: Theme.wantIcon) {
                place.status = .want
                onPick()
            }
        }
        .padding(.vertical, 16)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
    }
}

struct StatusButton: View {
    var title: String
    var on: String
    var off: String?
    var isOn: Bool
    var tint: Color
    var iconOn: Color = .white
    var action: () -> Void

    var body: some View {
        Button {
            withAnimation(.spring(duration: 0.3, bounce: 0.35)) { action() }
            Haptics.tap()
        } label: {
            VStack(spacing: 9) {
                ZStack {
                    Circle()
                        .fill(isOn ? tint : Color.clear)
                        .overlay(Circle().strokeBorder(isOn ? tint : Color.secondary.opacity(0.35), lineWidth: 1.5))
                    Image(systemName: isOn ? on : (off ?? on))
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(isOn ? iconOn : Color.secondary)
                        .symbolEffect(.bounce, value: isOn)
                }
                .frame(width: 58, height: 58)
                .scaleEffect(isOn ? 1.04 : 1)
                Text(title.uppercased())
                    .font(.system(size: 11, weight: isOn ? .bold : .medium))
                    .tracking(1.1)
                    .foregroundStyle(isOn ? Color.primary : Color.secondary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Rating

struct RatingCard: View {
    @Binding var rating: Double?

    var body: some View {
        VStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("How was it?")
                    .font(.system(size: 21, weight: .semibold, design: .serif))
                Spacer()
                Text(rating.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "–")
                    .font(.system(size: 32, weight: .bold, design: .serif).monospacedDigit())
                    .foregroundStyle(rating == nil ? Color.secondary.opacity(0.5) : Color.primary)
                    .contentTransition(.numericText(value: rating ?? 0))
                    .animation(.snappy, value: rating)
                if rating != nil {
                    Text("/ 5").font(.system(size: 14, weight: .medium, design: .serif)).foregroundStyle(.secondary)
                }
            }
            StarRatingPicker(value: $rating, size: 46, spacing: 10)
                .frame(maxWidth: .infinity)
            Text(rating == nil ? "Tap or slide across the stars. Half stars work." : caption)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
    }

    private var caption: String {
        switch rating ?? 0 {
        case 4.5...: "Top tier. Tell everyone."
        case 3.5..<4.5: "Really good. Would go back."
        case 2.5..<3.5: "Solid. Nothing crazy."
        case 1.5..<2.5: "Not worth the trip."
        default: "Never again."
        }
    }
}

// MARK: - Notes

struct NotesCard: View {
    @Binding var text: String
    var status: PlaceStatus
    var focus: FocusState<Bool>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("NOTES")
                .font(.system(size: 11, weight: .bold)).tracking(1.4)
                .foregroundStyle(.secondary)
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text(status == .been ? "What did you get? Who'd you go with? Worth the hype?" : "Who told you about it? What should you order?")
                        .font(.system(size: 17, design: .serif).italic())
                        .foregroundStyle(.secondary.opacity(0.8))
                        .allowsHitTesting(false)
                }
                TextField("", text: $text, axis: .vertical)
                    .font(.system(size: 17))
                    .lineLimit(6...16)
                    .focused(focus)
                    .accessibilityLabel("Notes")
            }
            .frame(minHeight: 150, alignment: .topLeading)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Tapping empty card space starts typing. The catcher sits BEHIND the text field,
        // so double-tap / long-press inside the text still get the system Copy / Select All menu.
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card)
                .onTapGesture { focus.wrappedValue = true }
        }
    }
}

// MARK: - Details (small): date + price

struct DetailsRow: View {
    @Binding var place: Place

    var body: some View {
        HStack(spacing: 10) {
            if place.status == .been {
                HStack(spacing: 6) {
                    Image(systemName: "calendar").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    DatePicker("Date", selection: Binding(get: { place.visitedAt ?? Date() }, set: { place.visitedAt = $0 }),
                               in: ...Date(), displayedComponents: .date)
                        .labelsHidden()
                        .scaleEffect(0.92, anchor: .leading)
                        .frame(height: 30)
                }
                .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 6)
                .background(Capsule().fill(Theme.card))
            }
            Spacer(minLength: 0)
            PriceDotsCompact(value: $place.price, googleHint: place.google?.priceLevel)
        }
    }
}

/// Three small, quiet price dots. Google's level shows as a dashed ring until you pick.
struct PriceDotsCompact: View {
    @Binding var value: PriceTier?
    var googleHint: PriceTier?

    var body: some View {
        HStack(spacing: 6) {
            ForEach(PriceTier.allCases) { tier in
                let selected = value == tier
                Button {
                    value = selected ? nil : tier
                    Haptics.tap()
                } label: {
                    Text(tier.dollars)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(selected ? Color.black.opacity(0.72) : Color.secondary)
                        .frame(width: 40, height: 30)
                        .background(Capsule().fill(selected ? Theme.price(tier) : Theme.price(tier).opacity(0.16)))
                        .overlay {
                            if googleHint == tier && value == nil {
                                Capsule().strokeBorder(Theme.price(tier), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tier.label + (googleHint == tier ? ", Google's estimate" : ""))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(5)
        .background(Capsule().fill(Theme.card))
        .animation(.spring(duration: 0.25), value: value)
    }
}

// MARK: - Place header (map + name)

struct PlaceHeader: View {
    @Binding var place: Place
    var nameStyle: NameStyle = .serif

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            MapHeader(center: place.coordinate, meters: 800, height: 210, showsPin: true)
            VStack(alignment: .leading, spacing: 6) {
                Menu {
                    Picker("Category", selection: $place.category) {
                        ForEach(PlaceCategory.allCases) { c in Label(c.label, systemImage: c.symbol).tag(c) }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: place.category.symbol)
                        Text(place.category.label.uppercased()).tracking(1)
                        Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                    }
                    .font(.system(size: 11, weight: .bold))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(Theme.card.opacity(0.92)))
                    .foregroundStyle(.primary)
                }
                .accessibilityLabel("Category: \(place.category.label)")
                Text(place.name)
                    .font(.placeName(30, nameStyle))
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                if !place.address.isEmpty {
                    Text(place.address).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 4)
        }
    }
}
