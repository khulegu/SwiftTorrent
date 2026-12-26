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

/// The Add dialog: the files on the left, every choice on the right. Honors what libtorrent
/// supports: file priorities, save path, category, tags, and the add flags.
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
    @State private var showsInfo = false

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
        DialogFrame(title, note: note, width: 780) {
            if isUnknown {
                HStack {
                    TextField("Link", text: $text, prompt: Text("Magnet link or address of a torrent file")).labelsHidden()
                    Button("Choose File…") { chooseTorrentFile() }
                }
            }
            HStack(alignment: .top, spacing: 24) {
                fileList.frame(maxWidth: .infinity, maxHeight: .infinity)
                ScrollView { options.padding(.trailing, 2) }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(width: 350)
            }
            .frame(height: 455)
        } extra: {
            Button("Information", systemImage: "info.circle") { showsInfo = true }
                .labelStyle(.iconOnly).buttonStyle(.borderless).help("Info hashes and comment")
                .popover(isPresented: $showsInfo, arrowEdge: .top) { info }
            Text(summary).foregroundStyle(hasRoom ? Color.secondary : QB.error).monospacedDigit()
        } buttons: {
            if inspection?.hasMetadata == true, fetchedFile != nil { Button("Save Torrent File…", action: saveTorrentFile) }
            CancelButton { stopFetching(); onCancel() }
            Button("Add") { add() }.keyboardShortcut(.defaultAction).disabled(source == nil)
        }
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

    // MARK: - Title and count

    /// A link that isn't one yet, so it can still be changed.
    private var isUnknown: Bool { torrentFilePath == nil && inspection == nil }

    private var title: String {
        if let name = inspection?.name, !name.isEmpty { return name }
        return torrentFilePath.map { ($0 as NSString).lastPathComponent } ?? "Add torrent"
    }

    private var note: String {
        var parts: [String] = []
        if let inspection {
            parts.append(inspection.hasMetadata ? Format.size(inspection.totalSize) : "Magnet link")
            if let date = inspection.creationDate { parts.append("made on \(date.formatted(date: .long, time: .omitted))") }
        }
        if let remote { parts.append("for \(remote.server.displayName)") }
        return parts.joined(separator: ", ")
    }

    private var allFiles: [AddFile] { (inspection?.files ?? []).filter { !$0.isPadding } }
    private var chosenSize: Int64 { allFiles.reduce(0) { deselected.contains($1.id) ? $0 : $0 + $1.size } }
    private var hasRoom: Bool { freeSpace == 0 || chosenSize <= freeSpace }

    private var summary: String {
        let free = freeSpace
        guard inspection?.hasMetadata == true else { return free > 0 ? "\(Format.size(free)) free" : "" }
        let chosen = allFiles.count { !deselected.contains($0.id) }
        let size = chosenSize > 0 ? Format.size(chosenSize) : "nothing"
        if chosen < allFiles.count { return "\(chosen) of \(counted(allFiles.count, "file")), \(size)" }
        return free > 0 ? "\(size) of \(Format.size(free)) free" : size
    }

    private var info: some View {
        Form {
            LabeledContent("Info hash v1", value: value(inspection?.infoHashV1))
            LabeledContent("Info hash v2", value: value(inspection?.infoHashV2))
            LabeledContent("Comment", value: value(inspection?.comment))
        }
        .formStyle(.columns).textSelection(.enabled).padding().frame(maxWidth: 460)
    }

    // MARK: - Options

    private var typedTags: [String] { tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }

    private var options: some View {
        Form {
            FolderRow(title: "Save to", path: $savePath, isTyped: remote != nil).disabled(!manualMode)
            Toggle("Let the category choose the folder", isOn: Binding(get: { !manualMode }, set: { manualMode = !$0 }))
            if remote == nil { Toggle("Remember this folder", isOn: $rememberPath).disabled(!manualMode) }
            Picker("Category", selection: categorySelection) {
                Text("None").tag("")
                ForEach(model.categoryNames, id: \.self) { CategoryLabel(name: $0).tag($0) }
                Divider()
                Text("New Category…").tag(newCategoryTag)
            }
            .fixedSize()
            if addingNewCategory { TextField("New category", text: $category, prompt: Text("For example Movies")) }
            if remote == nil { Toggle("Use it for new torrents too", isOn: $setDefaultCategory) }
            LabeledContent("Tags") {
                HStack(spacing: 6) {
                    TextField("Tags", text: $tagsText, prompt: Text("Separate with commas")).labelsHidden()
                    if !model.tagNames.isEmpty {
                        Menu("Choose Tags", systemImage: "tag") {
                            ForEach(model.tagNames, id: \.self) { tag in
                                Toggle(tag, isOn: Binding(get: { typedTags.contains(tag) }, set: { isOn in
                                    tagsText = (isOn ? typedTags + [tag] : typedTags.filter { $0 != tag }).joined(separator: ", ")
                                }))
                            }
                        }
                        .labelStyle(.iconOnly).fixedSize()
                    }
                }
            }
            TextField("Name", text: $torrentName, prompt: Text("As in the torrent"))
            Picker("Folder layout", selection: $contentLayout) {
                ForEach(TorrentContentLayout.allCases) { Text($0.label).tag($0) }
            }
            .fixedSize()
            Picker("Stop when", selection: $stopCondition) { ForEach(StopCondition.allCases) { Text($0 == .none ? "Never" : $0.label).tag($0) } }
                .fixedSize().disabled(!startTorrent)
            Toggle("Keep incomplete files in another folder", isOn: $usesIncompletePath)
            if usesIncompletePath { FolderRow(title: "Incomplete", path: $incompletePath, isTyped: remote != nil) }
            Toggle("Add to the top of the queue", isOn: $topOfQueue)
            Toggle("Download in order", isOn: $sequential)
            Toggle("First and last pieces first", isOn: $firstLastPiece)
            Toggle("Skip the hash check", isOn: $skipHashCheck)
            if remote == nil { Toggle("Pre-allocate disk space", isOn: $preallocate) }
            Toggle("Start right away", isOn: $startTorrent)
        }
        .formStyle(.columns)
    }

    // MARK: - File list

    @ViewBuilder
    private var fileList: some View {
        if inspection?.hasMetadata == true {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    TextField("Filter files", text: $fileFilter, prompt: Text("Filter files")).labelsHidden()
                    Button("All") { deselected.subtract(files.map(\.id)) }.help("Choose all files")
                    Button("None") { deselected.formUnion(files.map(\.id)) }.help("Choose no files")
                }
                .buttonStyle(.link)
                GroupBox {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(files) { file in
                                if file.id != files.first?.id { Divider() }
                                Toggle(isOn: binding(for: file)) {
                                    HStack(spacing: 6) {
                                        FileIcon(name: file.name)
                                        Text(file.name).lineLimit(1).truncationMode(.middle).help(file.path)
                                        Spacer(minLength: 8)
                                        Text(Format.size(file.size)).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                }
                                .toggleStyle(.checkbox)
                                .font(.callout)
                                .padding(.vertical, 5)
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                    .overlay { if files.isEmpty { Text("No file has this in its name").foregroundStyle(.secondary) } }
                }
            }
        } else {
            GroupBox {
                VStack(spacing: 6) {
                    if source != nil, canFetchMetadata { ProgressView().controlSize(.small) }
                    Text(source == nil ? "No torrent yet" : canFetchMetadata ? "Looking for the file list…" : "The file list isn\u{2019}t known yet").fontWeight(.semibold)
                    if source != nil {
                        Text("A magnet link has none, so it has to come from a peer. You can add it without waiting.")
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 260)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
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

    private var files: [AddFile] {
        guard !fileFilter.isEmpty else { return allFiles }
        return allFiles.filter { $0.name.localizedCaseInsensitiveContains(fileFilter) }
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
            try? await Task.sleep(for: .milliseconds(100))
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
        options.tags = typedTags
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
