import AppKit
import SwiftUI

/// Moves torrents and the rest over from the original qBittorrent, one by one.
struct ImportSheet: View {
    /// What was brought: "24 torrents", "3 categories" and so on, and which parts.
    var onImport: ([String], Set<QBittorrentLibrary.Part>) -> Void
    @State private var parts: Set<QBittorrentLibrary.Part>
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var folder = QBittorrentLibrary.defaultFolder
    @State private var library: QBittorrentLibrary?
    @State private var excluded: Set<String> = []
    @State private var startRunning = true
    @State private var isQBittorrentRunning = false
    @State private var reloads = 0

    init(parts: Set<QBittorrentLibrary.Part> = Set(QBittorrentLibrary.Part.allCases), onImport: @escaping ([String], Set<QBittorrentLibrary.Part>) -> Void = { _, _ in }) {
        _parts = State(initialValue: parts)
        self.onImport = onImport
    }

    var body: some View {
        DialogFrame("Import from qBittorrent", note: "Progress, limits and upload totals come along. The files stay where they are, and qBittorrent isn\u{2019}t changed.", width: 520) {
            if isQBittorrentRunning {
                QuitQBittorrentWarning()
            }
            content
            if let library, !library.entries.isEmpty {
                Toggle(isOn: $startRunning) {
                    Text("Start the ones that were running")
                    Text("Don\u{2019}t run a torrent in both apps at once: they use the same files.")
                }
            }
            if let library {
                ForEach(library.parts.filter { $0 != .torrents }, id: \.self) { part in
                    Toggle(isOn: Binding(get: { parts.contains(part) }, set: { if $0 { parts.insert(part) } else { parts.remove(part) } })) {
                        Text(part.label)
                        Text(details(part, of: library)).lineLimit(3)
                    }
                    .help(details(part, of: library))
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
                .disabled(chosenParts.isEmpty || isQBittorrentRunning)
        }
        .task(id: Source(folder: folder, reloads: reloads)) {
            let folder = folder
            let found = await Task.detached { QBittorrentLibrary(folder: folder) }.value
            // The torrents that are here already stay in the list, to say so.
            var missing = model.missing(from: found)
            missing.entries = found.entries
            library = missing
        }
        .watchesQBittorrent($isQBittorrentRunning) { reloads += 1 }
    }

    private func details(_ part: QBittorrentLibrary.Part, of library: QBittorrentLibrary) -> String {
        switch part {
        case .torrents: ""
        case .categories: (library.categories.keys.sorted() + library.tags).joined(separator: ", ")
        case .settings: library.settingsText
        case .plugins: library.plugins.map { $0.deletingPathExtension().lastPathComponent }.joined(separator: ", ") + (SearchStore.python == nil ? ". They need Python 3." : "")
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
                    .frame(height: library.parts.isEmpty ? 220 : 150)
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
        guard var library else { return }
        let parts = chosenParts
        library.entries = chosen
        model.importLibrary(library, parts: parts, startRunning: startRunning)
        dismiss()
        onImport(library.summary(parts), parts)
    }

    /// Only what there is something of.
    private var chosenParts: Set<QBittorrentLibrary.Part> {
        var result = parts.intersection(library?.parts ?? [])
        if chosen.isEmpty { result.remove(.torrents) } else { result.insert(.torrents) }
        return result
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

extension QBittorrentLibrary.Part {
    var label: String {
        switch self {
        case .torrents: "Torrents"
        case .categories: "Categories and tags"
        case .settings: "Settings"
        case .plugins: "Search plugins"
        }
    }
}

extension QBittorrentLibrary {
    var settingsText: String { settings.map { "\($0.label.lowercasedFirst) \($0.valueText.lowercasedFirst)" }.joined(separator: ", ") }
}

extension String {
    /// "Download limit" → "download limit", but "DHT" stays.
    var lowercasedFirst: String {
        dropFirst().first?.isUppercase == true ? self : prefix(1).lowercased() + dropFirst()
    }
}

#Preview {
    ImportSheet()
        .environment(AppModel())
}
