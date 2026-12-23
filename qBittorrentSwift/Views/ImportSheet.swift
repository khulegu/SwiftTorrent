import AppKit
import SwiftUI

/// Moves torrents over from the original qBittorrent.
struct ImportSheet: View {
    /// Settings of this app that qBittorrent's must not replace.
    var keptSettings: Set<String> = []
    var onImport: (Int) -> Void = { _ in }
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var folder = QBittorrentLibrary.defaultFolder
    @State private var library: QBittorrentLibrary?
    @State private var excluded: Set<String> = []
    @State private var startRunning = true
    @State private var copySettings = true
    /// qBittorrent writes its files when it quits; until then they may be out of date.
    @State private var isQBittorrentRunning = false
    @State private var reloads = 0

    var body: some View {
        DialogFrame("Import from qBittorrent", note: "Progress, categories, tags, limits and upload totals come along. The files stay where they are, and qBittorrent isn\u{2019}t changed.", width: 520) {
            if isQBittorrentRunning {
                DialogWarning(text: "Quit qBittorrent first, so it saves its latest progress.") {
                    Button("Quit qBittorrent") {
                        NSRunningApplication.runningApplications(withBundleIdentifier: QBittorrentLibrary.bundleIdentifier).forEach { $0.terminate() }
                    }
                }
            }
            content
            if let library, !library.entries.isEmpty {
                Toggle(isOn: $startRunning) {
                    Text("Start the ones that were running")
                    Text("Don\u{2019}t run a torrent in both apps at once: they use the same files.")
                }
                if !library.settings.isEmpty {
                    Toggle(isOn: $copySettings) {
                        Text("Also copy settings")
                        Text(library.settings.map { "\($0.label) \($0.valueText.lowercasedFirst)" }.joined(separator: ", "))
                    }
                }
            }
        } extra: {
            Button("Other Folder…", action: chooseFolder)
            if let library, library.unreadable > 0 {
                Label("\(library.unreadable) couldn\u{2019}t be read", systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
            }
        } buttons: {
            CancelButton { dismiss() }
            Button(chosen.isEmpty ? "Import" : "Import \(counted(chosen.count, "Torrent"))", action: startImport)
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty || isQBittorrentRunning)
        }
        .task(id: Source(folder: folder, reloads: reloads)) {
            let folder = folder
            var found = await Task.detached { QBittorrentLibrary(folder: folder) }.value
            found.settings.removeAll { !keptSettings.isDisjoint(with: $0.values.keys) }
            library = found
        }
        .task {
            while !Task.isCancelled {
                let running = !NSRunningApplication.runningApplications(withBundleIdentifier: QBittorrentLibrary.bundleIdentifier).isEmpty
                if isQBittorrentRunning, !running { reloads += 1 }   // it has just saved everything
                isQBittorrentRunning = running
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private struct Source: Equatable { var folder: URL, reloads: Int }

    @ViewBuilder
    private var content: some View {
        if let library {
            if library.entries.isEmpty {
                ContentUnavailableView("No Torrents Found", systemImage: "tray",
                    description: Text(library.usesDatabase
                        ? "This qBittorrent keeps its torrents in a database. In its Settings > Advanced, set \u{201C}Resume data storage type\u{201D} to \u{201C}Fastresume files\u{201D}, restart it, quit it, and try again."
                        : "There are no saved torrents in \(folder.path(percentEncoded: false))."))
                    .frame(height: 220)
            } else {
                RowsBox(items: library.entries, limit: 5, height: 230) { entry in
                    ImportRow(entry: entry, isInList: model.isInList(entry), isOn: Binding(
                        get: { !excluded.contains(entry.id) },
                        set: { if $0 { excluded.remove(entry.id) } else { excluded.insert(entry.id) } }))
                }
            }
        } else {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity).frame(height: 180)
        }
    }

    private var chosen: [QBittorrentLibrary.Entry] {
        (library?.entries ?? []).filter { !excluded.contains($0.id) && !model.isInList($0) }
    }

    private func startImport() {
        guard let library else { return }
        let count = chosen.count
        model.importLibrary(library, entries: chosen, startRunning: startRunning, copySettings: copySettings)
        dismiss()
        onImport(count)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose qBittorrent\u{2019}s data folder, or a BT_backup folder copied from another computer."
        panel.directoryURL = folder
        if panel.runModal() == .OK, let url = panel.url { folder = url }
    }
}

private struct ImportRow: View {
    let entry: QBittorrentLibrary.Entry
    let isInList: Bool
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: isInList ? .constant(false) : $isOn) {
            HStack(spacing: 12) {
                TwoLines(name: entry.name, detail: details)
                Spacer(minLength: 0)
                if entry.hasMetadata { Text(Format.size(entry.size)).foregroundStyle(.secondary).monospacedDigit() }
            }
            .padding(.leading, 4)
        }
        .toggleStyle(.checkbox)
        .disabled(isInList)
        .help(entry.currentPath)
    }

    private var details: String {
        if isInList { return "Already in the list" }
        return ([(entry.isStopped ? "Stopped" : "Running") + (entry.hasMetadata ? ", \(Int(entry.progress * 100))%" : ""), entry.category] + entry.tags + [entry.currentPath])
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private extension String {
    /// "Download limit" → "download limit", but "DHT" stays.
    var lowercasedFirst: String {
        dropFirst().first?.isUppercase == true ? self : prefix(1).lowercased() + dropFirst()
    }
}

#Preview {
    ImportSheet()
        .environment(AppModel())
}
