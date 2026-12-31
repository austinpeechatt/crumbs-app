import SwiftUI

/// The "What's new" notes, keyed by build (`CFBundleVersion`), and when to show them.
/// Someone updating sees a build's notes once, on its first launch; a brand-new install
/// (nothing logged yet) never does.
enum WhatsNew {
    struct Item: Hashable {
        let symbol: String
        let text: String
    }

    /// At most five short lines per build. When you ship a new build, raise
    /// CURRENT_PROJECT_VERSION in project.yml and add that build's lines at the top, e.g.
    ///
    ///     3: [Item(symbol: "sparkles", text: "Spots now show how far away they are.")],
    ///
    /// Anyone updating sees them once on first launch, plus any of their notes your Mac
    /// marked shipped in that build (tools/notes.sh done <id> <build>).
    static let notes: [Int: [Item]] = [
        2: [
            Item(symbol: "location.fill",
                 text: "Tap Add and the spots right around you show up first. One tap to log where you're standing."),
            Item(symbol: "wineglass.fill",
                 text: "New categories: Cocktail bar, Dive bar, Nightclub, Museum and Clothing. Dessert now covers bakeries too."),
            Item(symbol: "clock.arrow.circlepath",
                 text: "Version history: tap the version at the bottom of Settings to see every update."),
            Item(symbol: "exclamationmark.icloud.fill",
                 text: "The map warns you if your spots aren't backed up, or if backups stop working."),
            Item(symbol: "list.bullet.rectangle",
                 text: "Price and date sit at the top when you log a spot. Settings moved top left, filters top right, All / Been / Want above the location arrow."),
        ],
    ]

    static let lastSeenKey = "whatsNew.lastSeenBuild"

    /// This install's build number, or 0 if it can't be read.
    static var currentBuild: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
    }

    /// Most lines shown when builds were skipped.
    static let maxItems = 6

    /// Every build's notes after `lastSeen` up to `current`, newest first. A nil `lastSeen`
    /// (an install from before this screen existed) gets this build's notes only.
    static func items(since lastSeen: Int?, upTo current: Int, in notes: [Int: [Item]] = notes) -> [Item] {
        let from = lastSeen ?? (current - 1)
        let builds = notes.keys.filter { $0 > from && $0 <= current }.sorted(by: >)
        return Array(builds.flatMap { notes[$0] ?? [] }.prefix(maxItems))
    }

    /// Your notes that were marked shipped in a build you haven't seen yet. `shipped` is
    /// whatever the Mac wrote ("4", "build 4"): its number is the build.
    static func shippedNotes(_ all: [Note], since lastSeen: Int?, upTo current: Int) -> [Note] {
        let from = lastSeen ?? (current - 1)
        return all.filter { note in
            guard let b = shippedBuild(note.shipped) else { return false }
            return b > from && b <= current
        }
        .sorted { $0.updated > $1.updated }
    }

    static func shippedBuild(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        return Int(raw.filter(\.isNumber).prefix(6))
    }

    enum Decision: Equatable { case show, markSeenQuietly, nothing }

    /// A new install (nothing logged, never saw a build) just records the build. Someone
    /// updating sees it once, if there's anything to say.
    static func decide(current: Int, lastSeen: Int?, hasData: Bool, hasContent: Bool) -> Decision {
        guard current > 0 else { return .nothing }
        if let lastSeen, lastSeen >= current { return .nothing }
        if lastSeen == nil && !hasData { return .markSeenQuietly }
        return hasContent ? .show : .markSeenQuietly
    }
}

struct WhatsNewSheet: View {
    let items: [WhatsNew.Item]
    let shipped: [Note]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("What's new")
                            .font(.system(size: 34, weight: .bold, design: .serif))
                            .accessibilityAddTraits(.isHeader)
                        Text("In this version of Crumbs (build \(WhatsNew.currentBuild)).")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if !items.isEmpty {
                        card {
                            ForEach(items, id: \.self) { item in
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Image(systemName: item.symbol)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(Theme.tomato)
                                        .frame(minWidth: 26)
                                        .accessibilityHidden(true)
                                    Text(item.text)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    if !shipped.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("FROM YOUR NOTES")
                                .font(.caption.weight(.semibold)).tracking(1.2).foregroundStyle(.secondary)
                            card {
                                ForEach(shipped) { note in
                                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(Theme.googleGreen)
                                            .frame(minWidth: 26)
                                            .accessibilityHidden(true)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(note.title).lineLimit(2)
                                            if let reply = note.reply, !reply.isEmpty {
                                                Text(reply)
                                                    .font(.system(size: 14, design: .serif).italic())
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                    .accessibilityElement(children: .combine)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 40)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            Button { dismiss() } label: {
                Text("Done").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.tomato)
            .padding(.horizontal, 22)
            .padding(.bottom, 12)
        }
        .background(Theme.background)
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 16, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.hairline))
    }
}
