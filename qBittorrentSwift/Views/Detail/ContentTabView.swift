import SwiftUI
import AppKit
import QuickLook

struct ContentTabView: View {
    @Environment(AppModel.self) private var model
    @State private var columnCustomization = TableColumnCustomization<TorrentFile>()
    @State private var selection = Set<TorrentFile.ID>()
    @State private var renaming: TorrentFile?
    @State private var previewed: URL?

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button("Select All") { selectFiles(true) }
                Button("Select None") { selectFiles(false) }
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

                        FileIcon(name: file.name, isDirectory: file.isDirectory)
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
                    Text($0.priority.rawValue).foregroundStyle(.quiet)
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
                contextMenu(for: ids).labelStyle(.titleAndIcon)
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
        .sheet(item: $renaming) { file in
            LineSheet("Rename this file", text: file.name, button: "Rename") { model.renameFile(file.id, newName: $0) }
        }
    }

    @ViewBuilder
    private func contextMenu(for ids: Set<TorrentFile.ID>) -> some View {
        let files = ids.compactMap(find)
        if files.count == 1, let file = files.first {
            if isOnThisMac(file) {
                Button("Open", systemImage: "arrow.up.forward.app") { open(file, reveal: false) }
                Button("Quick Look", systemImage: "eye") { _ = preview(file) }
                Button("Show in Finder", systemImage: Symbols.finder) { open(file, reveal: true) }
                Divider()
            }
            Button("Rename…", systemImage: "pencil") { renaming = file }
            Button("Copy Path", systemImage: "doc.on.doc") { AppModel.copy(model.filePath(file) ?? "") }
        }
        if !files.isEmpty {
            Menu("Priority", systemImage: "arrow.up.arrow.down") {
                ForEach(FilePriority.allCases) { priority in
                    Toggle(priority.rawValue, isOn: Binding(get: { files.allSatisfy { $0.priority == priority } }, set: { _ in setPriority(ids, priority) }))
                }
                if files.count > 1 {
                    Divider()
                    Button("By Order in the List") { prioritizeInOrder(ids) }
                }
            }
        }
    }

    private func setPriority(_ ids: Set<TorrentFile.ID>, _ priority: FilePriority) {
        model.setFilePriority(Array(ids), priority)
    }

    /// Only what the filter shows.
    private func selectFiles(_ isSelected: Bool) {
        if model.fileFilterText.isEmpty { return model.setAllFiles(selected: isSelected) }
        // Not the folders: they also have the files that are hidden.
        func single(_ files: [TorrentFile]) -> [TorrentFile.ID] { files.flatMap { $0.children.map(single) ?? [$0.id] } }
        model.setFilePriority(single(files), isSelected ? .normal : .skip)
    }

    /// The first third of the files comes first, then the second, then the rest.
    private func prioritizeInOrder(_ ids: Set<TorrentFile.ID>) {
        func flat(_ files: [TorrentFile]) -> [TorrentFile] { files.flatMap { [$0] + flat($0.children ?? []) } }
        let ordered = flat(files).filter { ids.contains($0.id) && !$0.isDirectory }
        let third = max(1, Int((Double(ordered.count) / 3).rounded(.up)))
        for (index, file) in ordered.enumerated() { model.setFilePriority([file.id], [.maximal, .high, .normal][min(2, index / third)]) }
    }

    private func preview(_ file: TorrentFile) -> Bool {
        guard isOnThisMac(file), let path = model.filePath(file) else { return false }
        previewed = URL(fileURLWithPath: path)
        return true
    }

    /// A file that hasn't begun, or is on a server, can't be opened.
    private func isOnThisMac(_ file: TorrentFile) -> Bool {
        !model.isRemote && model.filePath(file).map(FileManager.default.fileExists) == true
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
        .environment(AppModel.withSelection())
        .frame(width: 640, height: 360)
}
