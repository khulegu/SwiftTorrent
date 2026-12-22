import SwiftUI
import AppKit

struct ContentTabView: View {
    @Environment(AppModel.self) private var model
    @State private var columnCustomization = TableColumnCustomization<TorrentFile>()
    @State private var selection = Set<TorrentFile.ID>()
    @State private var renaming: TorrentFile?
    @State private var renameText = ""

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button("Select All") { model.setAllFiles(selected: true) }
                Button("Select None") { model.setAllFiles(selected: false) }
                Spacer()
                filterField($model.fileFilterText)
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
                            .foregroundStyle(file.iconTint)
                            .frame(width: 16)
                        Text(file.name)
                            .lineLimit(1)
                    }
                }
                .width(min: 240, ideal: 380)
                .customizationID("name")

                TableColumn("Total Size") { Text(Format.size($0.size)).monospacedDigit() }
                    .width(min: 70, ideal: 90)
                    .customizationID("size")

                TableColumn("Progress") { CustomProgressBar(value: $0.progress) }
                    .width(min: 90, ideal: 130)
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
            .tableStyle(.inset(alternatesRowBackgrounds: true))
            .contextMenu(forSelectionType: TorrentFile.ID.self) { ids in
                contextMenu(for: ids)
            }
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
            Button("Open") { open(single, reveal: false) }
            Button("Open Containing Folder") { open(single, reveal: true) }
            if !single.isDirectory {
                Button("Rename…") { renameText = single.name; renaming = single }
            }
            Divider()
        }
        Menu("Priority") {
            Button("Do not download") { setPriority(targets, .skip) }
            Button("Normal") { setPriority(targets, .normal) }
            Button("High") { setPriority(targets, .high) }
            Button("Maximum") { setPriority(targets, .maximal) }
        }
    }

    private func setPriority(_ ids: Set<TorrentFile.ID>, _ priority: FilePriority) {
        for id in ids { model.setFilePriority(id, priority) }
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

    private func filterField(_ text: Binding<String>) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .font(.caption)
            TextField("Filter files...", text: text)
                .textFieldStyle(.plain)
                .frame(width: 200)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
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
