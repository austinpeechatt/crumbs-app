import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaceStore.self) private var store
    @Environment(Backup.self) private var backup
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var model = model
        TabView(selection: Binding(
            get: { model.tab },
            set: { new in
                // The (+) tab is a button: it opens the add sheet and never stays selected.
                if new == .add { model.add() } else { model.tab = new }
            }
        )) {
            Tab("Map", systemImage: "map.fill", value: AppTab.map) {
                MapScreen()
            }
            Tab("Journal", systemImage: "book.closed.fill", value: AppTab.journal) {
                JournalScreen()
            }
            Tab("Add", systemImage: "plus.circle.fill", value: AppTab.add) {
                Color.clear
            }
            Tab("Want to go", systemImage: "bookmark.fill", value: AppTab.want) {
                WantScreen()
            }
            Tab("Notes", systemImage: "square.and.pencil", value: AppTab.notes) {
                NotesScreen()
            }
        }
        .sheet(item: $model.sheet) { route in
            switch route {
            case .add:
                AddSheet()
            case .detail(let id):
                PlaceDetailSheet(placeID: id)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            case .edit(let place, let isNew):
                LogSheet(draft: place, isNew: isNew)
            case .settings:
                SettingsSheet()
            case .importList:
                ImportSheet()
            case .surprise:
                SurpriseSheet()
            case .whatsNew(let items, let shipped):
                WhatsNewSheet(items: items, shipped: shipped)
            case .recovery:
                RecoveryView()
                    .interactiveDismissDisabled()
            }
        }
        .overlay(alignment: .bottom) { ToastView().padding(.bottom, 96) }
        .onboarding()   // first-launch welcome (OnboardingView.swift)
        // A save would shrink the backup a lot: ask before it overwrites. (Settings shows
        // the same question inline, so this only appears when no sheet is up.)
        .alert("Update your backup?", isPresented: Binding(get: { backup.heldShrink != nil && model.sheet == nil }, set: { _ in })) {
            Button("Update backup", role: .destructive) { Task { await backup.write(store.places, force: true) } }
            Button("Not now", role: .cancel) { backup.declineHold() }
        } message: {
            if let h = backup.heldShrink {
                Text("Your iCloud backup has \(h.backup) spots, but this phone now has \(h.now). Updating replaces the backup with \(h.now). Older daily copies stay in Crumbs › History either way.")
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                model.becameActive()
                model.location.start()
            } else if phase == .background {
                model.location.stop()
                // Don't let the last edit wait out the backup's 1.5 s pause after closing.
                let places = store.places
                Task {
                    let id = await UIApplication.shared.beginBackgroundTask(expirationHandler: nil)
                    await backup.flush(places)
                    await UIApplication.shared.endBackgroundTask(id)
                }
            }
        }
        .onOpenURL { url in
            // crumbs://add opens the add sheet (handy for a Shortcut or the Action Button).
            if url.host == "add" { model.add() }
        }
    }
}

struct ToastView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let toast = model.toast {
            HStack(spacing: 14) {
                Text(toast.message)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                if let title = toast.actionTitle {
                    Button(title) {
                        toast.action?()
                        withAnimation { model.toast = nil }
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.tomato)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.horizontal, 20)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: toast.id) {
                try? await Task.sleep(for: .seconds(toast.actionTitle == nil ? 2.4 : 4.5))
                withAnimation { if model.toast?.id == toast.id { model.toast = nil } }
            }
        }
    }
}
