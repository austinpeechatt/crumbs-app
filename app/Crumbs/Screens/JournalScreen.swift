import SwiftUI

/// Letterboxd Diary, for places: grouped by month, day box, thumb, name, stars.
struct JournalScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaceStore.self) private var store
    @AppStorage("style.names") private var nameStyle: NameStyle = .serif

    var body: some View {
        NavigationStack {
            List {
                MapHero(title: "Journal",
                        subtitle: store.been.isEmpty ? "Your diary of places" : nil,
                        places: store.been)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                if store.been.isEmpty {
                    VStack(spacing: 10) {
                        Text("Places you've been show up here by date, like a diary.")
                            .font(.system(size: 17, design: .serif).italic())
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("Log a spot") { model.add() }
                            .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else {
                    statsHeader
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    ForEach(store.journalSections, id: \.month) { section in
                        Section {
                            ForEach(section.places) { place in
                                Button { model.open(place) } label: {
                                    JournalRow(place: place, nameStyle: nameStyle)
                                }
                                .buttonStyle(.plain)
                                .swipeActions(edge: .trailing) {
                                    Button { model.edit(place) } label: { Label("Edit", systemImage: "pencil") }
                                        .tint(Theme.midnightRaised)
                                }
                            }
                        } header: {
                            Text(section.month.formatted(.dateTime.month(.wide).year()).uppercased())
                                .font(.footnote.weight(.semibold))
                                .tracking(1.6)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Journal")
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var statsHeader: some View {
        let cal = Calendar.current
        let thisMonth = store.been.filter { cal.isDate($0.journalDate, equalTo: Date(), toGranularity: .month) }.count
        let rated = store.been.compactMap(\.rating)
        let avg = rated.isEmpty ? nil : rated.reduce(0, +) / Double(rated.count)
        return HStack(spacing: 0) {
            Stat(value: "\(store.been.count)", label: "spots")
            Divider().frame(height: 28)
            Stat(value: "\(thisMonth)", label: "this month")
            Divider().frame(height: 28)
            Stat(value: avg.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "–", label: "avg rating")
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
    }
}

private struct Stat: View {
    var value: String
    var label: String
    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.weight(.bold).monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct JournalRow: View {
    var place: Place
    var nameStyle: NameStyle

    var body: some View {
        HStack(spacing: 14) {
            Text("\(Calendar.current.component(.day, from: place.journalDate))")
                .font(.system(size: 22, weight: .light, design: .default).monospacedDigit())
                .frame(width: 48, height: 48)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.35), lineWidth: 1))
                .foregroundStyle(.secondary)
            PlaceThumb(place: place, size: 52)
            VStack(alignment: .leading, spacing: 5) {
                Text(place.name)
                    .font(.placeName(18, nameStyle))
                    .lineLimit(1)
                HStack(spacing: 8) {
                    StarsDisplay(value: place.rating, size: 12)
                    if place.favorite {
                        Image(systemName: "heart.fill").font(.system(size: 11)).foregroundStyle(Theme.tomato)
                    }
                    PriceDotsDisplay(tier: place.price)
                    if !place.notes.isEmpty {
                        Image(systemName: "text.alignleft").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    if place.rating == nil && place.price == nil {
                        Text(place.category.label).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
