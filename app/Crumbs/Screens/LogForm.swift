import SwiftUI

/// Standalone sheet version (editing an existing spot).
struct LogSheet: View {
    var draft: Place
    var isNew: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            LogForm(draft: draft, isNew: isNew, showsCancel: true) { dismiss() }
        }
    }
}

/// Letterboxd's "Watched / Like / Watchlist" row + "I Watched…" sheet, for places.
struct LogForm: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaceStore.self) private var store
    @AppStorage("style.names") private var nameStyle: NameStyle = .serif
    @State private var place: Place
    @State private var confirmDiscard = false
    @State private var saveError = false
    private let original: Place
    let isNew: Bool
    /// Show a Cancel button (the edit sheet). In the add flow, Back already cancels.
    var showsCancel = false
    var onDone: () -> Void
    @FocusState private var notesFocused: Bool

    init(draft: Place, isNew: Bool, showsCancel: Bool = false, onDone: @escaping () -> Void) {
        var d = draft
        if d.status == .been && d.visitedAt == nil { d.visitedAt = Date() }
        _place = State(initialValue: d)
        original = d
        self.isNew = isNew
        self.showsCancel = showsCancel
        self.onDone = onDone
    }

    private var isDirty: Bool { place != original }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                PlaceHeader(place: $place, nameStyle: nameStyle)
                LogFields(place: $place, notesFocus: $notesFocused)
                    .padding(.horizontal, 16)
            }
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .navigationTitle(isNew ? (place.status == .been ? "I went to…" : "Save for later") : "Edit")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(isDirty)
        .onChange(of: isDirty, initial: true) { _, dirty in model.editDirty = dirty && !isNew }
        .onDisappear { model.editDirty = false }
        .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { onDone() }
            Button("Keep editing", role: .cancel) {}
        }
        .alert("Couldn't save", isPresented: $saveError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your spots are locked until the problem on the main screen is sorted. Nothing was lost.")
        }
        .toolbar {
            if showsCancel {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if place != original { confirmDiscard = true } else { onDone() }
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .fontWeight(.bold)
                    .tint(Theme.tomato)
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { notesFocused = false }
            }
        }
    }

    // MARK: Save

    private func save() {
        // New spots are inserted whole; edits apply only the form's fields onto the
        // current stored copy, so Google info that arrived meanwhile isn't wiped.
        let ok = isNew && store.place(id: place.id) == nil ? store.upsert(place) : store.applyEdits(from: place)
        guard ok else { saveError = true; return }
        if let saved = store.place(id: place.id) { Enricher.enrich(saved, in: store) }
        Haptics.success()
        model.show(isNew ? (place.status == .been ? "Logged \(place.name)" : "Saved \(place.name)") : "Updated")
        onDone()
    }
}
