import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct TorrentTableView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.controlActiveState) private var controlActive

    @AppStorage("confirmOnDelete") private var confirmOnDelete = true
    @AppStorage("colorByState") private var colorByState = true
    @AppStorage("alternatingRows") private var alternatingRows = true
    @AppStorage("dblDownloading") private var dblDownloading = 0
    @AppStorage("dblCompleted") private var dblCompleted = 1

    @State private var renaming: Torrent.ID?
    @State private var renameText = ""
    @State private var newCategoryFor: Torrent.ID?
    @State private var newCategoryText = ""
    @State private var addingTagFor: Torrent.ID?
    @State private var newTagText = ""
    @State private var limiting: Torrent.ID?
    @State private var deleting: Set<Torrent.ID>?
    @State private var columnCustomization = TableColumnCustomization<Torrent>()

    var body: some View {
        table
            .contextMenu(forSelectionType: Torrent.ID.self) { ids in
                contextMenu(for: ids)
            } primaryAction: { ids in
                if let torrent = primary(of: ids) { handleDoubleClick(torrent.id) }
            }
            .alert("Rename Torrent", isPresented: presented($renaming)) {
                TextField("Name", text: $renameText)
                Button("Rename") { if let id = renaming { model.renameTorrent(id, name: renameText) }; renaming = nil }
                Button("Cancel", role: .cancel) { renaming = nil }
            }
            .alert("New Category", isPresented: presented($newCategoryFor)) {
                TextField("Category name", text: $newCategoryText)
                Button("Create") {
                    if let id = newCategoryFor, !newCategoryText.isEmpty {
                        targets(for: id).forEach { model.setCategory($0, newCategoryText) }
                    }
                    newCategoryFor = nil
                }
                Button("Cancel", role: .cancel) { newCategoryFor = nil }
            }
            .alert("Add Tag", isPresented: presented($addingTagFor)) {
                TextField("Tag", text: $newTagText)
                Button("Add") {
                    if let id = addingTagFor, !newTagText.isEmpty {
                        targets(for: id).forEach { addTag($0, newTagText) }
                    }
                    addingTagFor = nil
                }
                Button("Cancel", role: .cancel) { addingTagFor = nil }
            }
            .confirmationDialog("Remove selected torrents?", isPresented: presented($deleting), presenting: deleting) { ids in
                Button(ids.count > 1 ? "Remove \(ids.count) Torrents" : "Remove Torrent", role: .destructive) {
                    ids.forEach { model.remove($0, deleteFiles: false) }
                    model.selection.subtract(ids); deleting = nil
                }
                Button("Remove and Delete Files", role: .destructive) {
                    ids.forEach { model.remove($0, deleteFiles: true) }
                    model.selection.subtract(ids); deleting = nil
                }
                Button("Cancel", role: .cancel) { deleting = nil }
            } message: { _ in
                Text("\u{201C}Remove and Delete Files\u{201D} also erases the downloaded data from disk.")
            }
            .sheet(isPresented: presented($limiting)) {
                if let id = limiting, let torrent = model.torrent(id) {
                    TorrentLimitsSheet(torrentName: torrent.name,
                        downloadKiB: Int(torrent.downloadLimit / 1024),
                        uploadKiB: Int(torrent.uploadLimit / 1024),
                        ratioLimit: torrent.ratioLimit,
                        seedTimeLimit: torrent.seedTimeLimit,
                        onApply: { down, up, ratio, seed in
                            model.setDownloadLimit(id, kiB: down)
                            model.setUploadLimit(id, kiB: up)
                            model.setRatioLimit(id, ratio: ratio)
                            model.setSeedTimeLimit(id, minutes: seed)
                            limiting = nil
                        },
                        onCancel: { limiting = nil })
                }
            }
    }

    private var table: some View {
        @Bindable var model = model

        return Table(model.filteredTorrents,
                     selection: $model.selection,
                     sortOrder: $model.torrentSort,
                     columnCustomization: $columnCustomization) {
            Group {
                TableColumn("Name", value: \Torrent.name) { (t: Torrent) in nameCell(t) }
                    .width(min: 220, ideal: 330)
                    .customizationID("name")

                TableColumn("#", value: \Torrent.queueSort) { (t: Torrent) in
                    Text(t.queueLabel).foregroundStyle(.secondary).monospacedDigit()
                }
                .width(min: 26, ideal: 34)
                .customizationID("queue")

                TableColumn("Size", value: \Torrent.size) { (t: Torrent) in Text(Format.size(t.size)) }
                    .width(min: 60, ideal: 72)
                    .customizationID("size")

                TableColumn("Progress", value: \Torrent.progress) { (t: Torrent) in CustomProgressBar(value: t.progress, emphasized: emphasized(t)) }
                    .width(min: 90, ideal: 120)
                    .customizationID("progress")

                TableColumn("Status", value: \Torrent.statusSort) { (t: Torrent) in statusCell(t) }
                    .width(min: 70, ideal: 100)
                    .customizationID("status")

                TableColumn("Seeds", value: \Torrent.seedsConnected) { (t: Torrent) in Text(t.seedsLabel).monospacedDigit() }
                    .width(min: 60, ideal: 84)
                    .customizationID("seeds")
            }

            Group {
                TableColumn("Peers", value: \Torrent.peersConnected) { (t: Torrent) in Text(t.peersLabel).monospacedDigit() }
                    .width(min: 60, ideal: 84)
                    .customizationID("peers")

                TableColumn("Down Speed", value: \Torrent.downloadSpeed) { (t: Torrent) in speedCell(t, t.downloadSpeed, color: QB.downloading) }
                    .width(min: 80, ideal: 96)
                    .customizationID("downSpeed")

                TableColumn("Up Speed", value: \Torrent.uploadSpeed) { (t: Torrent) in speedCell(t, t.uploadSpeed, color: QB.seeding) }
                    .width(min: 70, ideal: 90)
                    .customizationID("upSpeed")

                TableColumn("ETA", value: \Torrent.etaSort) { (t: Torrent) in Text(Format.eta(t.eta)) }
                    .width(min: 50, ideal: 70)
                    .customizationID("eta")

                TableColumn("Ratio", value: \Torrent.ratio) { (t: Torrent) in Text(Format.ratio(t.ratio)).monospacedDigit() }
                    .width(min: 44, ideal: 56)
                    .customizationID("ratio")
            }

            // Hidden by default — toggle from the column header menu. Plain columns (no
            // sort comparator) to keep the table builder cheap enough to type-check.
            Group {
                TableColumn("Category", value: \Torrent.category) { (t: Torrent) in Text(t.category).foregroundStyle(.secondary) }
                    .width(min: 70, ideal: 100)
                    .defaultVisibility(.hidden)
                    .customizationID("category")

                TableColumn("Tags", value: \Torrent.tagsLabel) { (t: Torrent) in Text(t.tagsLabel).foregroundStyle(.secondary) }
                    .width(min: 70, ideal: 120)
                    .defaultVisibility(.hidden)
                    .customizationID("tags")

                TableColumn("Added On", value: \Torrent.addedOn) { (t: Torrent) in Text(Format.date(t.addedOn)).foregroundStyle(.secondary) }
                    .width(min: 110, ideal: 150)
                    .defaultVisibility(.hidden)
                    .customizationID("addedOn")

                TableColumn("Completed On", value: \Torrent.completedSort) { (t: Torrent) in Text(Format.date(t.completedOn)).foregroundStyle(.secondary) }
                    .width(min: 110, ideal: 150)
                    .defaultVisibility(.hidden)
                    .customizationID("completedOn")

                TableColumn("Downloaded", value: \Torrent.downloaded) { (t: Torrent) in Text(Format.size(t.downloaded)).monospacedDigit() }
                    .width(min: 80, ideal: 96)
                    .defaultVisibility(.hidden)
                    .customizationID("downloaded")
            }

            Group {
                TableColumn("Uploaded", value: \Torrent.uploaded) { (t: Torrent) in Text(Format.size(t.uploaded)).monospacedDigit() }
                    .width(min: 80, ideal: 96)
                    .defaultVisibility(.hidden)
                    .customizationID("uploaded")

                TableColumn("Remaining", value: \Torrent.remaining) { (t: Torrent) in Text(Format.size(t.remaining)).monospacedDigit() }
                    .width(min: 70, ideal: 90)
                    .defaultVisibility(.hidden)
                    .customizationID("remaining")

                TableColumn("Availability", value: \Torrent.availability) { (t: Torrent) in Text(Format.availability(t.availability)).monospacedDigit() }
                    .width(min: 70, ideal: 90)
                    .defaultVisibility(.hidden)
                    .customizationID("availability")

                TableColumn("Save Path", value: \Torrent.savePath) { (t: Torrent) in Text(t.savePath).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                    .width(min: 120, ideal: 200)
                    .defaultVisibility(.hidden)
                    .customizationID("savePath")
            }
        }
        .tableStyle(.inset(alternatesRowBackgrounds: alternatingRows))
        .font(.callout)
    }

    @ViewBuilder
    private func contextMenu(for ids: Set<Torrent.ID>) -> some View {
        if let torrent = primary(of: ids) {
            let id = torrent.id
            // State, queue, category and tag commands act on the whole selection (qBittorrent
            // behaviour); the toggle/label state is read from the primary torrent.
            if torrent.state.isPaused {
                Button("Start") { ids.forEach { model.start($0) } }
            } else {
                Button("Stop") { ids.forEach { model.stop($0) } }
            }
            Button("Force Start") { ids.forEach { model.forceStart($0) } }
            Divider()
            Button("Force Recheck") { ids.forEach { model.forceRecheck($0) } }
            Button("Force Reannounce") { ids.forEach { model.forceReannounce($0) } }
            Menu("Queue") {
                Button("Move to Top") { ids.forEach { model.queueMove($0, .top) } }
                Button("Move Up") { ids.forEach { model.queueMove($0, .up) } }
                Button("Move Down") { ids.forEach { model.queueMove($0, .down) } }
                Button("Move to Bottom") { ids.forEach { model.queueMove($0, .bottom) } }
            }
            Divider()
            // Single-target editors act on the primary (first selected in visible order).
            Button("Set Location…") { chooseLocation(id) }
            Button("Rename…") { renameText = torrent.name; renaming = id }
            Toggle("Sequential Download", isOn: Binding(
                get: { torrent.sequential },
                set: { v in ids.forEach { model.setSequential($0, enabled: v) } }))
            Toggle("Download First and Last Pieces First", isOn: Binding(
                get: { torrent.firstLastPiece },
                set: { v in ids.forEach { model.setFirstLastPiece($0, enabled: v) } }))

            Menu("Category") {
                Button("None") { ids.forEach { model.setCategory($0, "") } }
                if !model.categoryNames.isEmpty { Divider() }
                ForEach(model.categoryNames, id: \.self) { name in
                    Button(name) { ids.forEach { model.setCategory($0, name) } }
                }
                Divider()
                Button("New Category…") { newCategoryText = ""; newCategoryFor = id }
            }
            Menu("Tags") {
                ForEach(model.tagNames, id: \.self) { tag in
                    Toggle(tag, isOn: Binding(
                        get: { torrent.tags.contains(tag) },
                        set: { _ in ids.forEach { toggleTag($0, tag) } }))
                }
                if !model.tagNames.isEmpty { Divider() }
                Button("Add Tag…") { newTagText = ""; addingTagFor = id }
            }
            Button("Torrent Limits…") { limiting = id }
            Divider()
            Button("Copy Magnet Link") { copyToPasteboard(model.magnetLink(id) ?? "") }
            Button("Export .torrent…") { exportTorrent(id) }
            Button("Open Destination Folder") { openFolder(torrent.savePath) }
            Divider()
            Button(ids.count > 1 ? "Remove \(ids.count) Torrents…" : "Remove…", role: .destructive) {
                if confirmOnDelete { deleting = ids } else { ids.forEach { model.remove($0, deleteFiles: false) } }
            }
        }
    }

    /// The deterministic primary target of a selection: the first selected torrent in visible
    /// order (matches `model.selectedTorrent`), not `Set.first`, which is unordered.
    private func primary(of ids: Set<Torrent.ID>) -> Torrent? {
        model.filteredTorrents.first { ids.contains($0.id) }
    }

    /// The torrents an alert (New Category / Add Tag) should apply to: the whole selection
    /// when the acting row is part of it, otherwise just that row.
    private func targets(for id: Torrent.ID) -> [Torrent.ID] {
        model.selection.contains(id) ? Array(model.selection) : [id]
    }

    /// When a row is selected and the window is active, the system paints the emphasized
    /// (blue) selection highlight and expects white content. The qB status tints would
    /// clash with it (blue text on blue, etc.), so swap them for the emphasized-selection
    /// text color in that case; otherwise keep the tint.
    private func emphasized(_ torrent: Torrent) -> Bool {
        model.selection.contains(torrent.id)
    }

    private func rowColor(_ torrent: Torrent, _ tint: Color) -> Color {
        emphasized(torrent) ? Color(nsColor: .alternateSelectedControlTextColor) : tint
    }

    @ViewBuilder
    private func nameCell(_ torrent: Torrent) -> some View {
        HStack(spacing: 6) {
            Image(systemName: torrent.state.symbol)
//                .foregroundStyle(rowColor(torrent, torrent.state.tint))
                .imageScale(.small)
            Text(torrent.name)
//                .foregroundStyle(rowColor(torrent, colorByState && torrent.state.isDownloading ? QB.downloading : .primary))
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func statusCell(_ torrent: Torrent) -> some View {
        Text(torrent.state.displayName)
//            .foregroundStyle(rowColor(torrent, colorByState ? torrent.state.tint : .primary))
            .lineLimit(1)
    }

    @ViewBuilder
    private func speedCell(_ torrent: Torrent, _ speed: Int64, color: Color) -> some View {
        Text(Format.speed(speed))
//            .foregroundStyle(rowColor(torrent, colorByState && speed > 0 ? color : .primary))
            .monospacedDigit()
    }

    private func handleDoubleClick(_ id: Torrent.ID) {
        guard let torrent = model.torrent(id) else { return }
        let completed = torrent.progress >= 1.0
        switch completed ? dblCompleted : dblDownloading {
        case 1: openFolder(torrent.savePath)
        case 2: break
        default: if torrent.state.isPaused { model.start(id) } else { model.stop(id) }
        }
    }

    // MARK: - Helpers

    private func presented<T>(_ binding: Binding<T?>) -> Binding<Bool> {
        Binding(get: { binding.wrappedValue != nil }, set: { if !$0 { binding.wrappedValue = nil } })
    }

    private func addTag(_ id: Torrent.ID, _ tag: String) {
        guard let torrent = model.torrent(id) else { return }
        var tags = torrent.tags
        if !tags.contains(tag) { tags.append(tag) }
        model.setTags(id, tags.sorted())
    }

    private func toggleTag(_ id: Torrent.ID, _ tag: String) {
        guard let torrent = model.torrent(id) else { return }
        var tags = torrent.tags
        if let index = tags.firstIndex(of: tag) { tags.remove(at: index) } else { tags.append(tag) }
        model.setTags(id, tags.sorted())
    }

    private func exportTorrent(_ id: Torrent.ID) {
        guard let torrent = model.torrent(id) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = torrent.name + ".torrent"
        if let type = UTType(filenameExtension: "torrent") { panel.allowedContentTypes = [type] }
        if panel.runModal() == .OK, let url = panel.url { _ = model.exportTorrent(id, to: url.path) }
    }

    private func chooseLocation(_ id: Torrent.ID) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if let torrent = model.torrent(id) { panel.directoryURL = URL(fileURLWithPath: torrent.savePath) }
        if panel.runModal() == .OK, let url = panel.url { model.setLocation(id, path: url.path) }
    }

    private func copyToPasteboard(_ string: String) {
        guard !string.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(string, forType: .string)
    }

    private func openFolder(_ path: String) {
        guard !path.isEmpty else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }
}

#Preview {
    TorrentTableView()
        .environment(AppModel())
        .frame(width: 820, height: 320)
}
