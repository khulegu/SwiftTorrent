import SwiftUI
import AppKit
import QuickLook

struct ContentTabView: View {
    @Environment(AppModel.self) private var model
    @State private var columnCustomization = TableColumnCustomization<TorrentFile>()
    @State private var selection = Set<TorrentFile.ID>()
    @State private var renaming: TorrentFile?
    @State private var renameText = ""
    @State private var previewed: URL?

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button("Select All") { model.setAllFiles(selected: true) }
                Button("Select None") { model.setAllFiles(selected: false) }
                Spacer()
                TextField("Filter Files", text: $model.fileFilterText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
            }
            .padding(8)

            Divider()

            Table(files, children: \.children, selection: $selection, columnCustomization: $columnCustomization) {
                TableColumn("Name") { file in
                    HStack(spacing: 6) {
                        Toggle("", isOn: Binding(
                            get: { file.isSelected },
                            set: { _ in model.toggleFileSelection(file.id) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.checkbox)

                        Image(systemName: file.symbol)
                            .foregroundStyle(RowTint(color: file.iconTint))
                            .frame(width: 16)
                        Text(file.name)
                            .lineLimit(1)
                    }
                }
                .width(min: 200, ideal: 340)
                .customizationID("name")

                TableColumn("Total Size") { Text(Format.size($0.size)).monospacedDigit() }
                    .width(min: 70, ideal: 90)
                    .customizationID("size")

                TableColumn("Progress") { CustomProgressBar(value: $0.progress) }
                    .width(min: 80, ideal: 104)
                    .customizationID("progress")

                TableColumn("Download Priority") {
                    Text($0.priority.rawValue).foregroundStyle(.secondary)
                }
                .width(min: 110, ideal: 150)
                .customizationID("priority")

                TableColumn("Remaining") { Text(Format.size($0.remaining)).monospacedDigit() }
                    .width(min: 70, ideal: 90)
                    .defaultVisibility(.hidden)
                    .customizationID("remaining")

                TableColumn("Availability") { Text(Format.availability($0.availability)).monospacedDigit() }
                    .width(min: 70, ideal: 90)
                    .defaultVisibility(.hidden)
                    .customizationID("availability")
            }
            .tableStyle(.bordered(alternatesRowBackgrounds: true))
            .compactTable(growing: "Name")
            .contextMenu(forSelectionType: TorrentFile.ID.self) { ids in
                contextMenu(for: ids)
            } primaryAction: { ids in
                if !model.isRemote, let file = ids.first.flatMap(find) { open(file, reveal: false) }
            }
            // Space looks inside a file, as in Finder.
            .onKeyPress(.space) {
                guard selection.count == 1, let file = selection.first.flatMap(find) else { return .ignored }
                return preview(file) ? .handled : .ignored
            }
            .quickLookPreview($previewed)
        }
        .alert("Rename File", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") {
                if let file = renaming, !renameText.isEmpty { model.renameFile(file.id, newName: renameText) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
    }

    @ViewBuilder
    private func contextMenu(for ids: Set<TorrentFile.ID>) -> some View {
        let targets = ids.isEmpty ? selection : ids
        if let single = targets.count == 1 ? find(targets.first!) : nil {
            if !model.isRemote {
                Button("Open") { open(single, reveal: false) }
                Button("Quick Look") { _ = preview(single) }
                Button("Show in Finder") { open(single, reveal: true) }
            }
            Button("Rename…") { renameText = single.name; renaming = single }
            Button("Copy Path") { AppModel.copy(model.filePath(single) ?? "") }
            Divider()
        }
        Menu("Priority") {
            Button("Do not download") { setPriority(targets, .skip) }
            Button("Normal") { setPriority(targets, .normal) }
            Button("High") { setPriority(targets, .high) }
            Button("Maximum") { setPriority(targets, .maximal) }
            Divider()
            Button("By Order in the List") { prioritizeInOrder(targets) }.disabled(targets.count < 2)
        }
    }

    private func setPriority(_ ids: Set<TorrentFile.ID>, _ priority: FilePriority) {
        for id in ids { model.setFilePriority(id, priority) }
    }

    /// The first third of the files comes first, then the second, then the rest.
    private func prioritizeInOrder(_ ids: Set<TorrentFile.ID>) {
        func flat(_ files: [TorrentFile]) -> [TorrentFile] { files.flatMap { [$0] + flat($0.children ?? []) } }
        let ordered = flat(files).filter { ids.contains($0.id) && !$0.isDirectory }
        let third = max(1, Int((Double(ordered.count) / 3).rounded(.up)))
        for (index, file) in ordered.enumerated() { model.setFilePriority(file.id, [.maximal, .high, .normal][min(2, index / third)]) }
    }

    private func preview(_ file: TorrentFile) -> Bool {
        guard !model.isRemote, let path = model.filePath(file), FileManager.default.fileExists(atPath: path) else { return false }
        previewed = URL(fileURLWithPath: path)
        return true
    }

    private func open(_ file: TorrentFile, reveal: Bool) {
        guard let path = model.filePath(file) else { return }
        let url = URL(fileURLWithPath: path)
        if reveal {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    /// Locate a node by id anywhere in the current torrent's file tree.
    private func find(_ id: TorrentFile.ID) -> TorrentFile? {
        func search(_ files: [TorrentFile]) -> TorrentFile? {
            for file in files {
                if file.id == id { return file }
                if let children = file.children, let found = search(children) { return found }
            }
            return nil
        }
        return search(model.selectedTorrent?.files ?? [])
    }

    private var files: [TorrentFile] {
        let all = model.selectedTorrent?.files ?? []
        guard !model.fileFilterText.isEmpty else { return all }
        return Self.filter(all, text: model.fileFilterText)
    }

    private static func filter(_ files: [TorrentFile], text: String) -> [TorrentFile] {
        files.compactMap { file in
            if let children = file.children {
                let matched = filter(children, text: text)
                guard !matched.isEmpty || file.name.localizedCaseInsensitiveContains(text) else { return nil }
                var copy = file
                copy.children = matched.isEmpty ? children : matched
                return copy
            }
            return file.name.localizedCaseInsensitiveContains(text) ? file : nil
        }
    }
}

#Preview {
    ContentTabView()
        .environment(AppModel())
        .frame(width: 640, height: 360)
}
