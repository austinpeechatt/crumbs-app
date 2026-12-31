import SwiftUI

struct SettingsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaceStore.self) private var store
    @Environment(Backup.self) private var backup
    @Environment(\.dismiss) private var dismiss
    @AppStorage("style.names") private var nameStyle: NameStyle = .serif
    @AppStorage("map.subway") private var showSubway = true
    @AppStorage("map.names") private var showNames = true
    @AppStorage("map.alwaysLight") private var alwaysLight = true

    @State private var picking = false
    /// Folder picked but not yet committed: nothing is written to it until a choice is made.
    @State private var pendingFolder: Backup.PendingFolder?
    @State private var pendingBackup: BackupFile?
    @State private var restoreCandidate: BackupFile?
    @State private var history: [(label: String, file: BackupFile)] = []
    @State private var showHistory = false
    @State private var historyPick: BackupFile?
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                backupSection

                Section {
                    Button { model.present(.importList) } label: {
                        Label("Import saved places", systemImage: "square.stack.3d.down.right")
                    }
                }
                Section("Map") {
                    if City.hasTransitLines && Subway.isAvailable {
                        Toggle("Subway lines", isOn: $showSubway)
                    }
                    Toggle("Spot names on the map", isOn: $showNames)
                    Toggle("Light map in dark mode", isOn: $alwaysLight)
                }

                Section("Look") {
                    Picker("Place names", selection: $nameStyle) {
                        ForEach(NameStyle.allCases) { s in
                            Text(s.label).font(.system(.body, design: s.design)).tag(s)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    LabeledContent("Google ratings", value: GooglePlaces.isConfigured ? "On" : "No key yet")
                    LabeledContent("Spots", value: "\(store.places.count) (\(store.been.count) been · \(store.want.count) want)")
                } footer: {
                    Text("Crumbs \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
                guard case .success(let url) = result, let folder = backup.prepare(folder: url) else { return }
                Task { await inspect(folder) }
            }
            .confirmationDialog("This folder already has a backup",
                                isPresented: Binding(get: { pendingBackup != nil }, set: { if !$0 { pendingBackup = nil; pendingFolder = nil } }),
                                titleVisibility: .visible) {
                if let file = pendingBackup, let folder = pendingFolder {
                    Button("Combine both (recommended)") { Task { await combine(file, folder) } }
                    Button("Use the backup's \(file.places.count) spots", role: .destructive) { Task { await useBackup(file, folder) } }
                    Button("Replace backup with this phone's \(store.places.count)", role: .destructive) { Task { await replaceBackup(folder) } }
                    Button("Cancel", role: .cancel) { pendingBackup = nil; pendingFolder = nil }
                }
            } message: {
                if let file = pendingBackup {
                    Text("It has \(file.places.count) spots from \(file.savedAt.formatted(date: .abbreviated, time: .shortened)). This phone has \(store.places.count). Nothing changes until you choose.")
                }
            }
            .alert("Restore this copy?", isPresented: Binding(get: { restoreCandidate != nil }, set: { if !$0 { restoreCandidate = nil } })) {
                Button("Restore", role: .destructive) {
                    if let file = restoreCandidate { Task { await restore(file) } }
                }
                Button("Cancel", role: .cancel) { restoreCandidate = nil }
            } message: {
                if let file = restoreCandidate {
                    Text("\(file.places.count) spots from \(file.savedAt.formatted(date: .abbreviated, time: .shortened)). This replaces the \(store.places.count) on this phone. Your current backup is saved to History first.")
                }
            }
            .sheet(isPresented: $showHistory, onDismiss: {
                // Present the confirm only after the list has fully closed.
                if let pick = historyPick { restoreCandidate = pick; historyPick = nil }
            }) {
                historySheet
            }
        }
    }

    // MARK: Sections

    @ViewBuilder
    private var backupSection: some View {
        Section {
            if let folder = backup.folderName {
                LabeledContent("Folder", value: folder)
                if let last = backup.lastBackup {
                    LabeledContent("Last backup", value: last.formatted(.relative(presentation: .named)))
                }
                if let h = backup.heldShrink {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Backup paused: it has \(h.backup) spots, this phone has \(h.now).")
                            .font(.subheadline.weight(.semibold))
                        HStack {
                            Button("Update backup") { Task { report(await backup.write(store.places, force: true)) } }
                                .buttonStyle(.borderedProminent)
                            Button("Not now") { backup.declineHold() }
                                .buttonStyle(.bordered)
                        }
                    }
                    .padding(.vertical, 4)
                }
                Button("Back up now") { Task { report(await backup.write(store.places)) } }
                Button("Restore from this folder…") { Task { await loadRestore() } }
                Button("Restore an older day…") {
                    showHistory = true
                    Task { history = await backup.history() }
                }
                Button("Change folder") { picking = true }
                Button("Turn off backup", role: .destructive) { backup.turnOff(); message = "Backup is off. Your spots stay on this phone." }
            } else {
                Button { picking = true } label: {
                    Label("Choose an iCloud Drive folder", systemImage: "icloud.and.arrow.up")
                }
            }
            if backup.isWorking {
                HStack(spacing: 8) { ProgressView(); Text("Talking to iCloud…").font(.footnote).foregroundStyle(.secondary) }
            }
            if let err = backup.lastError {
                Text(err).font(.footnote).foregroundStyle(.red)
            }
            if let message {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("iCloud backup")
        } footer: {
            Text("In the picker, tap Browse, then iCloud Drive › Crumbs › Open. (If you land in On My iPhone, tap Browse again to go back.) Every change saves a copy there, plus one copy per day for two weeks, so a new phone can restore everything. Your Notes sync through the same folder.")
        }
    }

    private var historySheet: some View {
        NavigationStack {
            List {
                if backup.isWorking && history.isEmpty {
                    HStack { ProgressView(); Text("Loading copies from iCloud…").foregroundStyle(.secondary) }
                } else if history.isEmpty {
                    Text("No copies yet. One is saved each day you make a change.").foregroundStyle(.secondary)
                }
                ForEach(history, id: \.label) { item in
                    Button {
                        historyPick = item.file
                        showHistory = false
                    } label: {
                        LabeledContent(item.label, value: "\(item.file.places.count) spots")
                    }
                }
            }
            .navigationTitle("Older copies")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { showHistory = false } } }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: Actions

    private func report(_ result: Backup.WriteResult) {
        switch result {
        case .saved: message = "Backed up \(store.places.count) spots."
        case .held: message = nil   // the paused banner above explains it
        case .unreachable, .failed: message = nil   // lastError explains it
        case .off: message = "Backup is off."
        }
    }

    private func inspect(_ folder: Backup.PendingFolder) async {
        message = nil
        switch await backup.readBackup(in: folder) {
        case .found(let file) where !file.places.isEmpty:
            pendingFolder = folder
            pendingBackup = file          // ask: combine / use / replace
        case .found, .missing:
            backup.commit(folder, knownCount: 0)
            report(await backup.write(store.places))
            if backup.lastError == nil { message = "Backup is on." }
        case .unreadable:
            message = "Couldn't read that folder from iCloud. Check your connection and try again."
        }
    }

    private func combine(_ file: BackupFile, _ folder: Backup.PendingFolder) async {
        backup.commit(folder, knownCount: file.places.count)
        await backup.preserveCurrent(reason: "combine")
        let r = store.merge(file.places)
        report(await backup.write(store.places, force: true))
        message = "Combined: \(r.added) added from the backup, \(r.updated) updated."
        pendingBackup = nil; pendingFolder = nil
    }

    private func useBackup(_ file: BackupFile, _ folder: Backup.PendingFolder) async {
        backup.commit(folder, knownCount: file.places.count)
        store.saveLocalCopy(reason: "use-backup")
        message = store.replaceAll(file.places)
            ? "Restored \(file.places.count) spots."
            : "Couldn't save the restored spots on this phone. Try again."
        pendingBackup = nil; pendingFolder = nil
    }

    private func replaceBackup(_ folder: Backup.PendingFolder) async {
        backup.commit(folder, knownCount: store.places.count)
        await backup.preserveCurrent(reason: "replace")
        report(await backup.write(store.places, force: true))
        pendingBackup = nil; pendingFolder = nil
    }

    private func loadRestore() async {
        switch await backup.readBackup() {
        case .found(let file) where !file.places.isEmpty: restoreCandidate = file
        case .found, .missing: message = "No backup found in that folder yet."
        case .unreadable: message = "Couldn't reach iCloud. Check your connection and try again."
        }
    }

    private func restore(_ file: BackupFile) async {
        await backup.preserveCurrent(reason: "restore")
        store.saveLocalCopy(reason: "restore")
        message = store.replaceAll(file.places)
            ? "Restored \(file.places.count) spots. The copy from before is in History."
            : "Couldn't save the restored spots on this phone. Nothing changed in your backup. Try again."
        restoreCandidate = nil
    }
}
