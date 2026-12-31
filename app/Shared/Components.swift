import SwiftUI

// MARK: - Stars

/// Letterboxd-style half-star picker. Tap or drag across; drag to the far left to clear.
struct StarRatingPicker: View {
    @Binding var value: Double?
    var size: CGFloat = 40
    var spacing: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: spacing) {
                ForEach(0..<5, id: \.self) { i in
                    StarGlyph(fill: fill(for: i), size: size, color: Theme.starGold)
                }
            }
            .frame(width: geo.size.width, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { g in update(x: g.location.x) })
            .simultaneousGesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { g in
                        guard abs(g.translation.width) > abs(g.translation.height) * 1.2 else { return }
                        update(x: g.location.x)
                    }
            )
        }
        .frame(width: size * 5 + spacing * 4, height: size)
        .accessibilityElement()
        .accessibilityLabel("Rating")
        .accessibilityValue(value.map { "\($0.formatted()) stars" } ?? "Not rated")
        .accessibilityAdjustableAction { dir in
            let cur = value ?? 0
            value = Rating.snap(dir == .increment ? cur + 0.5 : cur - 0.5)
        }
    }

    private func fill(for i: Int) -> Double {
        guard let v = value else { return 0 }
        return max(0, min(1, v - Double(i)))
    }

    private func update(x: CGFloat) {
        let unit = size + spacing
        let raw = Double(x / unit)
        // Within each star, the left half = ½, the right half = full.
        let star = floor(raw)
        let frac = raw - star
        let within = min(1, frac * unit / size)
        let v = star + (within <= 0.5 ? 0.5 : 1.0)
        let new = x < size * 0.18 ? nil : Rating.snap(v)
        if new != value {
            value = new
            Haptics.tap()
        }
    }
}

struct StarGlyph: View {
    var fill: Double
    var size: CGFloat
    var color: Color

    var body: some View {
        ZStack {
            Image(systemName: "star.fill")
                .resizable().scaledToFit()
                .foregroundStyle(Color.secondary.opacity(0.22))
            Image(systemName: "star.fill")
                .resizable().scaledToFit()
                .foregroundStyle(color)
                .mask(alignment: .leading) {
                    Rectangle().frame(width: size * fill)
                }
        }
        .frame(width: size, height: size)
    }
}

/// Small read-only stars for rows.
struct StarsDisplay: View {
    var value: Double?
    var size: CGFloat = 12
    var color: Color = Theme.starGold

    var body: some View {
        if let value {
            HStack(spacing: 1.5) {
                ForEach(0..<Int(value), id: \.self) { _ in
                    Image(systemName: "star.fill").font(.system(size: size, weight: .bold))
                }
                if value - floor(value) >= 0.5 {
                    Text("½").font(.system(size: size + 1, weight: .bold))
                }
            }
            .foregroundStyle(color)
            .accessibilityLabel("\(value.formatted()) stars")
        }
    }
}

// MARK: - Price dots

/// Beli-style three soft circles. Google's price shows as a faint dashed ring hint.
struct PriceDotsPicker: View {
    @Binding var value: PriceTier?
    var googleHint: PriceTier?

    var body: some View {
        HStack(spacing: 0) {
            ForEach(PriceTier.allCases) { tier in
                Button {
                    value = value == tier ? nil : tier
                    Haptics.tap()
                } label: {
                    VStack(spacing: 8) {
                        ZStack {
                            Circle()
                                .fill(value == tier ? Theme.price(tier) : Theme.price(tier).opacity(0.22))
                                .frame(width: 58, height: 58)
                            if googleHint == tier && value == nil {
                                Circle()
                                    .strokeBorder(Theme.price(tier), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
                                    .frame(width: 70, height: 70)
                            }
                            Text(tier.dollars)
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(value == tier ? Color.black.opacity(0.7) : Color.secondary)
                        }
                        .frame(width: 72, height: 72)
                        .scaleEffect(value == tier ? 1.06 : 1)
                        Text(tier.label)
                            .font(.subheadline.weight(value == tier ? .semibold : .regular))
                            .foregroundStyle(value == tier ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tier.label)
                .accessibilityAddTraits(value == tier ? .isSelected : [])
            }
        }
        .animation(.spring(duration: 0.25), value: value)
    }
}

/// Tiny read-only price dots for rows: filled up to the tier.
struct PriceDotsDisplay: View {
    var tier: PriceTier?
    var size: CGFloat = 7

    var body: some View {
        if let tier {
            HStack(spacing: 3) {
                ForEach(PriceTier.allCases) { t in
                    Circle()
                        .fill(t.rawValue <= tier.rawValue ? Theme.price(tier) : Color.secondary.opacity(0.2))
                        .frame(width: size, height: size)
                }
            }
            .accessibilityLabel(tier.label)
        }
    }
}

// MARK: - Pins

struct PinShape: Shape {
    func path(in rect: CGRect) -> Path {
        // Teardrop: circle on top, point at the bottom.
        let w = rect.width
        let r = w / 2
        let cx = rect.midX
        let cy = rect.minY + r
        var p = Path()
        p.move(to: CGPoint(x: cx, y: rect.maxY))
        p.addCurve(to: CGPoint(x: cx - r, y: cy),
                   control1: CGPoint(x: cx - r * 0.28, y: rect.maxY - r * 0.42),
                   control2: CGPoint(x: cx - r, y: cy + r * 0.7))
        p.addArc(center: CGPoint(x: cx, y: cy), radius: r, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addCurve(to: CGPoint(x: cx, y: rect.maxY),
                   control1: CGPoint(x: cx + r, y: cy + r * 0.7),
                   control2: CGPoint(x: cx + r * 0.28, y: rect.maxY - r * 0.42))
        p.closeSubpath()
        return p
    }
}

struct PinView: View {
    var place: Place
    var selected: Bool = false

    var body: some View {
        let color = Theme.pinColor(place)
        let iconColor = place.status == .been ? Color.white : Theme.wantIcon
        let w: CGFloat = selected ? 40 : 30
        ZStack(alignment: .top) {
            PinShape()
                .fill(color)
                .overlay(PinShape().stroke(Color.white.opacity(place.status == .been ? 0.9 : 0.6), lineWidth: 1.5))
                .frame(width: w, height: w * 1.32)
                .shadow(color: .black.opacity(0.28), radius: 3, y: 2)
            Image(systemName: place.category.symbol)
                .font(.system(size: w * 0.42, weight: .bold))
                .foregroundStyle(iconColor)
                .frame(width: w, height: w)
            if place.favorite {
                Image(systemName: "heart.fill")
                    .font(.system(size: w * 0.3, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(3)
                    .background(Circle().fill(Theme.tomato))
                    .overlay(Circle().stroke(.white, lineWidth: 1))
                    .offset(x: w * 0.42, y: -w * 0.12)
            }
        }
        .frame(width: w, height: w * 1.32)
        .animation(.spring(duration: 0.3), value: selected)
    }
}

// MARK: - Chips

struct Chip: View {
    var label: String
    var systemImage: String?
    var selected: Bool
    var tint: Color = Theme.tomato
    var action: () -> Void

    var body: some View {
        Button(action: { action(); Haptics.tap() }) {
            HStack(spacing: 5) {
                if let systemImage { Image(systemName: systemImage).font(.caption.weight(.bold)) }
                Text(label).font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(Capsule().fill(selected ? tint : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Google rating badge: "4.6 ★ (2,341)".
struct GoogleBadge: View {
    var info: GoogleInfo?
    var compact = false

    var body: some View {
        if let info, let rating = info.rating {
            HStack(spacing: 5) {
                Text(rating.formatted(.number.precision(.fractionLength(1))))
                    .font(.system(size: compact ? 12 : 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, compact ? 5 : 7)
                    .padding(.vertical, compact ? 1.5 : 3)
                    .background(RoundedRectangle(cornerRadius: compact ? 4 : 6).fill(Theme.googleGreen))
                if let count = info.ratingCount {
                    Text(compact ? "(\(count.formatted(.number.notation(.compactName))))" : "(\(count.formatted()) on Google)")
                        .font(compact ? .caption : .subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Google \(rating.formatted()) from \(info.ratingCount ?? 0) reviews")
        }
    }
}

