import SwiftUI

/// Short step-by-step help under the import options. Each path folds open on tap.
struct ImportHelp: View {
    struct Guide: Identifiable {
        let id: String
        let symbol: String
        let title: String
        let steps: [String]
        var tip: String? = nil
    }

    static let guides: [Guide] = [
        Guide(id: "google", symbol: "map", title: "Screenshots from Google Maps", steps: [
            "Open Google Maps and tap You at the bottom, then Saved.",
            "Open a list, like Want to go or Favorites.",
            "Take a screenshot, scroll down, take another. Keep going to the end. Overlaps are fine.",
            "Come back here and tap Pick screenshots.",
        ]),
        Guide(id: "apple", symbol: "mappin.and.ellipse", title: "Screenshots from Apple Maps", steps: [
            "Open Apple Maps and swipe the search card all the way up.",
            "Tap Library, then open Places or one of your Guides.",
            "Screenshot the list, scrolling until you've got every spot.",
            "Come back here and tap Pick screenshots.",
        ]),
        Guide(id: "takeout", symbol: "doc.text", title: "Google Takeout (whole lists at once)", steps: [
            "In Safari, go to takeout.google.com and sign in.",
            "Tap Deselect all, then tick Saved (your lists) and, if you star places, Maps (your places).",
            "Tap Next step, then Create export. Google emails you a link, usually within minutes.",
            "Download it on this phone. In the Files app, tap the .zip to open it.",
            "Come back here, tap Google Takeout file, and pick a list's .csv (one per list) or Saved Places.json.",
        ], tip: "Takeout brings exact spots, so it matches better than screenshots."),
    ]

    @State private var open: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("How to")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 4)
            ForEach(Array(Self.guides.enumerated()), id: \.element.id) { index, guide in
                if index > 0 { Divider().padding(.leading, 50) }
                DisclosureGroup(isExpanded: Binding(
                    get: { open == guide.id },
                    set: { isOpen in withAnimation(.spring(duration: 0.3)) { open = isOpen ? guide.id : nil } }
                )) {
                    steps(guide)
                } label: {
                    Label {
                        Text(guide.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    } icon: {
                        Image(systemName: guide.symbol).foregroundStyle(Theme.tomato).frame(width: 24)
                    }
                }
                .tint(.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
    }

    private func steps(_ guide: Guide) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(guide.steps.enumerated()), id: \.offset) { n, step in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(n + 1)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.tomato)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Theme.tomato.opacity(0.12)))
                    Text(step)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let tip = guide.tip {
                Text(tip).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.top, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
