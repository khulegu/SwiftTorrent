import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Identifies a pending add so the dialog is presented with `.sheet(item:)` — this gives the
/// sheet its source up front instead of relying on external state captured at present time.
struct AddRequest: Identifiable {
    let id = UUID()
    var filePath: String?   // non-nil → a .torrent file
    var magnet: String = "" // used when filePath is nil
}

/// qBittorrent-style Add dialog, rendered the macOS way: a grouped `Form` of options and a
/// torrent-info section on the left, the torrent's file list on the right. Honors what
/// libtorrent supports — file priorities, save path, category, tags, and the add flags.
struct AddTorrentSheet: View {
    @Environment(AppModel.self) private var model

    /// The server it is for, nil for this Mac. Then the folders are the server's, so they are
    /// typed, and the choices start as the server has them.
    var remote: RemoteEngine?
    var onAdd: (_ source: String, _ isFile: Bool, _ options: AddOptions) -> Void
    var onCancel: () -> Void

    @State private var text: String
    @State private var torrentFilePath: String?
    @State private var inspection: AddInspection?

    @State private var manualMode: Bool
    @State private var torrentName = ""
    @State private var usesIncompletePath: Bool
    @State private var incompletePath: String
    @State private var stopCondition: StopCondition
    /// The torrent file made from a magnet link's metadata, once that has arrived.
    @State private var fetchedFile: String?
    @State private var savePath: String
    @State private var rememberPath = false
    @State private var category: String
    @State private var addingNewCategory = false
    @State private var setDefaultCategory = false

    private let newCategoryTag = "\u{1}__new__"
    @State private var tagsText = ""
    @State private var startTorrent: Bool
    @State private var sequential = false
    @State private var firstLastPiece = false
    @State private var topOfQueue: Bool
    @State private var skipHashCheck = false
    @State private var preallocate: Bool
    @State private var contentLayout: TorrentContentLayout
    @State private var fileFilter = ""
    @State private var deselected: Set<AddFile.ID> = []

    init(request: AddRequest,
         remote: RemoteEngine? = nil,
         onAdd: @escaping (_ source: String, _ isFile: Bool, _ options: AddOptions) -> Void,
         onCancel: @escaping () -> Void) {
        self.remote = remote
        self.onAdd = onAdd
        self.onCancel = onCancel
        let defaults = remote?.addDefaults ?? .defaults
        self._text = State(initialValue: request.magnet)
        self._torrentFilePath = State(initialValue: request.filePath)
        let last = TorrentSettings.lastSavePath
        self._savePath = State(initialValue: remote?.defaultSavePath ?? (last.isEmpty ? TorrentSettings.downloadPath : last))
        self._category = State(initialValue: defaults.category)
        self._manualMode = State(initialValue: !defaults.isAutoManaged)
        self._usesIncompletePath = State(initialValue: remote == nil ? TorrentSettings.incompletePath != nil : defaults.incompletePath != nil)
        self._incompletePath = State(initialValue: remote == nil ? TorrentSettings.text("incompletePath") : defaults.incompletePath ?? "")
        self._stopCondition = State(initialValue: defaults.stopCondition)
        self._topOfQueue = State(initialValue: defaults.topOfQueue)
        self._startTorrent = State(initialValue: !defaults.startStopped)
        self._preallocate = State(initialValue: defaults.preallocate)
        self._contentLayout = State(initialValue: defaults.contentLayout)
    }

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 12)

            HStack(spacing: 0) {
                Form {
                    saveSection
                    optionsSection
                    infoSection
                }
                .formStyle(.grouped)
                .frame(width: 400)

                Divider()
                fileList.frame(maxWidth: .infinity)
            }

            Divider()
            footer.padding(20)
        }
        .frame(width: 860, height: 600)
        .onAppear {
            refresh()
            // A saved default category that isn't a known category starts in "new" mode.
            if !category.isEmpty && !model.categoryNames.contains(category) { addingNewCategory = true }
        }
        .onChange(of: torrentFilePath) { refresh() }
        .onChange(of: text) { refresh() }
        .task(id: inspection?.infoHash) { await fetchMetadata() }
        .onChange(of: manualMode) { if !manualMode { savePath = defaultPath } }
    }

    // MARK: - Header

    @ViewBuilder
    private var header: some View {
        if let file = torrentFilePath {
            HStack {
                Label((file as NSString).lastPathComponent, systemImage: "doc.fill")
                    .font(.title3.weight(.semibold)).lineLimit(1)
                Spacer()
                Button("Change…") { chooseTorrentFile() }
            }
        } else if let name = inspection?.name, !name.isEmpty {
            HStack {
                Text(name).font(.title3.weight(.semibold)).lineLimit(1)
                Spacer()
                Button("Choose File…") { chooseTorrentFile() }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Add Torrent").font(.title3.weight(.semibold))
                HStack {
                    TextField("Magnet link or torrent URL", text: $text)
                        .textFieldStyle(.roundedBorder)
                    Button("Choose File…") { chooseTorrentFile() }
                }
            }
        }
    }

    // MARK: - Form sections

    private var saveSection: some View {
        Section(remote.map { "Save Location on \($0.server.displayName)" } ?? "Save Location") {
            Picker("Torrent management", selection: $manualMode) {
                Text("Automatic").tag(false)
                Text("Manual").tag(true)
            }
            HStack(spacing: 8) {
                Text("Save to").foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                TextField("", text: $savePath)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .disabled(!manualMode)
                if remote == nil {
                    Button { chooseFolder() } label: { Image(systemName: "folder") }
                        .disabled(!manualMode)
                }
            }
            Toggle("Keep incomplete files in another folder", isOn: $usesIncompletePath)
            if usesIncompletePath {
                if remote == nil {
                    FolderField(title: "Incomplete", path: $incompletePath)
                } else {
                    TextField("Incomplete", text: $incompletePath)
                }
            }
            if remote == nil { Toggle("Remember last used save path", isOn: $rememberPath) }
        }
    }

    private var optionsSection: some View {
        Section("Torrent Options") {
            HStack(spacing: 8) {
                Text("Name").foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                TextField("", text: $torrentName, prompt: Text(inspection?.name ?? "As in the torrent"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
            }
            Picker("Category", selection: categorySelection) {
                Text("None").tag("")
                ForEach(model.categoryNames, id: \.self) { Text($0).tag($0) }
                Divider()
                Text("New Category…").tag(newCategoryTag)
            }
            if addingNewCategory {
                HStack(spacing: 8) {
                    Text("Name").foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                    TextField("", text: $category, prompt: Text("New category"))
                    .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                }
            }
            if remote == nil { Toggle("Set as default category", isOn: $setDefaultCategory) }
            HStack(spacing: 8) {
                Text("Tags").foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                TextField("", text: $tagsText, prompt: Text("Comma-separated"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
            }
            Picker("Content layout", selection: $contentLayout) {
                ForEach(TorrentContentLayout.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Start torrent", isOn: $startTorrent)
            if startTorrent {
                Picker("Stop when", selection: $stopCondition) { ForEach(StopCondition.allCases) { Text($0.label).tag($0) } }
            }
            Toggle("Add to top of queue", isOn: $topOfQueue)
            Toggle("Download in sequential order", isOn: $sequential)
            Toggle("Download first and last pieces first", isOn: $firstLastPiece)
            Toggle("Skip hash check", isOn: $skipHashCheck)
            if remote == nil { Toggle("Pre-allocate disk space", isOn: $preallocate) }
        }
    }

    private var infoSection: some View {
        Section("Information") {
            LabeledContent("Size", value: inspection?.hasMetadata == true
                ? "\(Format.size(inspection?.totalSize ?? 0))  ·  \(Format.size(freeSpace)) free"
                : metadataText)
            LabeledContent("Date", value: inspection?.creationDate.map(Format.date) ?? "—")
            LabeledContent("Info hash v1", value: value(inspection?.infoHashV1))
            LabeledContent("Info hash v2", value: value(inspection?.infoHashV2))
            LabeledContent("Comment", value: value(inspection?.comment))
        }
    }

    // MARK: - File list

    private var fileList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button("Select All") { deselected.subtract(files.map(\.id)) }
                Button("Select None") { deselected = Set(files.map(\.id)) }
                Spacer()
                TextField("Filter files…", text: $fileFilter)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
            }
            .padding(12)
            .disabled(inspection?.hasMetadata != true)

            Divider()

            if inspection?.hasMetadata == true {
                List(files) { file in
                    Toggle(isOn: binding(for: file)) {
                        HStack(spacing: 6) {
                            FileIcon(name: file.name)
                            Text(file.name).lineLimit(1)
                            Spacer()
                            Text(Format.size(file.size)).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    .toggleStyle(.checkbox)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            } else {
                VStack(spacing: 6) {
                    if source != nil, canFetchMetadata { ProgressView().controlSize(.small) }
                    Text(source == nil ? "No torrent yet" : canFetchMetadata ? "Looking for the file list…" : "The file list isn\u{2019}t known yet")
                    if source != nil {
                        Text("A magnet link has no file list, so it has to come from a peer. You can add the torrent without waiting.")
                            .font(.callout)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 260)
                    }
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            Spacer()
            if inspection?.hasMetadata == true, fetchedFile != nil { Button("Save Torrent File…", action: saveTorrentFile) }
            Button("Cancel", role: .cancel) { stopFetching(); onCancel() }.keyboardShortcut(.cancelAction)
            Button("Add") { add() }.keyboardShortcut(.defaultAction).disabled(source == nil)
        }
    }

    // MARK: - Logic

    private var source: (value: String, isFile: Bool)? {
        if let file = torrentFilePath { return (file, true) }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : (trimmed, false)
    }

    /// Maps the category popup to `category`, with a sentinel row that switches to free
    /// text entry for a brand-new category.
    private var categorySelection: Binding<String> {
        Binding(
            get: { addingNewCategory ? newCategoryTag : category },
            set: { value in
                if value == newCategoryTag {
                    addingNewCategory = true
                    category = ""
                } else {
                    addingNewCategory = false
                    category = value
                }
            }
        )
    }

    private var metadataText: String { source == nil ? "—" : "Not known yet" }

    private var files: [AddFile] {
        let all = (inspection?.files ?? []).filter { !$0.isPadding }
        guard !fileFilter.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(fileFilter) }
    }

    private var defaultPath: String { remote?.defaultSavePath ?? TorrentSettings.downloadPath }
    /// A server can look for the files of a magnet link from version 5.1.4 on.
    private var canFetchMetadata: Bool { remote?.fetchesMetadata ?? true }

    private var freeSpace: Int64 {
        if let remote { return remote.freeSpace ?? 0 }
        let path = manualMode ? savePath : TorrentSettings.downloadPath
        let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return Int64(values?.volumeAvailableCapacityForImportantUsage ?? 0)
    }

    private func value(_ string: String?) -> String {
        let s = string ?? ""
        return s.isEmpty ? "—" : s
    }

    private func binding(for file: AddFile) -> Binding<Bool> {
        Binding(get: { !deselected.contains(file.id) },
                set: { on in if on { deselected.remove(file.id) } else { deselected.insert(file.id) } })
    }

    private func refresh() {
        stopFetching()
        fetchedFile = nil
        guard let source else { inspection = nil; return }
        inspection = model.inspect(source.value, isFile: source.isFile)
        leaveOutExcludedFiles()
    }

    private func leaveOutExcludedFiles() {
        guard remote == nil else { deselected = []; return }   // the server has its own list
        let excluded = FileNamePatterns(TorrentSettings.excludedFileNames)
        deselected = Set((inspection?.files ?? []).filter { excluded.matches($0.path) }.map(\.id))
    }

    /// Asks the network for a magnet link's file list while the dialog is open.
    private func fetchMetadata() async {
        guard let source, !source.isFile, source.value.lowercased().hasPrefix("magnet:"),
              let inspection, !inspection.hasMetadata, inspection.existingID == nil else { return }
        model.engine.startMetadataFetch(source.value)
        while !Task.isCancelled {
            if let file = model.engine.metadataFile(for: inspection.infoHash), let found = model.inspect(file, isFile: true) {
                fetchedFile = file
                self.inspection = found
                leaveOutExcludedFiles()
                return
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    private func stopFetching() { if let hash = inspection?.infoHash, fetchedFile == nil { model.engine.cancelMetadataFetch(hash) } }

    private func saveTorrentFile() {
        guard let fetchedFile else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (inspection?.name ?? "download") + ".torrent"
        panel.allowedContentTypes = [.torrent]
        if panel.runModal() == .OK, let url = panel.url { try? Data(contentsOf: URL(fileURLWithPath: fetchedFile)).write(to: url) }
    }

    private func add() {
        guard let source else { return }
        stopFetching()
        var options = AddOptions(savePath: manualMode ? savePath : nil,
                                 startStopped: !startTorrent,
                                 sequential: sequential,
                                 skipHashCheck: skipHashCheck,
                                 preallocate: preallocate)
        options.contentLayout = contentLayout
        options.firstLastPiece = firstLastPiece
        options.topOfQueue = topOfQueue
        options.isAutoManaged = !manualMode
        options.incompletePath = usesIncompletePath ? incompletePath : ""
        options.stopCondition = startTorrent ? stopCondition : .none
        options.name = torrentName.trimmingCharacters(in: .whitespaces)
        options.category = category.trimmingCharacters(in: .whitespaces)
        options.tags = tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if let all = inspection?.files, !all.isEmpty {
            options.filePriorities = all.map { deselected.contains($0.id) ? 0 : 4 }
        }
        if rememberPath { UserDefaults.standard.set(savePath, forKey: "lastSavePath") }
        if setDefaultCategory { UserDefaults.standard.set(options.category, forKey: "defaultCategory") }
        if let fetchedFile { onAdd(fetchedFile, true, options) } else { onAdd(source.value, source.isFile, options) }
    }

    private func chooseTorrentFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.torrent]
        if panel.runModal() == .OK, let url = panel.url { torrentFilePath = url.path }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = URL(fileURLWithPath: savePath)
        if panel.runModal() == .OK, let url = panel.url { savePath = url.path }
    }
}

#Preview("Magnet link") {
    AddTorrentSheet(request: AddRequest(magnet: "magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567"),
                    onAdd: { _, _, _ in }, onCancel: {})
        .environment(AppModel())
}

#Preview("Torrent file") {
    AddTorrentSheet(request: AddRequest(filePath: "/Sample.torrent"), onAdd: { _, _, _ in }, onCancel: {})
        .environment(AppModel())
}
