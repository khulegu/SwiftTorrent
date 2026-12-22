import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    @State private var addRequest: AddRequest?
    @State private var pendingMerge: PendingMerge?
    @State private var dropTargeted = false

    private struct PendingMerge: Identifiable {
        let id = UUID()
        let torrentID: Torrent.ID
        let name: String
        let trackers: [String]
    }

    var body: some View {
          NavigationSplitView {
              SidebarView()
                  .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
          } detail: {
            VStack(spacing: 0) {
                VSplitView {
                    TorrentTableView()
                        .frame(minHeight: 160)
                        .overlay {
                            if dropTargeted {
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(Color.accentColor, lineWidth: 3)
                                    .padding(2)
                                    .allowsHitTesting(false)
                            }
                        }
                        .dropDestination(for: URL.self) { urls, _ in handleDrop(urls) } isTargeted: { dropTargeted = $0 }
                    DetailPanelView()
                        .frame(minHeight: 220)
                }
                Divider()
                StatusBarView()
            }
          }
          .toolbar {
            MainToolbar(
                model: model,
                onAddFile: { chooseTorrentFile() },
                onAddLink: { addRequest = AddRequest() },
                onPreferences: { openSettings() }
            )
          }
        .onPasteCommand(of: [UTType.plainText, UTType.url]) { _ in pasteMagnet() }
        .navigationTitle("SwiftTorrent")
        .onAppear {
            if ProcessInfo.processInfo.environment["QBT_OPEN_SETTINGS"] != nil {
                Task { openSettings() }
            }
            if let file = ProcessInfo.processInfo.environment["QBT_ADD_FILE"] {
                addRequest = AddRequest(filePath: file)
            }
        }
        .onOpenURL { url in
            guard url.scheme?.lowercased() == "magnet" else { return }
            addRequest = AddRequest(magnet: url.absoluteString)
        }
        .sheet(item: $addRequest) { request in
            AddTorrentSheet(
                request: request,
                onAdd: { source, isFile, options in handleAdd(source, isFile: isFile, options: options) },
                onCancel: { addRequest = nil }
            )
        }
        .confirmationDialog(
            "Already in the transfer list",
            isPresented: Binding(get: { pendingMerge != nil }, set: { if !$0 { pendingMerge = nil } }),
            presenting: pendingMerge
        ) { merge in
            Button("Merge Trackers") {
                model.mergeTrackers(merge.torrentID, trackers: merge.trackers)
                pendingMerge = nil
            }
            Button("Don't Merge", role: .cancel) { pendingMerge = nil }
        } message: { merge in
            let name = merge.name.isEmpty ? "This torrent" : merge.name
            Text("\(name) is already in the transfer list. Merge trackers from the new source?")
        }
    }

    /// Single funnel for every add (link, file, magnet URL, paste, drop): detect duplicates
    /// and offer to merge trackers, otherwise add normally.
    private func handleAdd(_ source: String, isFile: Bool, options: AddOptions) {
        addRequest = nil
        if let inspection = model.inspect(source, isFile: isFile), let existing = inspection.existingID {
            let merge = PendingMerge(torrentID: existing, name: inspection.name, trackers: inspection.trackers)
            DispatchQueue.main.async { pendingMerge = merge }
        } else {
            model.addTorrent(source, isFile: isFile, options: options)
        }
    }

    private func handleDrop(_ urls: [URL]) -> Bool {
        let usable = urls.filter { url in
            url.isFileURL ? url.pathExtension.lowercased() == "torrent" : url.scheme?.lowercased() == "magnet"
        }
        guard !usable.isEmpty else { return false }

        if usable.count == 1, let url = usable.first {
            addRequest = url.isFileURL ? AddRequest(filePath: url.path) : AddRequest(magnet: url.absoluteString)
        } else {
            for url in usable {
                if url.isFileURL {
                    model.addTorrent(url.path, isFile: true, options: AddOptions())
                } else {
                    model.addTorrent(url.absoluteString, isFile: false, options: AddOptions())
                }
            }
        }
        return true
    }

    /// ⌘V: if the clipboard holds a magnet link, open the Add dialog prefilled with it.
    private func pasteMagnet() {
        let clip = (NSPasteboard.general.string(forType: .string) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard clip.lowercased().hasPrefix("magnet:") else { return }
        addRequest = AddRequest(magnet: clip)
    }

    private func chooseTorrentFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if let type = UTType(filenameExtension: "torrent") { panel.allowedContentTypes = [type] }
        if panel.runModal() == .OK, let url = panel.url {
            addRequest = AddRequest(filePath: url.path)
        }
    }
}

#Preview {
    ContentView()
        .environment(AppModel())
        .frame(width: 1100, height: 720)
}
