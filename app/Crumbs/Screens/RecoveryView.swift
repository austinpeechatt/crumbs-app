import SwiftUI

/// Shown when your saved spots couldn't be read. Nothing saves (and nothing is backed up)
/// until you pick one of these. Every option keeps a copy of what was there before.
struct RecoveryView: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaceStore.self) private var store
    @Environment(Backup.self) private var backup
    @State private var picking = false
    @State private var working = false
    @State private var status: String?
    @State private var confirmKeepGoing = false

    private var unreadableCopy: URL? {
        let files = (try? FileManager.default.contentsOfDirectory(at: SharedStorage.root, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.lastPathComponent.hasPrefix("places-unreadable-") }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }.first
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label {
                        Text(store.loadProblem ?? "Some of your saved spots couldn't be read.")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    Text("Nothing will be saved or backed up until you choose below, so nothing more can be lost.")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section("Get your spots back") {
                    if backup.isOn {
                        Button { Task { await restoreFromBackup() } } label: {
                            Label("Restore from iCloud backup", systemImage: "icloud.and.arrow.down")
                        }
                    } else {
                        Button { picking = true } label: {
                            Label("Choose your iCloud backup folder", systemImage: "folder")
                        }
                    }
                    if let copy = unreadableCopy {
                        ShareLink(item: copy) {
                            Label("Save the unreadable copy (for later)", systemImage: "square.and.arrow.up")
                        }
                    }
                }

                Section {
                    Button(role: .destructive) { confirmKeepGoing = true } label: {
                        Label("Keep going with the \(store.places.count) that loaded", systemImage: "arrow.right.circle")
                    }
                } footer: {
                    Text("Your iCloud backup is copied into Crumbs › History first, so this can still be undone later.")
                }

                if working {
                    HStack { ProgressView(); Text("Working…").foregroundStyle(.secondary) }
                }
                if let status {
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Your spots need attention")
            .navigationBarTitleDisplayMode(.inline)
            .disabled(working)
            .confirmationDialog("Keep going without the missing spots?", isPresented: $confirmKeepGoing, titleVisibility: .visible) {
                Button("Keep going", role: .destructive) {
                    Task {
                        working = true
                        await backup.preserveCurrent(reason: "keep-going")
                        store.acceptLoadedAsIs()
                        working = false
                        model.present(nil)
                    }
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
                guard case .success(let url) = result, let folder = backup.prepare(folder: url) else { return }
                Task {
                    working = true
                    defer { working = false }
                    switch await backup.readBackup(in: folder) {
                    case .found(let file) where !file.places.isEmpty:
                        backup.commit(folder, knownCount: file.places.count)
                        finish(with: file)
                    case .found, .missing:
                        status = "That folder has no Crumbs backup. Pick the folder you used before."
                    case .unreadable:
                        status = "Couldn't reach iCloud. Check your connection and try again."
                    }
                }
            }
        }
    }

    private func restoreFromBackup() async {
        working = true
        defer { working = false }
        switch await backup.readBackup() {
        case .found(let file) where !file.places.isEmpty:
            await backup.preserveCurrent(reason: "restore")
            finish(with: file)
        case .found, .missing:
            status = "No backup file in your folder yet. You can keep going with what loaded."
        case .unreadable:
            status = "Couldn't reach iCloud. Check your connection and try again."
        }
    }

    private func finish(with file: BackupFile) {
        // Combine: keeps anything that did load, adds everything from the backup.
        let r = store.merge(file.places)
        guard r.saved else {
            status = "Couldn't save the restored spots on this phone. Nothing changed. Try again."
            return
        }
        model.present(nil)
        model.show("Restored: \(r.added) spots added from your backup")
    }
}
