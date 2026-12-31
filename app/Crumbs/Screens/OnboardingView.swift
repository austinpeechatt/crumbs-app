import SwiftUI

/// First-launch welcome: shown once, only to someone with an empty map.
/// Three calm pages: what Crumbs is, how spots get in, and bringing a saved list.
enum Onboarding {
    static let seenKey = "onboarding.seen"
    static let forceArg = "-CrumbsOnboarding"

    /// The one rule for whether the welcome appears.
    /// - `-CrumbsOnboarding` forces it (screenshots).
    /// - Never under tests, or any other `-Crumbs…` screenshot/fixture argument.
    /// - Never over the recovery screen (an unreadable store also looks "empty").
    /// - Otherwise: only when it hasn't been seen AND there are no spots yet.
    static func shouldShow(arguments: [String], environment: [String: String],
                           placeCount: Int, readOnly: Bool, seen: Bool) -> Bool {
        if arguments.contains(forceArg) { return true }
        if environment["XCTestConfigurationFilePath"] != nil { return false }
        if arguments.contains(where: { $0.hasPrefix("-Crumbs") }) { return false }
        return !seen && !readOnly && placeCount == 0
    }

    /// `-CrumbsOnboarding 3` opens on page 3 (for screenshots). Pages are 1-based.
    static func startPage(arguments: [String], pageCount: Int = 3) -> Int {
        guard let i = arguments.firstIndex(of: forceArg), i + 1 < arguments.count,
              let n = Int(arguments[i + 1]) else { return 0 }
        return max(0, min(pageCount - 1, n - 1))
    }
}

/// Hooks the welcome onto the root view: `.onboarding()`.
struct OnboardingGate: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(PlaceStore.self) private var store
    @State private var showing = false
    @State private var importAfter = false
    @State private var checked = false

    func body(content: Content) -> some View {
        content
            .task {
                guard !checked else { return }
                checked = true
                let info = ProcessInfo.processInfo
                let defaults = UserDefaults.standard
                // Someone who already has spots never needs the welcome, even if they later clear them.
                if store.places.count > 0 && !store.readOnly { defaults.set(true, forKey: Onboarding.seenKey) }
                showing = Onboarding.shouldShow(arguments: DebugArgs.all, environment: info.environment,
                                                placeCount: store.places.count, readOnly: store.readOnly,
                                                seen: defaults.bool(forKey: Onboarding.seenKey))
            }
            .fullScreenCover(isPresented: $showing, onDismiss: {
                if importAfter { importAfter = false; model.present(.importList) }
            }) {
                OnboardingView(startPage: Onboarding.startPage(arguments: DebugArgs.all)) { wantsImport in
                    if !DebugArgs.all.contains(Onboarding.forceArg) {
                        UserDefaults.standard.set(true, forKey: Onboarding.seenKey)
                    }
                    importAfter = wantsImport
                    showing = false
                }
            }
    }
}

extension View {
    func onboarding() -> some View { modifier(OnboardingGate()) }
}

struct OnboardingView: View {
    var startPage = 0
    /// true = "Import my saved places", false = "Start fresh" / Skip.
    var finish: (Bool) -> Void
    @State private var page = 0
    private let pageCount = 3

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if page < pageCount - 1 {
                    Button("Skip") { finish(false) }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 44)
            .padding(.horizontal, 22)

            TabView(selection: $page) {
                welcome.tag(0)
                adding.tag(1)
                bringList.tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.spring(duration: 0.4), value: page)

            footer
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
        }
        .background(Theme.background.ignoresSafeArea())
        .onAppear { page = startPage }
    }

    // MARK: Pages

    private var welcome: some View {
        OnboardingPage {
            Image("Wordmark-Pin")
                .resizable().scaledToFit().frame(width: 78, height: 78)
                .padding(.bottom, 8)
        } title: {
            "Your own map\nof \(City.shortName) spots"
        } body: {
            "Crumbs fills up with the places you've been and the ones you want to try. Rate them, jot a note, and see your city take shape."
        } extra: {
            VStack(alignment: .leading, spacing: 14) {
                OnboardingPoint(symbol: "lock.fill", text: "Private to you. No account, no followers, nothing to compare.")
                OnboardingPoint(symbol: "iphone", text: "Your spots live on this phone, plus your own iCloud if you turn on backup.")
                OnboardingPoint(symbol: "magnifyingglass", text: "To find places and show ratings, Crumbs looks them up by name in Apple Maps and Google. Nobody else sees your list.")
            }
        }
    }

    private var adding: some View {
        OnboardingPage {
            HStack(alignment: .bottom, spacing: 10) {
                OnboardingPin(color: Theme.been(rating: 3), icon: .white, symbol: "cup.and.saucer.fill")
                OnboardingPin(color: Theme.been(rating: 5), icon: .white, symbol: "fork.knife")
                    .offset(y: -12)
                OnboardingPin(color: Theme.want, icon: Theme.wantIcon, symbol: "wineglass.fill")
            }
            .padding(.top, 12)
            .padding(.bottom, 8)
        } title: {
            "Adding a spot"
        } body: {
            "Mark it Been and give it stars, or save it to Want to go for later."
        } extra: {
            VStack(alignment: .leading, spacing: 14) {
                OnboardingPoint(symbol: "plus.circle.fill", text: "Tap + at the bottom and search any place.")
                OnboardingPoint(symbol: "square.and.arrow.up", text: "In Google Maps or Apple Maps, tap Share, then Crumbs.")
                OnboardingPoint(symbol: "play.rectangle.fill", text: "Saw it on TikTok or Instagram? Share the reel to Crumbs the same way.")
            }
        }
    }

    private var bringList: some View {
        OnboardingPage {
            Image(systemName: "square.stack.3d.down.right.fill")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(Theme.tomato)
                .frame(width: 84, height: 84)
                .background(Circle().fill(Theme.tomato.opacity(0.12)))
                .padding(.bottom, 8)
        } title: {
            "Bring your\nsaved list"
        } body: {
            "Already saved spots in Google Maps or Apple Maps? Screenshot the list and Crumbs reads the names on this phone. You check everything before it's added."
        } extra: {
            OnboardingPoint(symbol: "icloud", text: "Tip: turn on iCloud backup in Settings (the gear on the map) so your map survives a new phone.")
        }
    }

    // MARK: Footer

    @ViewBuilder private var footer: some View {
        VStack(spacing: 14) {
            HStack(spacing: 7) {
                ForEach(0..<pageCount, id: \.self) { i in
                    Capsule()
                        .fill(i == page ? Theme.tomato : Color.secondary.opacity(0.3))
                        .frame(width: i == page ? 20 : 7, height: 7)
                }
            }
            .animation(.spring(duration: 0.3), value: page)
            .padding(.bottom, 6)

            if page < pageCount - 1 {
                OnboardingButton(title: "Next", prominent: true) {
                    withAnimation(.spring(duration: 0.4)) { page += 1 }
                }
                // Keeps the button stack the same height on every page.
                OnboardingButton(title: " ", prominent: false) {}.hidden()
            } else {
                OnboardingButton(title: "Import my saved places", prominent: true) { finish(true) }
                OnboardingButton(title: "Start fresh", prominent: false) { finish(false) }
            }
        }
    }
}

private struct OnboardingPage<Art: View, Extra: View>: View {
    var art: Art
    var title: String
    var message: String
    var extra: Extra

    init(@ViewBuilder art: () -> Art, title: () -> String, body: () -> String,
         @ViewBuilder extra: () -> Extra) {
        self.art = art()
        self.title = title()
        self.message = body()
        self.extra = extra()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                art
                Text(title)
                    .font(.system(size: 34, weight: .bold, design: .serif))
                    .fixedSize(horizontal: false, vertical: true)
                Text(message)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                extra
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
                    .padding(.top, 6)
            }
            .padding(.horizontal, 26)
            .padding(.top, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

private struct OnboardingPin: View {
    var color: Color
    var icon: Color
    var symbol: String
    private let w: CGFloat = 46

    var body: some View {
        ZStack(alignment: .top) {
            PinShape()
                .fill(color)
                .overlay(PinShape().stroke(Color.white.opacity(0.8), lineWidth: 1.5))
                .frame(width: w, height: w * 1.32)
                .shadow(color: .black.opacity(0.22), radius: 4, y: 3)
            Image(systemName: symbol)
                .font(.system(size: w * 0.4, weight: .bold))
                .foregroundStyle(icon)
                .frame(width: w, height: w)
        }
        .accessibilityHidden(true)
    }
}

private struct OnboardingPoint: View {
    var symbol: String
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.tomato)
                .frame(width: 24)
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct OnboardingButton: View {
    var title: String
    var prominent: Bool
    var action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .foregroundStyle(prominent ? Color.white : Theme.tomato)
                .background(Capsule().fill(prominent ? Theme.tomato : Color.clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
