import Foundation

/// Plain-text versions of notes, for sharing through the share sheet (Messages, Mail,
/// a GitHub issue…). Notes sync only to the user's OWN iCloud folder, so sharing is how
/// feedback reaches anyone else. Sync is untouched by this.
enum NoteShare {

    /// One note: "Crumbs bug: <body>" plus the build, so the reader knows which version it was.
    static func text(for note: Note, build: String? = NoteShare.build) -> String {
        var out = "Crumbs \(note.kind.label.lowercased()): \(note.body.trimmingCharacters(in: .whitespacesAndNewlines))"
        if let build { out += "\n\n(Crumbs build \(build))" }
        return out
    }

    /// Several notes as a numbered list. Empty when there's nothing to send.
    static func text(for notes: [Note], build: String? = NoteShare.build) -> String {
        let items = notes.filter { !$0.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !items.isEmpty else { return "" }
        if items.count == 1 { return text(for: items[0], build: build) }
        var lines = ["Crumbs feedback (\(items.count) notes):", ""]
        for (i, n) in items.enumerated() {
            lines.append("\(i + 1). [\(n.kind.label)] \(n.body.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        if let build { lines += ["", "(Crumbs build \(build))"] }
        return lines.joined(separator: "\n")
    }

    static var build: String? {
        guard let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else { return nil }
        return "\(v) (\(b))"
    }
}
