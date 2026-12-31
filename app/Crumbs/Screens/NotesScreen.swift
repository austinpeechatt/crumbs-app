import SwiftUI

/// Notes tab: jot down ideas, edits and bugs. They sync to the iCloud folder, where you can
/// read them on your Mac (`tools/notes.sh`) and write a reply that shows under the note.
struct NotesScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(NotesStore.self) private var notes
    @Environment(Backup.self) private var backup
    @State private var filter: Filter = .open
    @State private var editing: Note?
    @State private var creating = false

    enum Filter: String, CaseIterable { case open = "Open", done = "Done", all = "All" }

    private var shown: [Note] {
        notes.sorted.filter {
            switch filter {
            case .open: !$0.done
            case .done: $0.done
            case .all: true
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Show", selection: $filter) {
                        ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                if !backup.isOn && !model.isSampleData {
                    Section {
                        Button {
                            model.present(.settings)
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Choose your iCloud folder").font(.subheadline.weight(.semibold))
                                    Text("Notes stay on this phone until a backup folder is picked in Settings.")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "icloud.slash").foregroundStyle(Theme.tomato)
                            }
                        }
                        .tint(.primary)
                    }
                }

                Section {
                    if shown.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: filter == .done ? "checkmark.seal" : "square.and.pencil")
                                .font(.system(size: 30)).foregroundStyle(.secondary)
                            Text(filter == .done ? "Nothing marked done yet" : "No open notes")
                                .font(.system(size: 18, weight: .semibold, design: .serif))
                            Text("Spot a bug or want something changed? Tap New note.")
                                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 30)
                        .listRowBackground(Color.clear)
                    }
                    ForEach(shown) { note in
                        Button { editing = note } label: { NoteRow(note: note) }
                            .tint(.primary)
                            .contextMenu {
                                ShareLink(item: NoteShare.text(for: note)) {
                                    Label("Share note", systemImage: "square.and.arrow.up")
                                }
                            }
                            .swipeActions(edge: .leading) {
                                Button(note.done ? "Reopen" : "Done") {
                                    notes.setDone(note.id, !note.done)
                                    Task { await notes.sync(folder: backup.folderURL()) }
                                }
                                .tint(note.done ? .orange : .green)
                            }
                            .swipeActions(edge: .trailing) {
                                Button("Delete", role: .destructive) {
                                    notes.delete(note)
                                    Task { await notes.sync(folder: backup.folderURL()) }
                                }
                            }
                    }
                } footer: {
                    if let error = notes.syncError {
                        Text(error)
                    } else if let last = notes.lastSync {
                        Text("Synced \(last.formatted(.relative(presentation: .named)))")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Notes")
            .refreshable { await notes.sync(folder: backup.folderURL()) }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { creating = true } label: { Label("New note", systemImage: "square.and.pencil") }
                }
                // Notes only sync to your own iCloud: this shares the open ones as text (Messages, Mail…).
                ToolbarItem(placement: .topBarLeading) {
                    let open = notes.sorted.filter { !$0.done }
                    ShareLink(item: NoteShare.text(for: open)) {
                        Label("Share open notes", systemImage: "square.and.arrow.up")
                    }
                    .disabled(open.isEmpty)
                }
            }
            .sheet(isPresented: $creating) { NoteEditor(note: nil) }
            .sheet(item: $editing) { NoteEditor(note: $0) }
            .task { await notes.sync(folder: backup.folderURL()) }
        }
    }
}

struct NoteRow: View {
    var note: Note

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Label(note.kind.label, systemImage: note.kind.symbol)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(kindColor.opacity(0.16)))
                    .foregroundStyle(kindColor)
                if note.done {
                    Label(note.shipped.map { "Done · build \($0)" } ?? "Done", systemImage: "checkmark")
                        .font(.caption2.weight(.bold)).foregroundStyle(.green)
                }
                Spacer()
                Text(note.created.formatted(.dateTime.month(.abbreviated).day()))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(note.title)
                .font(.body.weight(.medium))
                .strikethrough(note.done, color: .secondary)
                .foregroundStyle(note.done ? .secondary : .primary)
                .lineLimit(3)
            if let reply = note.reply {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "arrowshape.turn.up.left.fill").font(.caption2)
                    Text(reply).font(.footnote)
                }
                .foregroundStyle(Theme.tomato)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private var kindColor: Color {
        switch note.kind {
        case .note: .blue
        case .edit: .orange
        case .bug: Theme.tomato
        }
    }
}

struct NoteEditor: View {
    @Environment(NotesStore.self) private var notes
    @Environment(Backup.self) private var backup
    @Environment(\.dismiss) private var dismiss
    let original: Note?
    @State private var text: String
    @State private var kind: Note.Kind
    @FocusState private var focused: Bool

    init(note: Note?) {
        original = note
        _text = State(initialValue: note?.body ?? "")
        _kind = State(initialValue: note?.kind ?? .note)
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Kind", selection: $kind) {
                    ForEach(Note.Kind.allCases, id: \.self) { Label($0.label, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.segmented)

                ZStack(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(placeholder)
                            .font(.system(size: 17, design: .serif).italic())
                            .foregroundStyle(.secondary)
                            .padding(.top, 8).padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $text)
                        .focused($focused)
                        .scrollContentBackground(.hidden)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))

                if let reply = original?.reply {
                    Label(reply, systemImage: "arrowshape.turn.up.left.fill")
                        .font(.footnote).foregroundStyle(Theme.tomato)
                }
            }
            .padding(16)
            .background(Theme.background)
            .navigationTitle(original == nil ? "New note" : "Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.fontWeight(.bold).disabled(trimmed.isEmpty)
                }
                ToolbarItem(placement: .bottomBar) {
                    ShareLink(item: NoteShare.text(for: [Note(body: trimmed, kind: kind)])) {
                        Label("Share note", systemImage: "square.and.arrow.up")
                            .labelStyle(.titleAndIcon)
                    }
                    .disabled(trimmed.isEmpty)
                }
            }
            .onAppear { if original == nil { focused = true } }
        }
        .interactiveDismissDisabled(text != (original?.body ?? ""))
    }

    private var placeholder: String {
        switch kind {
        case .note: "An idea for Crumbs…"
        case .edit: "What should change? e.g. make the stars bigger"
        case .bug: "What happened, and what did you expect?"
        }
    }

    private func save() {
        guard notes.saveText(id: original?.id, body: trimmed, kind: kind) else { return }
        Haptics.success()
        let folder = backup.folderURL()
        Task { await notes.sync(folder: folder) }
        dismiss()
    }
}
