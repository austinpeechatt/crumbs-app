import SwiftUI

/// Settings › Version: every build's "What's new" lines, newest first, plus the notes each
/// build fixed. Read-only; never changes what the update screen shows.
struct VersionHistoryView: View {
    @Environment(NotesStore.self) private var notesStore

    private var builds: [Int] { WhatsNew.notes.keys.sorted(by: >) }

    var body: some View {
        List {
            ForEach(builds, id: \.self) { build in
                Section {
                    ForEach(WhatsNew.notes[build] ?? [], id: \.self) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Image(systemName: item.symbol)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Theme.tomato)
                                .frame(minWidth: 26)
                                .accessibilityHidden(true)
                            Text(item.text).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 2)
                    }
                    ForEach(fixedNotes(in: build)) { note in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Theme.googleGreen)
                                .frame(minWidth: 26)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(note.title).lineLimit(2)
                                Text("From your notes")
                                    .font(.system(size: 13, design: .serif).italic())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                } header: {
                    HStack {
                        Text("Build \(build)")
                        if build == WhatsNew.currentBuild {
                            Text("· this version").foregroundStyle(Theme.tomato)
                        }
                    }
                }
            }
        }
        .navigationTitle("Version history")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func fixedNotes(in build: Int) -> [Note] {
        notesStore.notes
            .filter { WhatsNew.shippedBuild($0.shipped) == build }
            .sorted { $0.updated > $1.updated }
    }
}
