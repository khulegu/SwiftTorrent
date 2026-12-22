import AppKit
import SwiftUI

/// Moves torrents over from the original qBittorrent.
struct ImportSheet: View {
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
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Import from qBittorrent").font(.title3.weight(.semibold))
                Text("Progress, categories, tags, limits and upload totals come along. The downloaded files stay where they are, and nothing in qBittorrent changes.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)

            if isQBittorrentRunning { QuitBanner() }
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()

            if let library, !library.entries.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Start the torrents that were running", isOn: $startRunning)
                    if !library.settings.isEmpty {
                        Toggle("Also copy settings: \(library.settings.map { "\($0.label.lowercasedFirst) \($0.valueText.lowercasedFirst)" }.formatted(.list(type: .and)))", isOn: $copySettings)
                    }
                    Text("Both apps then use the same files, so don\u{2019}t run a torrent in both at once.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding([.horizontal, .top], 20)
            }

            HStack {
                Button("Choose Folder…", action: chooseFolder)
                if let library, library.unreadable > 0 {
                    Label("\(library.unreadable) couldn\u{2019}t be read", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(chosen.isEmpty ? "Import" : "Import \(chosen.count)", action: startImport)
                    .keyboardShortcut(.defaultAction)
                    .disabled(chosen.isEmpty || isQBittorrentRunning)
            }
            .padding(20)
        }
        .frame(width: 720, height: 560)
        .task(id: Source(folder: folder, reloads: reloads)) {
            let folder = folder
            library = await Task.detached { QBittorrentLibrary(folder: folder) }.value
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
            } else {
                List(library.entries) { entry in
                    ImportRow(entry: entry, isInList: model.isInList(entry), isOn: Binding(
                        get: { !excluded.contains(entry.id) },
                        set: { if $0 { excluded.remove(entry.id) } else { excluded.insert(entry.id) } }))
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        } else {
            ProgressView().controlSize(.small)
        }
    }

    private var chosen: [QBittorrentLibrary.Entry] {
        (library?.entries ?? []).filter { !excluded.contains($0.id) && !model.isInList($0) }
    }

    private func startImport() {
        guard let library else { return }
        model.importLibrary(library, entries: chosen, startRunning: startRunning, copySettings: copySettings)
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
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name).lineLimit(1).truncationMode(.middle)
                    Text(details).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
                if entry.hasMetadata {
                    Text(Format.size(entry.size)).foregroundStyle(.secondary).monospacedDigit()
                    CustomProgressBar(value: entry.progress)
                        .frame(width: 90)
                }
            }
            .padding(.leading, 4)
        }
        .toggleStyle(.checkbox)
        .disabled(isInList)
        .help(entry.currentPath)
    }

    private var details: String {
        if isInList { return "Already in the list" }
        return ([entry.isStopped ? "Stopped" : "Running", entry.category] + entry.tags + [entry.currentPath])
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private struct QuitBanner: View {
    var body: some View {
        HStack {
            Label("Quit qBittorrent first, so it saves its latest progress.", systemImage: "exclamationmark.triangle.fill")
            Spacer()
            Button("Quit qBittorrent") {
                NSRunningApplication.runningApplications(withBundleIdentifier: QBittorrentLibrary.bundleIdentifier).forEach { $0.terminate() }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.yellow.opacity(0.15))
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
